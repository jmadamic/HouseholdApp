// AuthController.swift
// HouseholdApp
//
// Manages Firebase Auth state. Signs in anonymously on first launch so the
// app works immediately with no sign-in screen. When the user wants to sync
// with someone, they upgrade to Google Sign-In — the anonymous account is
// linked so all existing data (household, chores, etc.) is preserved.

import Foundation
import FirebaseAuth
import FirebaseCore
import GoogleSignIn
import UIKit
import UserNotifications

@MainActor
final class AuthController: ObservableObject {

    // ── Published state ────────────────────────────────────────────────────────
    @Published private(set) var user: User?
    @Published var errorMessage: String?

    private var authListener: AuthStateDidChangeListenerHandle?

    init() {
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in self?.user = user }
        }
        // Sign in anonymously if not already authenticated.
        Task { await self.signInAnonymouslyIfNeeded() }
    }

    deinit {
        if let handle = authListener { Auth.auth().removeStateDidChangeListener(handle) }
    }

    // ── Computed helpers ───────────────────────────────────────────────────────
    var isSignedIn:  Bool    { user != nil }
    var isAnonymous: Bool    { user?.isAnonymous ?? true }
    var uid:         String? { user?.uid }
    var email:       String? { user?.email }

    // ── Anonymous sign-in ──────────────────────────────────────────────────────
    private func signInAnonymouslyIfNeeded() async {
        guard Auth.auth().currentUser == nil else { return }
        do {
            try await Auth.auth().signInAnonymously()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // ── Google Sign-In (upgrades anonymous → Google) ──────────────────────────
    // If the user is anonymous, their account is linked to Google so all their
    // existing household data is preserved under the same UID.
    // If linking fails (Google account already exists), falls back to direct sign-in.
    func signInWithGoogle() async {
        errorMessage = nil
        do {
            guard let credential = try await googleCredential() else { return }

            if let currentUser = Auth.auth().currentUser, currentUser.isAnonymous {
                // Try to upgrade the anonymous account to Google.
                do {
                    _ = try await currentUser.link(with: credential)
                } catch {
                    // Credential already in use — just sign in directly.
                    _ = try await Auth.auth().signIn(with: credential)
                }
            } else {
                _ = try await Auth.auth().signIn(with: credential)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Shows Google's sign-in sheet and returns a Firebase credential, or nil
    /// if the person backed out (not an error worth an alert).
    private func googleCredential() async throws -> AuthCredential? {
        guard let presenting = Self.topViewController() else { return nil }
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            errorMessage = "Firebase is not configured."
            return nil
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenting)
            guard let idToken = result.user.idToken?.tokenString else {
                errorMessage = "Google Sign-In returned no ID token."
                return nil
            }
            return GoogleAuthProvider.credential(
                withIDToken: idToken,
                accessToken: result.user.accessToken.tokenString
            )
        } catch let error as GIDSignInError where error.code == .canceled {
            return nil
        }
    }

    /// The top-most view controller, for presenting Google's sign-in sheet.
    private static func topViewController() -> UIViewController? {
        guard let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
        else { return nil }
        var top = root
        while let presented = top.presentedViewController { top = presented }
        return top
    }

    // ── Delete Account (App Store guideline 5.1.1(v)) ─────────────────────────
    // 1. A Google account confirms with Google first: Firebase only deletes a
    //    user who signed in recently, and asking before anything is deleted
    //    means a cancel or a wrong account leaves everything untouched.
    // 2. Household data goes (HouseholdController.deleteAllMyData).
    // 3. The Firebase user goes, and the app's Google access is revoked.
    // 4. This phone's local data goes and it starts over as a new guest,
    //    exactly like a first launch.
    // Returns true when everything was deleted.
    func deleteAccount(households: HouseholdController) async -> Bool {
        errorMessage = nil
        guard let user = Auth.auth().currentUser else { return false }
        let wasAnonymous = user.isAnonymous

        if !wasAnonymous {
            do {
                guard let credential = try await googleCredential() else { return false }
                try await user.reauthenticate(with: credential)
            } catch {
                errorMessage = "Couldn't confirm your Google account, so nothing was deleted. Sign in with the same Google account shown in Settings. (\(error.localizedDescription))"
                return false
            }
        }

        households.beginAccountDeletion()
        do {
            try await households.deleteAllMyData(uid: user.uid)
        } catch {
            errorMessage = "Couldn't delete your data. Check your connection and try again. (\(error.localizedDescription))"
            await households.endAccountDeletion()
            return false
        }

        if !wasAnonymous { try? await GIDSignIn.sharedInstance.disconnect() }
        do {
            try await user.delete()
        } catch let error where !wasAnonymous {
            // Data is gone but the Google login still exists. Stay signed in
            // so Delete Account can simply be tried again.
            errorMessage = "Your data was deleted, but the account itself couldn't be removed. Try Delete Account again. (\(error.localizedDescription))"
            await households.endAccountDeletion()
            return false
        } catch {
            // A guest account has no way back in once signed out, so it is
            // unreachable either way; signing out below is enough.
        }

        GIDSignIn.sharedInstance.signOut()
        try? Auth.auth().signOut()
        Self.clearLocalData()
        await signInAnonymouslyIfNeeded()
        await households.endAccountDeletion()
        return true
    }

    /// Settings, cached photos and pending reminders on this phone.
    private static func clearLocalData() {
        if let bundleId = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleId)
        }
        PhotoCache.shared.removeAll()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    // ── Sign Out (back to anonymous) ───────────────────────────────────────────
    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        try? Auth.auth().signOut()
        // Re-enter anonymous mode.
        Task { await signInAnonymouslyIfNeeded() }
    }
}
