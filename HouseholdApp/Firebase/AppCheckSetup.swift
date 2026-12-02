// AppCheckSetup.swift
// Firebase App Check: Firestore and Auth requests carry a token proving they
// come from this app on a real Apple device, so the API key in the bundle
// can't be used from a script to create anonymous accounts or burn the free
// plan's daily quota.
//
// - Release builds (App Store / TestFlight, paid team): App Attest. Needs the
//   App Attest entitlement (HouseholdApp-Paid.entitlements) and the app
//   registered with the App Attest provider in Firebase console → App Check.
// - Debug builds (simulator and the sideloaded phones): the debug provider.
//   Each install makes its own debug token, shown in Settings → About (Debug
//   builds only); register it in Firebase console → App Check → Apps →
//   Manage debug tokens. The free team can't use App Attest.
//
// Tokens are always sent; nothing is refused until enforcement is turned on
// per product in the Firebase console. Turn it on only after every phone's
// token is registered and the console's metrics show verified requests,
// or those phones stop syncing.

import FirebaseAppCheck
import FirebaseCore

enum AppCheckSetup {

    /// Call before `FirebaseApp.configure()`.
    static func install() {
        AppCheck.setAppCheckProviderFactory(Factory())
    }

    #if DEBUG
    /// This install's debug token, to register in the Firebase console.
    static func debugToken() -> String? {
        guard let app = FirebaseApp.app() else { return nil }
        return AppCheckDebugProvider(app: app)?.localDebugToken()
    }
    #endif

    private final class Factory: NSObject, AppCheckProviderFactory {
        func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
            #if DEBUG
            return AppCheckDebugProvider(app: app)
            #else
            return AppAttestProvider(app: app)
            #endif
        }
    }
}
