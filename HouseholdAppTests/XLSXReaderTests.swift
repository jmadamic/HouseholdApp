// XLSXReaderTests.swift
// Damaged or crafted spreadsheets must be turned away, never crash the app.

import XCTest
@testable import HouseholdApp

final class XLSXReaderTests: XCTestCase {

    func testReadsAnOrdinarySheet() throws {
        let book = try XLSXReader.read(workbook("<c r=\"B2\"><v>7</v></c>", row: "2"))
        XCTAssertEqual(book.sheet(named: "meals")?.cell(1, 1), .number(7))
    }

    func testBundledTemplateStillReads() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "MealPlanTemplate", withExtension: "xlsx"))
        XCTAssertNotNil(try XLSXReader.read(Data(contentsOf: url)).sheet(named: "Meals"))
    }

    func testNegativeSharedStringIndexIsBlank() throws {
        let book = try XLSXReader.read(workbook("<c r=\"A1\" t=\"s\"><v>-1</v></c>"))
        XCTAssertEqual(book.sheets[0].cell(0, 0), .text(""))
    }

    func testEndlessColumnLettersDontOverflow() {
        XCTAssertNoThrow(try XLSXReader.read(workbook("<c r=\"\(String(repeating: "Z", count: 40))1\"><v>1</v></c>")))
    }

    func testFarAwayCellsAreRefusedNotAllocated() {
        for ref in ["A60000000", "XFD1"] {
            XCTAssertThrowsError(try XLSXReader.read(workbook("<c r=\"\(ref)\"><v>1</v></c>"))) {
                guard case XLSXError.tooLarge = $0 else { return XCTFail("\(ref): \($0)") }
            }
        }
    }

    func testEmptyCompressedPartIsRefused() {
        XCTAssertThrowsError(try XLSXReader.read(zip([("xl/workbook.xml", Data(), 8, 100)])))
    }

    // MARK: - A tiny zip writer (parts stored, not compressed)

    private func workbook(_ cells: String, row: String = "1") -> Data {
        func part(_ name: String, _ xml: String) -> (String, Data, UInt16, Int) {
            (name, Data(xml.utf8), 0, xml.utf8.count)
        }
        return zip([
            part("xl/workbook.xml", "<workbook xmlns:r=\"r\"><sheets><sheet name=\"Meals\" r:id=\"r1\"/></sheets></workbook>"),
            part("xl/_rels/workbook.xml.rels", "<Relationships><Relationship Id=\"r1\" Target=\"worksheets/s.xml\"/></Relationships>"),
            part("xl/worksheets/s.xml", "<worksheet><sheetData><row r=\"\(row)\">\(cells)</row></sheetData></worksheet>"),
        ])
    }

    private func zip(_ parts: [(name: String, data: Data, method: UInt16, rawSize: Int)]) -> Data {
        func u16(_ n: Int) -> [UInt8] { [UInt8(n & 255), UInt8(n >> 8 & 255)] }
        func u32(_ n: Int) -> [UInt8] { u16(n & 0xFFFF) + u16(n >> 16) }
        var out = Data(), directory = Data()
        for p in parts {
            let offset = out.count, name = Array(p.name.utf8)
            let sizes = u32(0) + u32(p.data.count) + u32(p.rawSize) + u16(name.count) + u16(0)
            let common = u16(20) + u16(0) + u16(Int(p.method)) + u32(0) + sizes
            out.append(contentsOf: [0x50, 0x4B, 3, 4] + common + name)
            out.append(p.data)
            directory.append(contentsOf: [0x50, 0x4B, 1, 2] + u16(20) + common + u16(0) + u16(0) + u16(0) + u32(0) + u32(offset) + name)
        }
        let start = out.count
        out.append(directory)
        out.append(contentsOf: [0x50, 0x4B, 5, 6] + u16(0) + u16(0) + u16(parts.count) + u16(parts.count)
                   + u32(directory.count) + u32(start) + u16(0))
        return out
    }
}
