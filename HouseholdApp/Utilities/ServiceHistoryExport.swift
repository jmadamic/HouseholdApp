// ServiceHistoryExport.swift
// Service history as a PDF (for whoever buys the car or house) or a CSV (for
// a spreadsheet). Everything is made on the phone; nothing is uploaded.

import UIKit

struct ServiceHistoryExport {
    struct Options: Hashable {
        var costs = true
        /// What the item cost to buy. Off unless asked: a buyer reads this.
        var price = false
        var serial = true
        var photos = false
    }

    /// One item and its records, oldest first.
    struct Chapter {
        let item: UpkeepItemDoc
        let records: [ServiceRecordDoc]
        /// Record ID → its receipt and job photos.
        var photos: [String: [UIImage]] = [:]
    }

    var chapters: [Chapter]
    var options = Options()
    var now = Date()

    static func sorted(_ records: [ServiceRecordDoc]) -> [ServiceRecordDoc] {
        records.sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }
    }

    /// "RAV4 Service History.pdf", safe as a file name.
    func fileName(_ ext: String) -> String {
        let base = chapters.count == 1 ? "\(chapters[0].item.name) Service History" : "Household Service History"
        let safe = base.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n")).joined(separator: "-")
        return "\(safe.prefix(80)).\(ext)"
    }

    private static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ServiceExport", isDirectory: true)
    }

    static func removeExports() { try? FileManager.default.removeItem(at: folder) }

    func write(_ data: Data, ext: String) throws -> URL {
        let folder = Self.folder
        Self.removeExports()   // only ever the latest export
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(fileName(ext))
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: - CSV

    func csv() -> String {
        var header = ["Date", "Item", "Work done", "Odometer", "Unit", "Done by"]
        if options.costs { header.append("Cost") }
        header.append("Notes")
        var rows = [header]
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        for chapter in chapters {
            for r in chapter.records {
                var row = [day.string(from: r.date), Self.text(chapter.item.name), Self.text(r.title),
                           r.odometer.map(String.init) ?? "", r.odometer == nil ? "" : chapter.item.unit.rawValue,
                           Self.text(r.doneBy ?? "")]
                if options.costs { row.append(r.cost.map { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "") }
                row.append(Self.text(r.notes ?? ""))
                rows.append(row)
            }
        }
        // The BOM makes Excel read accents correctly.
        return "\u{FEFF}" + rows.map { $0.map(Self.quoted).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// A cell starting with = + - @ would run as a formula in a spreadsheet.
    private static func text(_ s: String) -> String {
        guard let first = s.first, "=+-@\t".contains(first) else { return s }
        return "'" + s
    }

    private static func quoted(_ s: String) -> String {
        guard s.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: - PDF

    /// Letter in North America, A4 elsewhere.
    private static var page: CGRect {
        ["US", "CA", "MX"].contains(Locale.current.region?.identifier ?? "CA")
            ? CGRect(x: 0, y: 0, width: 612, height: 792) : CGRect(x: 0, y: 0, width: 595, height: 842)
    }

    func pdf() -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: fileName("pdf").replacingOccurrences(of: ".pdf", with: ""),
                               kCGPDFContextCreator as String: "MapleHome"]
        return UIGraphicsPDFRenderer(bounds: Self.page, format: format).pdfData { context in
            var pen = Pen(context: context, page: Self.page,
                          footer: "Made with MapleHome on \(Self.long(now)). Entries were recorded by the owner.")
            for chapter in chapters { draw(chapter, &pen) }
            if chapters.isEmpty { pen.newPage() }
        }
    }

    private static func long(_ date: Date) -> String { date.formatted(date: .long, time: .omitted) }
    private static func short(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .omitted) }

    private func draw(_ chapter: Chapter, _ pen: inout Pen) {
        let item = chapter.item
        pen.newPage()
        pen.text("Service History", font: .systemFont(ofSize: 11, weight: .semibold), color: Pen.green)
        pen.text(item.name, font: .systemFont(ofSize: 24, weight: .bold))
        if let line = item.modelLine, line != item.name { pen.text(line, font: .systemFont(ofSize: 13), color: .darkGray) }
        pen.space(8)

        var facts: [(String, String)] = []
        if options.serial, let serial = item.serial { facts.append((item.kindEnum.serialLabel, serial)) }
        if let bought = item.purchaseDate { facts.append(("Bought", Self.long(bought))) }
        if options.price, let price = item.price { facts.append(("Price", Money.format(price))) }
        if let last = item.readings.last, item.tracksDistance {
            facts.append(("Odometer", "\(item.unit.format(last.value)) on \(Self.long(last.date))"))
        }
        if let ends = item.warrantyEnds {
            facts.append(("Warranty", item.warrantyStatus(now: now) == .ended ? "Ended \(Self.long(ends))" : "Until \(Self.long(ends))"))
        }
        facts.append(("Records", "\(chapter.records.count)" + (chapter.records.first.map { ", since \(Self.long($0.date))" } ?? "")))
        for fact in facts { pen.fact(fact.0, fact.1) }
        pen.space(12)

        // ── Table ──
        let showOdometer = chapter.records.contains { $0.odometer != nil }
        let showCost = options.costs && chapter.records.contains { $0.cost != nil }
        var columns = [Pen.Column(title: "Date", width: 78)]
        if showOdometer { columns.append(Pen.Column(title: "Odometer", width: 78)) }
        let fixed = columns.reduce(0) { $0 + $1.width } + 96 + (showCost ? 72 : 0)
        columns.append(Pen.Column(title: "Work", width: pen.width - fixed))
        columns.append(Pen.Column(title: "Done by", width: 96))
        if showCost { columns.append(Pen.Column(title: "Cost", width: 72, alignRight: true)) }

        pen.header(columns)
        for r in chapter.records {
            var cells: [Pen.Cell] = [Pen.Cell(Self.short(r.date))]
            if showOdometer { cells.append(Pen.Cell(r.odometer.map { item.unit.format($0) } ?? "")) }
            cells.append(Pen.Cell(r.title, detail: r.notes))
            cells.append(Pen.Cell(r.doneBy ?? ""))
            if showCost { cells.append(Pen.Cell(r.cost.map(Money.format) ?? "")) }
            pen.row(cells, columns)
        }
        if showCost {
            pen.space(8)
            pen.text("Total \(Money.format(chapter.records.compactMap(\.cost).reduce(0, +)))",
                     font: .systemFont(ofSize: 11, weight: .semibold), align: .right)
        }

        if options.photos {
            for r in chapter.records {
                for image in chapter.photos[r.id] ?? [] {
                    pen.photo(image, caption: "\(r.title), \(Self.long(r.date))")
                }
            }
        }
    }
}

// MARK: - Drawing

/// Draws down the page and starts a new one when it runs out of room.
private struct Pen {
    struct Column { let title: String; let width: CGFloat; var alignRight = false }
    struct Cell {
        let text: String
        var detail: String?
        init(_ text: String, detail: String? = nil) { self.text = text; self.detail = detail }
    }

    static let green = UIColor(red: 0x2E / 255, green: 0x7A / 255, blue: 0x4C / 255, alpha: 1)
    private static let margin: CGFloat = 48
    private static let pad: CGFloat = 5

    let context: UIGraphicsPDFRendererContext
    let page: CGRect
    let footer: String
    private(set) var y: CGFloat = 0
    private var pageNumber = 0
    private var repeatedHeader: [Column]?

    init(context: UIGraphicsPDFRendererContext, page: CGRect, footer: String) {
        self.context = context; self.page = page; self.footer = footer
    }

    var width: CGFloat { page.width - Self.margin * 2 }
    private var bottom: CGFloat { page.height - Self.margin - 20 }

    mutating func newPage() {
        context.beginPage()
        pageNumber += 1
        y = Self.margin
        repeatedHeader = nil
        let small = UIFont.systemFont(ofSize: 8)
        let line = page.height - Self.margin + 4
        string(footer, small, .gray).draw(in: CGRect(x: Self.margin, y: line, width: width - 60, height: 12))
        string("Page \(pageNumber)", small, .gray, .right)
            .draw(in: CGRect(x: Self.margin + width - 60, y: line, width: 60, height: 12))
    }

    mutating func space(_ points: CGFloat) { y += points }

    private func string(_ s: String, _ font: UIFont, _ color: UIColor = .black,
                        _ align: NSTextAlignment = .left) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.alignment = align
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    private func height(_ s: NSAttributedString, _ width: CGFloat) -> CGFloat {
        ceil(s.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    mutating func text(_ s: String, font: UIFont, color: UIColor = .black, align: NSTextAlignment = .left) {
        let drawn = string(s, font, color, align)
        let h = height(drawn, width)
        if y + h > bottom { newPage() }
        drawn.draw(with: CGRect(x: Self.margin, y: y, width: width, height: h),
                   options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        y += h + 2
    }

    mutating func fact(_ name: String, _ value: String) {
        let font = UIFont.systemFont(ofSize: 10)
        let drawn = string(value, font)
        let h = height(drawn, width - 100)
        if y + h > bottom { newPage() }
        string(name, font, .gray).draw(at: CGPoint(x: Self.margin, y: y))
        drawn.draw(with: CGRect(x: Self.margin + 100, y: y, width: width - 100, height: h),
                   options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        y += h + 3
    }

    mutating func header(_ columns: [Column]) {
        if y + 60 > bottom { newPage() }
        let font = UIFont.systemFont(ofSize: 9, weight: .semibold)
        Self.green.withAlphaComponent(0.12).setFill()
        UIRectFill(CGRect(x: Self.margin, y: y, width: width, height: 18))
        var x = Self.margin
        for c in columns {
            string(c.title, font, Self.green, c.alignRight ? .right : .left)
                .draw(in: CGRect(x: x + Self.pad, y: y + 4, width: c.width - Self.pad * 2, height: 12))
            x += c.width
        }
        y += 18
        repeatedHeader = columns
    }

    /// Rows stay whole; one too tall for a page (very long notes) continues
    /// on the next.
    mutating func row(_ cells: [Cell], _ columns: [Column]) {
        let font = UIFont.systemFont(ofSize: 10)
        let drawn = zip(cells, columns).map { cell, column -> NSAttributedString in
            let out = NSMutableAttributedString(
                attributedString: string(cell.text, font, .black, column.alignRight ? .right : .left))
            if let detail = cell.detail, !detail.isEmpty {
                out.append(string("\n" + detail, .systemFont(ofSize: 9), .darkGray))
            }
            return out
        }
        let tallest = zip(drawn, columns).map { height($0, $1.width - Self.pad * 2) }.max() ?? 0
        let full = tallest + Self.pad * 2
        if y + full > bottom, full <= bottom - Self.margin - 18 || y > Self.margin + 100 {
            newPage()
            header(columns)
        }
        var offset: CGFloat = 0
        while true {
            let room = min(full - offset, bottom - y)
            context.cgContext.saveGState()
            context.cgContext.clip(to: CGRect(x: Self.margin, y: y, width: width, height: room))
            var x = Self.margin
            for (text, column) in zip(drawn, columns) {
                text.draw(with: CGRect(x: x + Self.pad, y: y + Self.pad - offset,
                                       width: column.width - Self.pad * 2, height: tallest),
                          options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                x += column.width
            }
            context.cgContext.restoreGState()
            y += room
            offset += room
            if offset >= full - 0.5 { break }
            newPage()
            header(columns)
        }
        UIColor(white: 0.85, alpha: 1).setFill()
        UIRectFill(CGRect(x: Self.margin, y: y, width: width, height: 0.5))
    }

    /// One photo per page, as large as it fits.
    mutating func photo(_ image: UIImage, caption: String) {
        newPage()
        text(caption, font: .systemFont(ofSize: 11, weight: .semibold))
        space(6)
        let room = CGSize(width: width, height: bottom - y)
        guard image.size.width > 0, image.size.height > 0 else { return }
        let scale = min(room.width / image.size.width, room.height / image.size.height)
        image.draw(in: CGRect(x: Self.margin, y: y, width: image.size.width * scale, height: image.size.height * scale))
        y = bottom
    }
}
