// AdsController.swift
// HouseholdApp
//
// Google AdMob banner ads. The ad IDs come from project.yml (ADMOB_APP_ID,
// ADMOB_BANNER_UNIT_ID → Info.plist): Debug uses Google's sample IDs, which
// only ever return test ads; Release uses ours. An empty banner ID means no
// ads at all: nothing is asked, loaded or shown.
//
// Order matters: consent form (where the law asks for one) → Apple's tracking
// prompt → start the SDK → load the banner.

import SwiftUI
import AppTrackingTransparency
import GoogleMobileAds
import UserMessagingPlatform

@MainActor
final class AdsController: ObservableObject {
    /// True once consent is settled and the SDK is ready for a request.
    @Published private(set) var canShowAds = false
    /// True where people must be able to change their ad consent later
    /// (Settings → Account shows a button for it).
    @Published private(set) var needsPrivacyOptions = false

    private var hasStarted = false

    static let bannerUnitID = (Bundle.main.object(forInfoDictionaryKey: "AdBannerUnitID") as? String) ?? ""

    /// The single switch for ads. Planned: Premium removes ads and tracking,
    /// which belongs here and in `start()`. Don't use `hasPremium` as it is:
    /// it's true for everyone while SUBSCRIPTIONS_ENABLED is off.
    static var isEnabled: Bool {
        !bannerUnitID.isEmpty
            && ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    /// Debug launch argument `-AdPlaceholder YES`: a grey box the size of the
    /// ad, with no prompts or network, for checking layout where ads are blocked.
    static var usesPlaceholder: Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "AdPlaceholder")
        #else
        false
        #endif
    }

    /// Call once the main screen is up and other permission prompts are done.
    func start() async {
        guard Self.isEnabled, !hasStarted else { return }
        hasStarted = true
        if Self.usesPlaceholder { canShowAds = true; return }

        await gatherConsent()
        needsPrivacyOptions = ConsentInformation.shared.privacyOptionsRequirementStatus == .required
        guard ConsentInformation.shared.canRequestAds else {
            hasStarted = false   // e.g. first launch offline: try again next time
            return
        }
        await requestTrackingIfNeeded()

        // The whole family uses the app, so only ads rated for everyone.
        MobileAds.shared.requestConfiguration.maxAdContentRating = .general
        await MobileAds.shared.start()
        canShowAds = true
    }

    /// Lets someone change their ad consent (only offered when required).
    func showPrivacyOptions() async {
        try? await ConsentForm.presentPrivacyOptionsForm(from: nil)
        canShowAds = hasStarted && ConsentInformation.shared.canRequestAds
    }

    /// Google's consent form, shown only in places that require one. An error
    /// (offline, or no message set up in AdMob) keeps the last known answer.
    private func gatherConsent() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters()) { _ in
                done.resume()
            }
        }
        try? await ConsentForm.loadAndPresentIfRequired(from: nil)
    }

    /// Apple's "Allow app to track?" prompt, once per install. Ads show either
    /// way; without permission the SDK doesn't get the advertising identifier.
    private func requestTrackingIfNeeded() async {
        guard ATTrackingManager.trackingAuthorizationStatus == .notDetermined else { return }
        // iOS ignores the request unless the app is active, which it isn't
        // while the notification prompt is closing.
        while UIApplication.shared.applicationState != .active {
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
        }
        _ = await ATTrackingManager.requestTrackingAuthorization()
    }
}
