// AppUpdateChecker.swift
// Asks Apple which MapleHome version is on the App Store and, when this phone
// has an older one, tells HouseholdAppApp to cover the app with
// UpdateRequiredView. Sends nothing but the app's public ID.
//
// It never blocks on doubt: offline, an odd answer, or an iOS too old for the
// new version all leave the app usable. For the first day after a release
// "Not Now" is offered, because the App Store can take hours to show an
// update everywhere, and a person must never be stuck with no way to get it.

import Foundation
import UIKit

struct AppUpdate: Equatable {
    let version: String
    /// False for the first day after release.
    let isMandatory: Bool
}

@MainActor
final class AppUpdateChecker: ObservableObject {
    static let appID = "6848905988"
    static let storeURL = URL(string: "itms-apps://apps.apple.com/app/id\(appID)")!

    @Published private(set) var update: AppUpdate?

    private var lastCheck: Date?
    private let checkEvery: TimeInterval = 3600
    nonisolated private static let graceHours = 24.0

    /// On launch and each return to the app, at most once an hour.
    func check() async {
        if let lastCheck, Date().timeIntervalSince(lastCheck) < checkEvery { return }
        guard let store = await Self.fetch() else { return }   // can't tell: try again next time
        lastCheck = .now
        update = Self.update(from: store, installed: Self.installedVersion,
                             system: UIDevice.current.systemVersion, now: .now)
    }

    /// Until the next check or launch.
    func notNow() {
        if update?.isMandatory == false { update = nil }
    }

    static var installedVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
    }

    // MARK: - Deciding (pure, tested in AppUpdateTests)

    struct StoreVersion: Decodable {
        let version: String
        let minimumOsVersion: String
        let currentVersionReleaseDate: Date
    }

    nonisolated static func update(from store: StoreVersion, installed: String, system: String, now: Date) -> AppUpdate? {
        guard isOlder(installed, than: store.version), !isOlder(system, than: store.minimumOsVersion) else { return nil }
        let hours = now.timeIntervalSince(store.currentVersionReleaseDate) / 3600
        return AppUpdate(version: store.version, isMandatory: hours >= graceHours)
    }

    /// "2.9" is older than "2.10", and "2.7" the same as "2.7.0". False if
    /// either isn't a plain version number.
    nonisolated static func isOlder(_ a: String, than b: String) -> Bool {
        func parts(_ version: String) -> [Int]? {
            let numbers = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
            return numbers.contains(nil) ? nil : numbers.compactMap { $0 }
        }
        guard var left = parts(a), var right = parts(b) else { return false }
        while left.count < right.count { left.append(0) }
        while right.count < left.count { right.append(0) }
        return left.lexicographicallyPrecedes(right)
    }

    nonisolated static func decode(_ data: Data) -> StoreVersion? {
        struct Response: Decodable { let results: [StoreVersion] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(Response.self, from: data))?.results.first
    }

    // MARK: - Asking

    private static func fetch() async -> StoreVersion? {
        #if DEBUG
        // -StoreVersion 9.9 -StoreVersionAgeHours 48 tries the screen in the simulator.
        let defaults = UserDefaults.standard
        if let version = defaults.string(forKey: "StoreVersion") {
            return StoreVersion(version: version, minimumOsVersion: "17.0",
                                currentVersionReleaseDate: .now.addingTimeInterval(-3600 * defaults.double(forKey: "StoreVersionAgeHours")))
        }
        #endif
        var request = URLRequest(url: URL(string: "https://itunes.apple.com/lookup?id=\(appID)")!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return decode(data)
    }
}
