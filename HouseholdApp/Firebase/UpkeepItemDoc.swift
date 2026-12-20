// UpkeepItemDoc.swift
// Firestore-backed model for something the household looks after: a car, the
// house, a furnace, a washer, or any bigger purchase with a warranty.
// Lives at /households/{id}/upkeepItems/{itemId}.
//
// Its tasks are ordinary chores (ChoreDoc.upkeepItemId), so they repeat,
// remind and show in Chores like any other. Finishing one writes a
// ServiceRecordDoc. Things to buy for it are ordinary shopping items
// (ShoppingItemDoc.upkeepItemId).

import Foundation

// ── Kind ──────────────────────────────────────────────────────────────────────

/// Raw values are stored: never rename a case.
enum UpkeepKind: String, CaseIterable, Identifiable {
    case vehicle, home
    case furnace, airConditioner, waterHeater, waterSoftener
    case washer, dryer, fridge, dishwasher, stove
    case tool, electronics, other

    var id: String { rawValue }

    var label: String {
        switch self {
        case .vehicle:        return "Vehicle"
        case .home:           return "House"
        case .furnace:        return "Furnace"
        case .airConditioner: return "Air Conditioner"
        case .waterHeater:    return "Water Heater"
        case .waterSoftener:  return "Water Softener"
        case .washer:         return "Washer"
        case .dryer:          return "Dryer"
        case .fridge:         return "Fridge"
        case .dishwasher:     return "Dishwasher"
        case .stove:          return "Stove"
        case .tool:           return "Tool"
        case .electronics:    return "Electronics"
        case .other:          return "Something Else"
        }
    }

    var icon: String {
        switch self {
        case .vehicle:        return "car.fill"
        case .home:           return "house.fill"
        case .furnace:        return "heater.vertical.fill"
        case .airConditioner: return "air.conditioner.horizontal.fill"
        case .waterHeater:    return "flame.fill"
        case .waterSoftener:  return "drop.fill"
        case .washer:         return "washer.fill"
        case .dryer:          return "dryer.fill"
        case .fridge:         return "refrigerator.fill"
        case .dishwasher:     return "dishwasher.fill"
        case .stove:          return "oven.fill"
        case .tool:           return "hammer.fill"
        case .electronics:    return "desktopcomputer"
        case .other:          return "shippingbox.fill"
        }
    }

    var group: UpkeepGroup {
        switch self {
        case .vehicle: return .vehicles
        case .home, .furnace, .airConditioner, .waterHeater, .waterSoftener: return .home
        case .washer, .dryer, .fridge, .dishwasher, .stove: return .appliances
        case .tool, .electronics, .other: return .other
        }
    }

    /// Serial numbers on vehicles are VINs.
    var serialLabel: String { self == .vehicle ? "VIN" : "Serial number" }
}

/// Section headings on the Upkeep tab.
enum UpkeepGroup: String, CaseIterable, Identifiable {
    case vehicles = "Vehicles"
    case home = "House"
    case appliances = "Appliances"
    case other = "Everything Else"
    var id: String { rawValue }
}

// ── Distance ──────────────────────────────────────────────────────────────────

enum DistanceUnit: String, CaseIterable, Identifiable {
    case km, mi
    var id: String { rawValue }

    var label: String { self == .km ? "Kilometres" : "Miles" }

    /// This phone's region, for new vehicles.
    static var regional: DistanceUnit {
        Locale.current.measurementSystem == .metric ? .km : .mi
    }

    func format(_ value: Int) -> String { "\(value.formatted()) \(rawValue)" }

    /// Used until there are readings to learn from: about 15,000 km a year.
    var assumedPerDay: Double { self == .km ? 41 : 25.5 }
}

struct OdometerReading: Codable, Hashable {
    var date: Date
    var value: Int
}

// ── Item ──────────────────────────────────────────────────────────────────────

struct UpkeepItemDoc: Codable, Identifiable {
    var id: String
    var photoIds: [String]? = nil
    var name: String                 // "RAV4"
    var kind: String                 // raw UpkeepKind
    var make: String? = nil
    var model: String? = nil
    var year: String? = nil
    /// VIN for vehicles.
    var serial: String? = nil
    var purchaseDate: Date? = nil
    var price: Double? = nil
    var store: String? = nil
    /// Last day it can go back to the store.
    var returnBy: Date? = nil
    var warrantyEnds: Date? = nil
    /// Policy number, who to call, what it covers.
    var warrantyNotes: String? = nil
    /// Oil type, filter part number, which tires are on which rims.
    var notes: String? = nil
    var distanceUnit: String? = nil  // raw DistanceUnit; nil = km
    /// Oldest first, one per day at most (UpkeepSchedule.adding).
    var odometer: [OdometerReading]? = nil
    /// Set when it's sold or thrown out. Its history is kept.
    var archivedAt: Date? = nil
    var createdAt: Date

    var kindEnum: UpkeepKind {
        get { UpkeepKind(rawValue: kind) ?? .other }
        set { kind = newValue.rawValue }
    }
    var unit: DistanceUnit { distanceUnit.flatMap(DistanceUnit.init(rawValue:)) ?? .km }
    var readings: [OdometerReading] { odometer ?? [] }
    var tracksDistance: Bool { kindEnum == .vehicle }
    var isArchived: Bool { archivedAt != nil }

    /// "2021 Toyota RAV4"; nil when none of it is filled in.
    var modelLine: String? {
        let parts = [year, make, model].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    // ── Warranty ──────────────────────────────────────────────────────────────

    enum WarrantyStatus: Equatable {
        case none, active, endingSoon(days: Int), ended
    }

    static let warrantySoonDays = 60

    func warrantyStatus(now: Date = .now) -> WarrantyStatus {
        guard let warrantyEnds else { return .none }
        let days = UpkeepSchedule.days(from: now, to: warrantyEnds)
        if days < 0 { return .ended }
        return days <= Self.warrantySoonDays ? .endingSoon(days: days) : .active
    }

    /// "Warranty until Mar 3, 2028", "Warranty ends in 12 days".
    func warrantyLabel(now: Date = .now) -> String? {
        guard let warrantyEnds else { return nil }
        let date = warrantyEnds.formatted(date: .abbreviated, time: .omitted)
        switch warrantyStatus(now: now) {
        case .none:                     return nil
        case .active:                   return "Warranty until \(date)"
        case .endingSoon(let days):     return "Warranty ends \(UpkeepSchedule.inDays(days))"
        case .ended:                    return "Warranty ended \(date)"
        }
    }

    /// Days left to return it, or nil once that's passed (or was never set).
    func returnDaysLeft(now: Date = .now) -> Int? {
        guard let returnBy else { return nil }
        let days = UpkeepSchedule.days(from: now, to: returnBy)
        return days >= 0 ? days : nil
    }
}

// ── Scheduling ────────────────────────────────────────────────────────────────

/// Mileage estimates and next due dates. Pure, so it's unit tested
/// (UpkeepScheduleTests).
///
/// The app can't know a car's odometer, so it works from the readings people
/// enter: it finds the usual distance per day and draws a straight line from
/// the last reading. The day a distance is reached depends only on the
/// readings, not on today, so it's stored on the chore
/// (`ChoreDoc.distanceDueDate`) and only changes when a reading does.
enum UpkeepSchedule {
    /// Ask for a new reading after this long.
    static let readingMaxAgeDays = 30
    static let maxReadings = 200

    static func days(from: Date, to: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: from), to: cal.startOfDay(for: to)).day ?? 0
    }

    static func inDays(_ days: Int) -> String {
        switch days {
        case 0:  return "today"
        case 1:  return "tomorrow"
        default: return "in \(days) days"
        }
    }

    // ── Odometer ──────────────────────────────────────────────────────────────

    /// Adds a reading in date order, replacing any from the same day.
    static func adding(_ reading: OdometerReading, to readings: [OdometerReading]) -> [OdometerReading] {
        let cal = Calendar.current
        var out = readings.filter { !cal.isDate($0.date, inSameDayAs: reading.date) }
        out.append(reading)
        return Array(out.sorted { $0.date < $1.date }.suffix(maxReadings))
    }

    /// Usual distance per day over the last year of readings, or the
    /// assumed average while there's under two weeks to go on.
    static func perDay(_ readings: [OdometerReading], unit: DistanceUnit) -> Double {
        guard let last = readings.last else { return unit.assumedPerDay }
        let recent = readings.filter { days(from: $0.date, to: last.date) <= 365 }
        // One reading a while ago is better than none from this year.
        let first = recent.count > 1 ? recent[0] : (readings.count > 1 ? readings[readings.count - 2] : last)
        let span = days(from: first.date, to: last.date)
        guard span >= 14, last.value > first.value else { return unit.assumedPerDay }
        return Double(last.value - first.value) / Double(span)
    }

    static func isLearned(_ readings: [OdometerReading], unit: DistanceUnit) -> Bool {
        perDay(readings, unit: unit) != unit.assumedPerDay
    }

    /// Where the odometer probably is on `date`; nil without any reading.
    static func estimate(on date: Date, readings: [OdometerReading], unit: DistanceUnit) -> Int? {
        guard let last = readings.last else { return nil }
        let ahead = Double(days(from: last.date, to: date)) * perDay(readings, unit: unit)
        return max(0, last.value + Int(ahead.rounded()))
    }

    /// The day the odometer probably reaches `distance`. Already there: the
    /// day of the last reading.
    static func date(reaching distance: Int, readings: [OdometerReading], unit: DistanceUnit) -> Date? {
        guard let last = readings.last else { return nil }
        let cal = Calendar.current
        let left = Double(distance - last.value)
        let ahead = left <= 0 ? 0 : Int((left / perDay(readings, unit: unit)).rounded())
        return cal.date(byAdding: .day, value: min(ahead, 36_500), to: cal.startOfDay(for: last.date))
    }

    static func needsReading(_ item: UpkeepItemDoc, now: Date = .now) -> Bool {
        guard item.tracksDistance, !item.isArchived else { return false }
        guard let last = item.readings.last else { return true }
        return days(from: last.date, to: now) >= readingMaxAgeDays
    }

    // ── Tasks ─────────────────────────────────────────────────────────────────

    /// "Every 8,000 km or 6 months", "Every year", or nil for a one-off.
    static func repeatLabel(_ chore: ChoreDoc, unit: DistanceUnit) -> String? {
        let time = chore.repeatIntervalEnum == .none ? nil : chore.repeatLabel
        guard let every = chore.everyDistance, every > 0 else { return time }
        let distance = "Every \(unit.format(every))"
        guard let time else { return distance }
        let short = time.hasPrefix("Every ") ? String(time.dropFirst(6)) : time
        return "\(distance) or \(short.prefix(1).lowercased() + short.dropFirst())"
    }

    /// The task after being done on `date`.
    ///
    /// Distance and most date repeats count from the day it was really done:
    /// an oil change two months late is next due six months after *that*.
    /// A yearly job keeps its season instead (tires in November stay in
    /// November) and moves on by whole years.
    static func advanced(_ chore: ChoreDoc, doneOn date: Date, odometer: Int?,
                         readings: [OdometerReading], unit: DistanceUnit) -> ChoreDoc {
        var next = chore
        guard chore.isRepeating else {
            next.isCompleted = true
            next.completedAt = date
            return next
        }
        next.isCompleted = false
        next.completedAt = nil
        next.completedByMembers = []

        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        if chore.repeatIntervalEnum == .none {
            next.dueDate = nil
            next.dueDateTypeEnum = .none
        } else if chore.repeatIntervalEnum == .yearly, chore.everyDistance == nil, let due = chore.dueDate {
            // The first season at least four months after it was done: a bit
            // early counts for this year's, very early doesn't skip a year.
            var candidate = due
            while days(from: day, to: candidate) < 120, let later = chore.nextDueDate(from: candidate) {
                candidate = later
            }
            next.dueDate = candidate
            next.dueDateTypeEnum = .specificDate
        } else {
            next.dueDate = chore.nextDueDate(from: day)
            next.dueDateTypeEnum = .specificDate
            next.hasDueTime = false
        }

        if let every = chore.everyDistance, every > 0 {
            let at = odometer ?? estimate(on: date, readings: readings, unit: unit)
            next.dueDistance = at.map { $0 + every }
        }
        return withDistanceDate(next, readings: readings, unit: unit)
    }

    /// Recomputes the estimated day a distance task comes due.
    static func withDistanceDate(_ chore: ChoreDoc, readings: [OdometerReading], unit: DistanceUnit) -> ChoreDoc {
        var out = chore
        out.distanceDueDate = chore.dueDistance.flatMap { date(reaching: $0, readings: readings, unit: unit) }
        return out
    }
}
