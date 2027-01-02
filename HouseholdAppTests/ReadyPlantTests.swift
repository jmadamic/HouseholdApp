// ReadyPlantTests.swift
// Harvests from indoor and outdoor plants: the Growing hint and Ready Soon.

import XCTest
@testable import HouseholdApp

final class ReadyPlantTests: XCTestCase {
    private func inDays(_ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: n, to: Calendar.current.startOfDay(for: .now))!
    }
    private func outdoor(_ name: String, _ days: Int) -> GardenPlantDoc {
        GardenPlantDoc(id: name, name: name, quantity: nil, expectedReadyDate: inDays(days), plantedAt: nil, notes: nil,
                       isHarvested: false, harvestedAt: nil, createdAt: .now, harvests: [PlantHarvest(expectedDate: inDays(days))])
    }

    func testIndoorAndOutdoorAreListedTogetherSoonestFirst() {
        let basil = HousePlantDoc(id: "b", name: "Basil", isAlwaysReady: true)
        let pepper = HousePlantDoc(id: "p", name: "Pepper", harvests: [PlantHarvest(expectedDate: inDays(3))])
        let fern = HousePlantDoc(id: "f", name: "Fern")
        let soon = ReadyPlant.soon(outdoor: [outdoor("Zucchini", 1), outdoor("Garlic", 60)], indoor: [pepper, fern, basil])
        XCTAssertEqual(soon.map(\.name), ["Basil", "Zucchini", "Pepper"])
        XCTAssertEqual(soon.first?.label, "Ready whenever")
    }

    func testShoppingHintMatchesIndoorPlants() {
        let basil = HousePlantDoc(name: "Basil", isAlwaysReady: true)
        XCTAssertEqual(ReadyPlant.match("fresh basil", outdoor: [], indoor: [basil])?.name, "Basil")
        XCTAssertNil(ReadyPlant.match("", outdoor: [], indoor: [basil]))
        XCTAssertNil(ReadyPlant.match("Zucchini", outdoor: [outdoor("Zucchini", 10)], indoor: []), "more than a week away")
    }

    func testIndoorPlantWithEverythingPickedHasNoHarvest() {
        let picked = HousePlantDoc(name: "Lemon", harvests: [PlantHarvest(expectedDate: inDays(-2), isHarvested: true, harvestedAt: .now)])
        XCTAssertNil(ReadyPlant(picked))
    }

    func testPlantsSavedBeforeHarvestsStillDecode() throws {
        let json = #"{"id":"a","name":"Fern","createdAt":0}"#
        let fern = try JSONDecoder().decode(HousePlantDoc.self, from: Data(json.utf8))
        XCTAssertFalse(fern.alwaysReady)
        XCTAssertTrue(fern.allHarvests.isEmpty)
    }

    func testEveryTabHasAGuide() {
        for tab in AppTab.allCases { XCTAssertGreaterThanOrEqual(tab.guide.count, 4, tab.label) }
    }
}
