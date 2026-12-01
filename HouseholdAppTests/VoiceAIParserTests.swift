// VoiceAIParserTests.swift
// Runs the Apple Intelligence voice parser against the real on-device model.
// Skips (with the reason) wherever the model isn't available: older iOS,
// ineligible hardware, Apple Intelligence off, or the model not downloaded.
// Assertions are deliberately loose (kind, items, people); the model's exact
// wording can change between iOS versions.

import XCTest
@testable import HouseholdApp
#if canImport(FoundationModels)
import FoundationModels
#endif

final class VoiceAIParserTests: XCTestCase {

    private func context(_ tab: VoiceIntentKind = .chore) -> VoiceContext {
        VoiceContext(members: ["Sam", "Alex"],
                     stores: ["Grocery Store", "Costco", "Walmart"],
                     trips: [VoiceTrip(id: "trip-1", name: "Cottage weekend",
                                       startDate: Date().addingTimeInterval(14 * 86_400))],
                     defaultKind: tab)
    }

    func testOnDeviceModel() async throws {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *) else { throw XCTSkip("Needs iOS 26 or later") }
        let availability = SystemLanguageModel.default.availability
        guard case .available = availability else {
            throw XCTSkip("Apple Intelligence model not available here: \(availability)")
        }
        let parser = AppleIntelligenceVoiceParser(timeout: .seconds(30))

        let cases: [(String, VoiceIntentKind, VoiceIntentKind)] = [
            ("could you grab some milk, a dozen eggs and two loaves of bread from Costco", .chore, .shopping),
            ("we're totally out of dish soap", .chore, .shopping),
            ("Alex has to take the garbage out every Tuesday night", .chore, .chore),
            ("let's do tacos for dinner on Friday", .chore, .meal),
            ("don't forget sunscreen and the bug spray for the cottage", .chore, .packing),
            ("the bathroom really needs a scrub this weekend", .chore, .chore),
        ]
        var lines: [String] = []
        for (text, tab, expected) in cases {
            let i = await parser.parse(text, context: context(tab))
            let when = i.date.map { $0.formatted(date: .abbreviated, time: i.hasTime ? .shortened : .omitted) } ?? "-"
            lines.append("AI | \(text) | \(i.kind) | title=\(i.title) | items=\(i.items.map { "\($0.name)[\($0.quantity ?? "")]" }) | when=\(when) | repeat=\(i.repeatInterval) | people=\(i.assignedMembers) | store=\(i.store ?? "-") | trip=\(i.tripId ?? "-") | ai=\(i.usedAppleIntelligence)")
            XCTAssertEqual(i.kind, expected, text)
        }
        print(lines.joined(separator: "\n"))

        let groceries = await parser.parse(cases[0].0, context: context())
        XCTAssertGreaterThanOrEqual(groceries.items.count, 3)
        XCTAssertEqual(groceries.store, "Costco")
        let garbage = await parser.parse(cases[2].0, context: context())
        XCTAssertEqual(garbage.repeatInterval, .weekly)
        XCTAssertEqual(garbage.assignedMembers, [1])
        #else
        throw XCTSkip("FoundationModels not in this SDK")
        #endif
    }

    /// Whatever the model does, the parser never returns nothing.
    func testFallsBackWhenTheModelCantAnswer() async {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let parser = AppleIntelligenceVoiceParser(timeout: .milliseconds(1))
            let i = await parser.parse("buy milk and eggs", context: context())
            XCTAssertEqual(i.kind, .shopping)
            XCTAssertEqual(i.items.map(\.name), ["Milk", "Eggs"])
        }
        #endif
    }
}
