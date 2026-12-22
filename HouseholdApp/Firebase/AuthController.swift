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
import FirebaseFirestore
import GoogleSignIn
import UIKit
import UserNotifications
import AuthenticationServices
import CryptoKit

@MainActor
final class AuthController: ObservableObject {

    // ── Published state ────────────────────────────────────────────────────────
    @Published private(set) var user: User?
    @Published var errorMessage: String?

    private var authListener: AuthStateDidChangeListenerHandle?
    /// The raw nonce for the Sign in with Apple request in flight. Apple gets
    /// its SHA-256; Firebase gets the raw value to check the token against.
    private var currentNonce: String?

    init() {
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in self?.user = user }
        }
        // Sign in anonymously if not already authenticated. Not while unit
        // tests run in the app: they'd create a guest account and household
        // on the live Firebase project every run.
        guard !Self.isRunningTests else { return }
        Task { await self.signInAnonymouslyIfNeeded() }
    }

    deinit {
        if let handle = authListener { Auth.auth().removeStateDidChangeListener(handle) }
    }

    static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    // ── Computed helpers ───────────────────────────────────────────────────────
    var isSignedIn:  Bool    { user != nil }
    var isAnonymous: Bool    { user?.isAnonymous ?? true }
    var uid:         String? { user?.uid }
    var email:       String? { user?.email }

    /// "apple.com" or "google.com" for a signed-in account, nil for a guest.
    /// Apple wins if both are linked, since only Apple needs its token revoked.
    var signInProvider: String? { Self.provider(of: user) }
    var signInProviderName: String? {
        switch signInProvider {
        case "apple.com":  return "Apple"
        case "google.com": return "Google"
        default:           return nil
        }
    }

    private static func provider(of user: User?) -> String? {
        let ids = user?.providerData.map(\.providerID) ?? []
        if ids.contains("apple.com") { return "apple.com" }
        if ids.contains("google.com") { return "google.com" }
        return nil
    }

    /// Off on the free personal team, which can't provision the capability;
    /// see SIGN_IN_WITH_APPLE in project.yml.
    static var isAppleSignInAvailable: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "SignInWithAppleEnabled") as? String) == "YES"
    }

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
            try await linkOrSignIn(credential)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// A guest is upgraded in place (same UID, so the same household). If the
    /// account already exists, it's signed into directly instead. Apple's
    /// one-time token can't be presented twice, so Firebase hands back an
    /// updated credential with the link error for that retry.
    private func linkOrSignIn(_ credential: AuthCredential) async throws {
        guard let current = Auth.auth().currentUser, current.isAnonymous else {
            _ = try await Auth.auth().signIn(with: credential)
            return
        }
        do {
            _ = try await current.link(with: credential)
            // Linking keeps the same user, so the auth-state listener doesn't
            // fire and the UI would show "guest" until relaunch. Re-assigning
            // publishes the change (isAnonymous, email, provider).
            user = Auth.auth().currentUser
        } catch let error as NSError {
            let retry = error.userInfo[AuthErrorUserInfoUpdatedCredentialKey] as? AuthCredential ?? credential
            _ = try await Auth.auth().signIn(with: retry)
        }
    }

    // ── Sign in with Apple ────────────────────────────────────────────────────
    // App Store guideline 4.8: an app offering Google sign-in must also offer
    // Sign in with Apple. Same flow as Google: a guest is linked in place.

    /// Called by SignInWithAppleButton's onRequest (and the delete re-auth).
    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest, scopes: [ASAuthorization.Scope] = [.fullName, .email]) {
        let nonce = Self.randomNonce()
        currentNonce = nonce
        request.requestedScopes = scopes
        request.nonce = Self.sha256(nonce)
    }

    /// Called by SignInWithAppleButton's onCompletion.
    func completeAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        errorMessage = nil
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            errorMessage = error.localizedDescription
        case .success(let authorization):
            guard let credential = appleCredential(from: authorization) else {
                errorMessage = "Sign in with Apple didn't return a sign-in token. Please try again."
                return
            }
            do {
                try await linkOrSignIn(credential)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func appleCredential(from authorization: ASAuthorization) -> AuthCredential? {
        guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
              let nonce = currentNonce,
              let tokenData = apple.identityToken,
              let token = String(data: tokenData, encoding: .utf8) else { return nil }
        return OAuthProvider.appleCredential(withIDToken: token, rawNonce: nonce, fullName: apple.fullName)
    }

    private static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset.randomElement(using: &rng)! })
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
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
    // 1. An Apple or Google account confirms with its provider first:
    //    Firebase only deletes a user who signed in recently, and asking
    //    before anything is deleted means a cancel or a wrong account leaves
    //    everything untouched. Apple's confirmation also yields the
    //    authorization code needed to revoke the app's access.
    // 2. Household data goes (HouseholdController.deleteAllMyData).
    // 3. Apple access is revoked (guideline 5.1.1(v) for Sign in with Apple)
    //    or Google access disconnected, then the Firebase user goes.
    // 4. This phone's local data goes and it starts over as a new guest,
    //    exactly like a first launch.
    // Returns true when everything was deleted.
    func deleteAccount(households: HouseholdController) async -> Bool {
        errorMessage = nil
        guard let user = Auth.auth().currentUser else { return false }
        let wasAnonymous = user.isAnonymous
        let provider = Self.provider(of: user)
        /// Apple requires revoking the app's access when an account is
        /// deleted; that takes a fresh authorization code.
        var appleAuthorizationCode: String?

        if !wasAnonymous {
            do {
                if provider == "apple.com" {
                    let request = ASAuthorizationAppleIDProvider().createRequest()
                    prepareAppleRequest(request, scopes: [])
                    let authorization = try await AppleAuthorization().perform(request)
                    guard let credential = appleCredential(from: authorization) else {
                        errorMessage = "Sign in with Apple didn't return a sign-in token, so nothing was deleted. Please try again."
                        return false
                    }
                    appleAuthorizationCode = (authorization.credential as? ASAuthorizationAppleIDCredential)?
                        .authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
                    try await user.reauthenticate(with: credential)
                } else {
                    guard let credential = try await googleCredential() else { return false }
                    try await user.reauthenticate(with: credential)
                }
            } catch let error as ASAuthorizationError where error.code == .canceled {
                return false
            } catch {
                let name = signInProviderName ?? "sign-in"
                errorMessage = "Couldn't confirm your \(name) account, so nothing was deleted. Use the same account shown in Settings. (\(error.localizedDescription))"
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

        if let code = appleAuthorizationCode {
            // Needs the Apple key set up on Firebase's Apple provider; if it
            // isn't, deletion still goes ahead and the person can remove the
            // app under Settings → Apple ID → Sign in with Apple.
            try? await Auth.auth().revokeToken(withAuthorizationCode: code)
        }
        if provider == "google.com" { try? await GIDSignIn.sharedInstance.disconnect() }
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
        await Self.clearOfflineDatabase()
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
        ServiceHistoryExport.removeExports()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    /// Firestore keeps an offline copy of the household in its own database.
    /// It can only be cleared on a stopped client; the next use of
    /// `Firestore.firestore()` starts a fresh one. Nothing else may touch
    /// Firestore in between: RootView is unmounted during a deletion, and
    /// SyncMonitor checks the flag. Not done on Sign Out, where it would
    /// throw away edits still waiting to sync.
    private(set) static var isClearingDatabase = false

    private static func clearOfflineDatabase() async {
        isClearingDatabase = true
        defer { isClearingDatabase = false }
        let firestore = Firestore.firestore()
        do {
            try await firestore.terminate()
            try await firestore.clearPersistence()
        } catch {
            #if DEBUG
            print("[DeleteAccount] offline database not cleared: \(error)")
            #endif
        }
    }

    // ── Sign Out (back to anonymous) ───────────────────────────────────────────
    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        try? Auth.auth().signOut()
        PhotoCache.shared.removeAll()
        ServiceHistoryExport.removeExports()
        // Re-enter anonymous mode.
        Task { await signInAnonymouslyIfNeeded() }
    }
}

/// Runs one Sign in with Apple request outside SignInWithAppleButton (the
/// re-authentication before Delete Account) and returns the result.
@MainActor
private final class AppleAuthorization: NSObject, ASAuthorizationControllerDelegate,
                                        ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorization, Error>?

    func perform(_ request: ASAuthorizationAppleIDRequest) async throws -> ASAuthorization {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithAuthorization authorization: ASAuthorization) {
        MainActor.assumeIsolated {
            continuation?.resume(returning: authorization)
            continuation = nil
        }
    }

    nonisolated func authorizationController(controller: ASAuthorizationController,
                                             didCompleteWithError error: Error) {
        MainActor.assumeIsolated {
            continuation?.resume(throwing: error)
            continuation = nil
        }
    }

    nonisolated func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        }
    }
}

