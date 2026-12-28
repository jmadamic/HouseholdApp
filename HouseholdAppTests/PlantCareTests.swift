// PlantCareTests.swift
// Care schedules, reminder wording, photo limits, and plant care decoding.

import XCTest
@testable import HouseholdApp

final class PlantCareTests: XCTestCase {
    private let cal = Calendar.current
    private func day(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: hour))!
    }
    private func care(_ every: Int = 7, _ unit: PlantCareUnit = .days, winter: Int? = nil, due: Date? = nil) -> PlantCareDoc {
        PlantCareDoc(plantId: "p", kind: "water", every: every, unit: unit.rawValue, winterEvery: winter,
                     nextDue: due ?? day(2026, 6, 1))
    }

    func testCountsFromTheDayDoneNotTheDayDue() {
        let done = PlantCareSchedule.done(care(due: day(2026, 6, 1)), on: day(2026, 6, 4, 18), southern: false)
        XCTAssertEqual(done.nextDue, day(2026, 6, 11))
        XCTAssertEqual(done.lastDoneAt, day(2026, 6, 4, 18))
        XCTAssertEqual(done.doneDates, [day(2026, 6, 4, 18)])
    }

    func testMonthsUseTheCalendar() {
        XCTAssertEqual(PlantCareSchedule.nextDue(care(1, .months), after: day(2026, 1, 31), southern: false), day(2026, 2, 28))
    }

    func testWinterIntervalFollowsTheHemisphere() {
        let c = care(7, winter: 14)
        XCTAssertEqual(PlantCareSchedule.nextDue(c, after: day(2026, 12, 1), southern: false), day(2026, 12, 15))
        XCTAssertEqual(PlantCareSchedule.nextDue(c, after: day(2026, 12, 1), southern: true), day(2026, 12, 8))
        XCTAssertEqual(PlantCareSchedule.nextDue(c, after: day(2026, 7, 1), southern: true), day(2026, 7, 15))
        XCTAssertEqual(PlantCareSchedule.nextDue(care(7), after: day(2026, 12, 1), southern: false), day(2026, 12, 8))
    }

    func testSnoozeIsNotDone() {
        let s = PlantCareSchedule.snoozed(care(due: day(2026, 6, 1)), days: 2, from: day(2026, 6, 5, 9))
        XCTAssertEqual(s.nextDue, day(2026, 6, 7))
        XCTAssertNil(s.lastDoneAt)
        XCTAssertNil(s.doneDates)
    }

    func testHistoryIsCapped() {
        var c = care()
        for i in 0..<100 { c = PlantCareSchedule.done(c, on: day(2026, 1, 1).addingTimeInterval(Double(i) * 86_400)) }
        XCTAssertEqual(c.doneDates?.count, PlantCareSchedule.historyLimit)
        XCTAssertEqual(c.doneDates?.last, c.lastDoneAt)
    }

    func testLabels() {
        let now = day(2026, 6, 10, 12)
        XCTAssertEqual(PlantCareSchedule.dueLabel(day(2026, 6, 7), now: now), "3 days overdue")
        XCTAssertEqual(PlantCareSchedule.dueLabel(day(2026, 6, 9), now: now), "1 day overdue")
        XCTAssertEqual(PlantCareSchedule.dueLabel(day(2026, 6, 10), now: now), "Today")
        XCTAssertEqual(PlantCareSchedule.dueLabel(day(2026, 6, 11), now: now), "Tomorrow")
        XCTAssertEqual(PlantCareSchedule.repeatLabel(care(1, .weeks)), "Every week")
        XCTAssertEqual(PlantCareSchedule.repeatLabel(care(7, winter: 14)), "Every 7 days, 14 days in winter")
    }

    func testReminderGroupsByJob() {
        XCTAssertEqual(PlantCareSchedule.summary([("Water", "Fern"), ("Fertilize", "Fern"), ("Water", "Ivy")]),
                       "Water Fern and Ivy · Fertilize Fern")
        XCTAssertEqual(PlantCareSchedule.summary(["A", "B", "C", "D"].map { ("Water", $0) }), "Water A, B and 2 more")
    }

    func testCustomJobReadsWellBeforeAPlantName() {
        var job = PlantCareDoc.new(.custom, plantId: "p")
        job.title = "Pinch the tips"
        XCTAssertEqual(job.labelBeforePlant, "Pinch the tips:")
        XCTAssertEqual(PlantCareDoc.new(.water, plantId: "p").labelBeforePlant, "Water")
    }

    func testFullTimelineReplacesTheSecondOldest() {
        var plant = HousePlantDoc(name: "Fern")
        plant.photos = (0..<11).map { PlantPhoto(id: "\($0)", takenAt: day(2026, 1, 1 + $0)) }.shuffled()
        XCTAssertNil(plant.photoToReplace)
        plant.photos?.append(PlantPhoto(id: "11", takenAt: day(2026, 2, 1)))
        XCTAssertEqual(plant.photoToReplace?.id, "1")
    }

    func testPhotoReminderIsMonthly() {
        var plant = HousePlantDoc(name: "Fern", createdAt: day(2026, 3, 5, 14))
        XCTAssertNil(plant.nextPhotoDue)
        plant.photoReminder = true
        XCTAssertEqual(plant.nextPhotoDue, day(2026, 4, 5))
        plant.photos = [PlantPhoto(id: "a", takenAt: day(2026, 5, 2, 10))]
        XCTAssertEqual(plant.nextPhotoDue, day(2026, 6, 2))
    }

    func testEntriesSkipDeletedPlants() {
        let jobs = [care(), PlantCareDoc(plantId: "gone", kind: "water", every: 7, unit: "days", nextDue: .now)]
        let entries = PlantCareEntry.all(jobs, indoor: [HousePlantDoc(id: "p", name: "Fern")], garden: [])
        XCTAssertEqual(entries.map(\.plantName), ["Fern"])
    }

    func testUnknownKindAndUnitStillRead() {
        let c = PlantCareDoc(plantId: "p", kind: "polish", title: "Polish", every: 2, unit: "fortnights", nextDue: .now)
        XCTAssertEqual(c.kindEnum, .custom)
        XCTAssertEqual(c.label, "Polish")
        XCTAssertEqual(c.unitEnum, .days)
    }
}
