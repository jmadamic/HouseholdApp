// UpkeepTests.swift
// Mileage estimates, next due dates, and the CSV/PDF export.

import PDFKit
import XCTest
@testable import HouseholdApp

final class UpkeepTests: XCTestCase {
    private let cal = Calendar.current
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d))! }
    private func reading(_ y: Int, _ m: Int, _ d: Int, _ value: Int) -> OdometerReading {
        OdometerReading(date: day(y, m, d), value: value)
    }
    private func task(_ title: String = "Oil change", repeats: RepeatInterval = .none, rule: CustomRepeatRule? = nil,
                      due: Date? = nil, every: Int? = nil, at: Int? = nil) -> ChoreDoc {
        var c = ChoreDoc.upkeepDraft(itemId: "car", title: title)
        c.repeatIntervalEnum = repeats
        c.customRepeat = rule
        c.dueDate = due
        if due != nil { c.dueDateTypeEnum = .specificDate }
        c.everyDistance = every
        c.dueDistance = at
        return c
    }
    private let sixMonths = CustomRepeatRule(interval: 6, unit: .months)

    // MARK: Odometer

    func testAssumesAverageUntilItLearns() {
        XCTAssertEqual(UpkeepSchedule.perDay([], unit: .km), 41)
        XCTAssertEqual(UpkeepSchedule.perDay([reading(2026, 1, 1, 50_000)], unit: .km), 41)
        // Under two weeks apart says nothing about a usual month.
        XCTAssertEqual(UpkeepSchedule.perDay([reading(2026, 1, 1, 50_000), reading(2026, 1, 5, 51_000)], unit: .km), 41)
    }

    func testLearnsDailyDistanceAndEstimates() {
        let r = [reading(2026, 1, 1, 50_000), reading(2026, 1, 31, 51_500)]   // 50 a day
        XCTAssertEqual(UpkeepSchedule.perDay(r, unit: .km), 50)
        XCTAssertEqual(UpkeepSchedule.estimate(on: day(2026, 2, 10), readings: r, unit: .km), 52_000)
        XCTAssertEqual(UpkeepSchedule.date(reaching: 52_000, readings: r, unit: .km), day(2026, 2, 10))
        XCTAssertEqual(UpkeepSchedule.date(reaching: 51_000, readings: r, unit: .km), day(2026, 1, 31), "already there")
        XCTAssertNil(UpkeepSchedule.date(reaching: 1, readings: [], unit: .km))
    }

    func testTypoThatGoesBackwardsFallsBackToAverage() {
        XCTAssertEqual(UpkeepSchedule.perDay([reading(2026, 1, 1, 50_000), reading(2026, 3, 1, 5_100)], unit: .km), 41)
    }

    func testReadingsStaySortedOnePerDay() {
        var r = UpkeepSchedule.adding(reading(2026, 3, 1, 300), to: [])
        r = UpkeepSchedule.adding(reading(2026, 1, 1, 100), to: r)   // backdated
        r = UpkeepSchedule.adding(reading(2026, 3, 1, 310), to: r)   // corrected
        XCTAssertEqual(r.map(\.value), [100, 310])
    }

    // MARK: Next due

    func testWhicheverComesFirst() {
        var c = task(due: day(2026, 6, 1), at: 52_000)
        c.distanceDueDate = day(2026, 2, 10)
        XCTAssertEqual(c.activeDue.date, day(2026, 2, 10))
        XCTAssertTrue(c.activeDue.isEstimate)
        c.distanceDueDate = day(2026, 8, 1)
        XCTAssertEqual(c.activeDue.date, day(2026, 6, 1))
        XCTAssertFalse(c.activeDue.isEstimate)
    }

    func testDistanceOnlyTaskHasADue() {
        var c = task(every: 10_000, at: 52_000)
        c.distanceDueDate = day(2000, 1, 1)
        XCTAssertTrue(c.isRepeating)
        XCTAssertTrue(c.isOverdue)
        XCTAssertEqual(c.section, .overdue)
    }

    func testOrdinaryChoresAreUnchanged() {
        var c = task(due: day(2000, 1, 1))
        c.upkeepItemId = nil
        XCTAssertEqual(c.section, .overdue)
        c.dueDate = nil; c.dueDateTypeEnum = .none
        XCTAssertEqual(c.section, .noDate)
        XCTAssertNil(c.dueDateLabel)
        XCTAssertFalse(c.isRepeating)
    }

    func testOilChangeCountsFromWhenItWasDone() {
        let c = task(repeats: .customEvery, rule: sixMonths, due: day(2026, 1, 1), every: 8_000, at: 50_000)
        let r = [reading(2026, 1, 30, 50_000), reading(2026, 3, 1, 51_500)]
        let next = UpkeepSchedule.advanced(c, doneOn: day(2026, 3, 1), odometer: 51_500, readings: r, unit: .km)
        XCTAssertEqual(next.dueDate, day(2026, 9, 1))
        XCTAssertEqual(next.dueDistance, 59_500)
        XCTAssertEqual(next.distanceDueDate, day(2026, 8, 8))   // 8,000 at 50 a day
        XCTAssertFalse(next.isCompleted)
    }

    func testDistanceEstimatedWhenNotEntered() {
        let c = task(every: 10_000, at: 60_000)
        let r = [reading(2026, 1, 1, 50_000), reading(2026, 1, 31, 51_500)]
        let next = UpkeepSchedule.advanced(c, doneOn: day(2026, 2, 10), odometer: nil, readings: r, unit: .km)
        XCTAssertEqual(next.dueDistance, 62_000)
        XCTAssertNil(next.dueDate)
    }

    func testYearlyJobKeepsItsSeason() {
        let c = task("Winter tires", repeats: .yearly, due: day(2026, 11, 15))
        func next(_ done: Date) -> Date? {
            UpkeepSchedule.advanced(c, doneOn: done, odometer: nil, readings: [], unit: .km).dueDate
        }
        XCTAssertEqual(next(day(2026, 11, 1)), day(2027, 11, 15), "a bit early")
        XCTAssertEqual(next(day(2026, 12, 20)), day(2027, 11, 15), "late")
        XCTAssertEqual(next(day(2026, 2, 1)), day(2026, 11, 15), "very early doesn't skip a year")
        XCTAssertEqual(next(day(2028, 12, 1)), day(2029, 11, 15), "years late")
    }

    func testOneOffIsFinished() {
        let next = UpkeepSchedule.advanced(task(due: day(2026, 1, 1)), doneOn: day(2026, 1, 3),
                                           odometer: nil, readings: [], unit: .km)
        XCTAssertTrue(next.isCompleted)
        XCTAssertEqual(next.completedAt, day(2026, 1, 3))
    }

    func testRepeatLabels() {
        XCTAssertEqual(UpkeepSchedule.repeatLabel(task(repeats: .customEvery, rule: sixMonths, every: 8_000), unit: .km),
                       "Every \(8_000.formatted()) km or 6 months")
        XCTAssertEqual(UpkeepSchedule.repeatLabel(task(every: 6_000), unit: .mi), "Every \(6_000.formatted()) mi")
        XCTAssertEqual(UpkeepSchedule.repeatLabel(task(repeats: .yearly), unit: .km), "Every Year")
        XCTAssertNil(UpkeepSchedule.repeatLabel(task(), unit: .km))
    }

    func testTemplatesMakeValidDrafts() {
        let now = day(2026, 12, 19)
        for kind in UpkeepKind.allCases {
            var item = UpkeepItemDoc(id: "x", name: "X", kind: kind.rawValue, createdAt: now)
            item.odometer = [OdometerReading(date: now, value: 50_000)]
            for template in UpkeepTemplate.forKind(kind) {
                let draft = template.draft(for: item, now: now)
                XCTAssertTrue(draft.isRepeating, template.title)
                XCTAssertGreaterThan(draft.activeDue.date ?? .distantPast, now, template.title)
            }
        }
    }

    func testTemplateCountsFromTheLastOneLogged() throws {
        var item = UpkeepItemDoc(id: "car", name: "RAV4", kind: "vehicle", createdAt: .now)
        item.odometer = [reading(2026, 6, 1, 61_000), reading(2026, 7, 1, 62_500)]   // 50 a day
        let oil = try XCTUnwrap(UpkeepTemplate.forKind(.vehicle).first { $0.title == "Oil change" })
        let last = ServiceRecordDoc(id: "r", itemId: "car", title: "Oil change", date: day(2026, 6, 1),
                                    odometer: 61_000, createdAt: .now)
        let draft = oil.draft(for: item, last: last, now: day(2026, 9, 1))
        XCTAssertEqual(draft.dueDate, day(2026, 12, 1))
        XCTAssertEqual(draft.dueDistance, 69_000)
        XCTAssertEqual(draft.distanceDueDate, day(2026, 11, 8))
    }

    // MARK: Documents

    func testChoreFromAnOlderBuildStillDecodes() throws {
        let json = """
        {"id":"a","title":"Dishes","assignedToMembers":[],"dueDateType":3,"repeatInterval":0,
         "isCompleted":false,"completedByMembers":[],"sortOrder":0,"createdAt":0}
        """
        let c = try JSONDecoder().decode(ChoreDoc.self, from: Data(json.utf8))
        XCTAssertNil(c.upkeepItemId)
        XCTAssertNil(c.activeDue.date)
    }

    func testWarrantyStatus() {
        var item = UpkeepItemDoc(id: "x", name: "Washer", kind: "washer", createdAt: .now)
        let now = day(2026, 12, 19)
        XCTAssertEqual(item.warrantyStatus(now: now), .none)
        item.warrantyEnds = day(2026, 12, 19)
        XCTAssertEqual(item.warrantyStatus(now: now), .endingSoon(days: 0), "still covered on its last day")
        item.warrantyEnds = day(2026, 12, 18)
        XCTAssertEqual(item.warrantyStatus(now: now), .ended)
        item.warrantyEnds = day(2027, 12, 18)
        XCTAssertEqual(item.warrantyStatus(now: now), .active)
    }

    func testMoneyParsing() {
        let ca = Locale(identifier: "en_CA"), fr = Locale(identifier: "fr_FR")
        XCTAssertEqual(Money.parse("$1,284.50", locale: ca), 1284.5)
        XCTAssertEqual(Money.parse("84,50", locale: fr), 84.5)
        XCTAssertEqual(Money.editable(52.3, locale: ca), "52.30")
        XCTAssertEqual(Money.editable(1260, locale: ca), "1260")
        XCTAssertNil(Money.parse("", locale: ca))
    }

    // MARK: Export

    private func sampleExport(records count: Int = 2, notes: String = "5W-30, \"Mobil 1\"") -> ServiceHistoryExport {
        var car = UpkeepItemDoc(id: "car", name: "RAV4", kind: "vehicle", make: "Toyota", model: "RAV4", year: "2021",
                                serial: "VIN123", createdAt: .now)
        car.odometer = [reading(2026, 3, 1, 51_500)]
        let records = (0..<count).map { i in
            ServiceRecordDoc(id: "\(i)", itemId: "car", title: "Oil change \(i)", date: day(2026, 1, 1 + i % 28),
                             cost: 42.5, odometer: 50_000 + i, doneBy: "=Sam", notes: notes, createdAt: .now)
        }
        return ServiceHistoryExport(chapters: [.init(item: car, records: records)])
    }

    func testCSV() {
        let lines = sampleExport().csv().components(separatedBy: "\r\n")
        XCTAssertEqual(lines[0], "\u{FEFF}Date,Item,Work done,Odometer,Unit,Done by,Cost,Notes")
        XCTAssertEqual(lines[1], "2026-01-01,RAV4,Oil change 0,50000,km,'=Sam,42.50,\"5W-30, \"\"Mobil 1\"\"\"")
        var noCosts = sampleExport(); noCosts.options.costs = false
        XCTAssertFalse(noCosts.csv().contains("42.50"))
    }

    func testPDFHasEveryRecordAcrossPages() throws {
        let pdf = try XCTUnwrap(PDFDocument(data: sampleExport(records: 80).pdf()))
        XCTAssertGreaterThan(pdf.pageCount, 1)
        add(XCTAttachment(data: pdf.dataRepresentation() ?? Data(), uniformTypeIdentifier: "com.adobe.pdf"))
        let text = try XCTUnwrap(pdf.string)
        for i in 0..<80 { XCTAssertTrue(text.contains("Oil change \(i)"), "record \(i)") }
        XCTAssertTrue(text.contains("VIN123"))
    }

    func testPDFCanLeaveOutSerialAndCosts() throws {
        var export = sampleExport()
        export.options = .init(costs: false, serial: false)
        let text = try XCTUnwrap(PDFDocument(data: export.pdf())?.string)
        XCTAssertFalse(text.contains("VIN123"))
        XCTAssertFalse(text.contains("42.50"))
    }

    func testPurchasePriceIsLeftOutUnlessAsked() throws {
        var item = UpkeepItemDoc(id: "x", name: "Car", kind: "vehicle", price: 31_500, createdAt: .now)
        item.serial = "S"
        var export = ServiceHistoryExport(chapters: [.init(item: item, records: [])])
        XCTAssertFalse(try XCTUnwrap(PDFDocument(data: export.pdf())?.string).contains("31"))
        export.options.price = true
        XCTAssertTrue(try XCTUnwrap(PDFDocument(data: export.pdf())?.string).contains("31"))
    }

    func testPDFSurvivesNotesLongerThanAPage() throws {
        let long = String(repeating: "Replaced the thing and checked the other thing. ", count: 300)
        let pdf = try XCTUnwrap(PDFDocument(data: sampleExport(records: 2, notes: long).pdf()))
        XCTAssertGreaterThan(pdf.pageCount, 2)
        XCTAssertLessThan(pdf.pageCount, 20)   // about 7 pages a record in its narrow column
    }

    func testFileNameIsSafe() {
        var export = sampleExport()
        let item = UpkeepItemDoc(id: "x", name: "Washer/Dryer: new", kind: "washer", createdAt: .now)
        export.chapters = [.init(item: item, records: [])]
        XCTAssertEqual(export.fileName("pdf"), "Washer-Dryer- new Service History.pdf")
    }
}
