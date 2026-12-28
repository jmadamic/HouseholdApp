// PlantCareDoc.swift
// One repeating care job (water, fertilize, repot…) for an indoor plant or a
// garden plant. Lives at /households/{id}/plantCare/{careId}.
//
// Its own collection rather than fields on the plant: an older build that
// re-saves a garden plant drops fields it doesn't know, and two phones
// checking off different jobs on one plant would overwrite each other.
// `PlantCareSchedule` holds all the date math (pure, tested in PlantCareTests).

import SwiftUI

enum PlantCareKind: String, CaseIterable, Identifiable {
    case water, mist, fertilize, rotate, trim, repot, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .water:     return "Water"
        case .mist:      return "Mist"
        case .fertilize: return "Fertilize"
        case .rotate:    return "Rotate"
        case .trim:      return "Trim"
        case .repot:     return "Repot"
        case .custom:    return "Something Else"
        }
    }

    var icon: String {
        switch self {
        case .water:     return "drop.fill"
        case .mist:      return "humidity.fill"
        case .fertilize: return "leaf.arrow.circlepath"
        case .rotate:    return "arrow.triangle.2.circlepath"
        case .trim:      return "scissors"
        case .repot:     return "arrow.up.bin.fill"
        case .custom:    return "checklist"
        }
    }

    var color: Color {
        switch self {
        case .water, .mist: return .blue
        case .fertilize:    return .green
        case .rotate:       return .indigo
        case .trim:         return .orange
        case .repot:        return .brown
        case .custom:       return .teal
        }
    }

    /// A starting point; people set their own.
    var suggested: (every: Int, unit: PlantCareUnit) {
        switch self {
        case .water:     return (7, .days)
        case .mist:      return (3, .days)
        case .fertilize: return (1, .months)
        case .rotate:    return (2, .weeks)
        case .trim:      return (3, .months)
        case .repot:     return (12, .months)
        case .custom:    return (1, .months)
        }
    }
}

enum PlantCareUnit: String, CaseIterable, Identifiable {
    case days, weeks, months

    var id: String { rawValue }
    var component: Calendar.Component {
        switch self {
        case .days:   return .day
        case .weeks:  return .weekOfYear
        case .months: return .month
        }
    }

    /// "day", "3 weeks"
    func phrase(_ n: Int) -> String { n == 1 ? String(rawValue.dropLast()) : "\(n) \(rawValue)" }
}

struct PlantCareDoc: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    /// A HousePlantDoc or GardenPlantDoc ID.
    var plantId: String
    var kind: String                // PlantCareKind raw value
    /// For custom jobs.
    var title: String? = nil
    var every: Int
    var unit: String                // PlantCareUnit raw value
    /// Interval in the winter months, in the same unit; nil = same all year.
    var winterEvery: Int? = nil
    var nextDue: Date
    var lastDoneAt: Date? = nil
    /// Recent times it was done, oldest first (`PlantCareSchedule.historyLimit`).
    var doneDates: [Date]? = nil
    var showInChores: Bool? = nil
    var createdAt: Date = Date()

    /// An unknown kind (from a newer build) reads as custom.
    var kindEnum: PlantCareKind { PlantCareKind(rawValue: kind) ?? .custom }
    var unitEnum: PlantCareUnit { PlantCareUnit(rawValue: unit) ?? .days }

    var label: String {
        if kindEnum == .custom, let title, !title.isEmpty { return title }
        return kindEnum.label
    }

    /// The label as it goes before a plant's name: "Water" Fern, but
    /// "Pinch the tips:" Basil, since a custom title may not read on.
    var labelBeforePlant: String { kindEnum == .custom ? label + ":" : label }

    static func new(_ kind: PlantCareKind, plantId: String, from now: Date = .now) -> PlantCareDoc {
        let (every, unit) = kind.suggested
        var care = PlantCareDoc(plantId: plantId, kind: kind.rawValue, every: every, unit: unit.rawValue, nextDue: now)
        care.nextDue = PlantCareSchedule.nextDue(care, after: now)
        return care
    }
}

// MARK: - Schedule

enum PlantCareSchedule {
    static let historyLimit = 60

    /// Regions where winter is May to August.
    private static let southern: Set<String> = [
        "AU", "NZ", "ZA", "AR", "CL", "UY", "PY", "BO", "PE", "BR", "NA", "BW", "ZW", "MZ", "MG", "LS", "SZ",
        "ZM", "MW", "AO", "FJ", "MU", "RE", "NC", "VU", "WS", "TO", "PG",
    ]
    static var isSouthern: Bool { southern.contains(Locale.current.region?.identifier ?? "") }

    /// The low-light months, when most indoor plants need less.
    static func isWinter(_ date: Date, southern: Bool = isSouthern) -> Bool {
        let month = Calendar.current.component(.month, from: date)
        return (southern ? [5, 6, 7, 8] : [11, 12, 1, 2]).contains(month)
    }
    static func winterMonths(southern: Bool = isSouthern) -> String { southern ? "May to August" : "November to February" }

    /// Counts from the day it was done, not the day it was due.
    static func nextDue(_ care: PlantCareDoc, after done: Date, southern: Bool = isSouthern) -> Date {
        let cal = Calendar.current
        let start = cal.startOfDay(for: done)
        let every = isWinter(done, southern: southern) ? (care.winterEvery ?? care.every) : care.every
        return cal.date(byAdding: care.unitEnum.component, value: max(1, every), to: start) ?? start
    }

    static func done(_ care: PlantCareDoc, on date: Date = .now, southern: Bool = isSouthern) -> PlantCareDoc {
        var next = care
        next.lastDoneAt = date
        next.doneDates = Array(((care.doneDates ?? []) + [date]).suffix(historyLimit))
        next.nextDue = nextDue(care, after: date, southern: southern)
        return next
    }

    /// "Not yet": ask again in `days`, without counting it as done.
    static func snoozed(_ care: PlantCareDoc, days: Int, from now: Date = .now) -> PlantCareDoc {
        let cal = Calendar.current
        var next = care
        next.nextDue = cal.date(byAdding: .day, value: days, to: cal.startOfDay(for: now)) ?? care.nextDue
        return next
    }

    /// Days until due; negative when overdue.
    static func daysLeft(_ due: Date, now: Date = .now) -> Int { UpkeepSchedule.days(from: now, to: due) }

    static func dueLabel(_ due: Date, now: Date = .now) -> String {
        let days = daysLeft(due, now: now)
        switch days {
        case ..<(-1): return "\(-days) days overdue"
        case -1:      return "1 day overdue"
        case 0:       return "Today"
        case 1:       return "Tomorrow"
        case 2...6:   return due.formatted(.dateTime.weekday(.wide))
        default:      return due.formatted(.dateTime.month(.abbreviated).day())
        }
    }

    /// "Every 7 days, every 14 in winter"
    static func repeatLabel(_ care: PlantCareDoc) -> String {
        let base = "Every \(care.unitEnum.phrase(care.every))"
        guard let winter = care.winterEvery, winter != care.every else { return base }
        return "\(base), \(care.unitEnum.phrase(winter)) in winter"
    }

    // MARK: Reminder text

    /// One line for a day's care, grouped by job: "Water Fern, Ivy and 2 more
    /// · Fertilize Fern". `jobs` are (job label, plant name) pairs.
    static func summary(_ jobs: [(job: String, plant: String)]) -> String {
        var order: [String] = []
        var plants: [String: [String]] = [:]
        for (job, plant) in jobs {
            if plants[job] == nil { order.append(job) }
            plants[job, default: []].append(plant)
        }
        return order.map { "\($0) \(names(plants[$0] ?? []))" }.joined(separator: " · ")
    }

    private static func names(_ all: [String]) -> String {
        switch all.count {
        case 0:  return ""
        case 1:  return all[0]
        case 2:  return "\(all[0]) and \(all[1])"
        case 3:  return "\(all[0]), \(all[1]) and \(all[2])"
        default: return "\(all[0]), \(all[1]) and \(all.count - 2) more"
        }
    }
}
