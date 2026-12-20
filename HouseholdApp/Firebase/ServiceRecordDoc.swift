// ServiceRecordDoc.swift
// One thing that was done to an upkeep item: the service history.
// Lives at /households/{id}/serviceRecords/{recordId}. Never cleaned up
// automatically; a completed chore disappears after a week, its record stays.

import Foundation

struct ServiceRecordDoc: Codable, Identifiable {
    var id: String
    /// UpkeepItemDoc.id
    var itemId: String
    /// Receipts and the job itself.
    var photoIds: [String]? = nil
    var title: String                // "Oil change"
    var date: Date
    var cost: Double? = nil
    /// Odometer at the time, in the item's unit.
    var odometer: Int? = nil
    /// Who did it, as a name: a shop or a household member. A name and not a
    /// member index, so history stays right when members change.
    var doneBy: String? = nil
    var notes: String? = nil
    /// The task it came from, if any.
    var choreId: String? = nil
    var createdAt: Date
}

/// Costs, in the phone's own currency.
enum Money {
    static var code: String { Locale.current.currency?.identifier ?? "CAD" }

    static func format(_ value: Double) -> String { value.formatted(.currency(code: code)) }

    /// Reads "84.50", "1,200", "$84.50" or "84,50" in the phone's number format.
    static func parse(_ text: String, locale: Locale = .current) -> Double? {
        let decimal = locale.decimalSeparator ?? "."
        let kept = text.filter { $0.isNumber || String($0) == decimal }
        let value = Double(kept.replacingOccurrences(of: decimal, with: "."))
        return value.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    }

    /// For a text field: "60" or "52.30", no symbol or grouping.
    static func editable(_ value: Double?, locale: Locale = .current) -> String {
        value.map {
            let digits = $0 == $0.rounded() ? 0 : 2
            return $0.formatted(.number.grouping(.never).precision(.fractionLength(digits)).locale(locale))
        } ?? ""
    }
}

extension String {
    /// Trimmed, or nil if nothing is left.
    var nilIfBlank: String? {
        let t = trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// The whole number in "84,500 km"; nil if there are no digits.
    var digitsValue: Int? { Int(filter(\.isNumber).prefix(9)) }
}
