// AppUpdateTests.swift
// When the app asks for, or insists on, an update.

import XCTest
@testable import HouseholdApp

final class AppUpdateTests: XCTestCase {
    private let released = Date(timeIntervalSince1970: 1_800_000_000)

    private func update(store: String, installed: String, iOS: String = "18.1", minimum: String = "17.0", hoursLater: Double = 48) -> AppUpdate? {
        AppUpdateChecker.update(from: .init(version: store, minimumOsVersion: minimum, currentVersionReleaseDate: released),
                                installed: installed, system: iOS, now: released.addingTimeInterval(hoursLater * 3600))
    }

    func testOlderVersionMustUpdate() {
        XCTAssertEqual(update(store: "2.8", installed: "2.7"), AppUpdate(version: "2.8", isMandatory: true))
        XCTAssertEqual(update(store: "2.10", installed: "2.9")?.isMandatory, true)
    }

    func testSameOrNewerIsLeftAlone() {
        XCTAssertNil(update(store: "2.7", installed: "2.7"))
        XCTAssertNil(update(store: "2.7", installed: "2.7.0"))
        XCTAssertNil(update(store: "2.5", installed: "2.7"), "TestFlight builds are ahead of the store")
    }

    func testFirstDayCanWait() {
        XCTAssertEqual(update(store: "2.8", installed: "2.7", hoursLater: 2)?.isMandatory, false)
        XCTAssertEqual(update(store: "2.8", installed: "2.7", hoursLater: 24)?.isMandatory, true)
    }

    func testNeverBlocksAPhoneThatCannotUpdate() {
        XCTAssertNil(update(store: "3.0", installed: "2.7", iOS: "17.6", minimum: "18.0"))
    }

    func testOddVersionsNeverBlock() {
        XCTAssertNil(update(store: "", installed: "2.7"))
        XCTAssertNil(update(store: "2.8-beta", installed: "2.7"))
    }

    func testReadsApplesAnswer() {
        let json = #"{"resultCount":1,"results":[{"version":"2.5","minimumOsVersion":"17.0","currentVersionReleaseDate":"2026-12-27T07:38:16Z","trackName":"x"}]}"#
        XCTAssertEqual(AppUpdateChecker.decode(Data(json.utf8))?.version, "2.5")
        XCTAssertNil(AppUpdateChecker.decode(Data(#"{"resultCount":0,"results":[]}"#.utf8)))
        XCTAssertNil(AppUpdateChecker.decode(Data("<html>".utf8)))
    }
}
