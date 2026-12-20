// UpkeepTemplates.swift
// Common jobs offered under "Add Task" for each kind of item. They only
// prefill the chore form; nothing is added until it's saved. Intervals are
// typical ones, and the form says to check the manual.

import Foundation

struct UpkeepTemplate: Identifiable {
    let title: String
    /// Kilometres; miles are rounded from it.
    var km: Int? = nil
    var miles: Int? = nil
    var repeats: RepeatInterval = .none
    var rule: CustomRepeatRule? = nil
    /// Seasonal jobs start on the next one of these (month, day).
    var season: (month: Int, day: Int)? = nil
    var supplies: [String] = []

    var id: String { title }

    private static func every(_ n: Int, _ unit: RepeatUnit) -> CustomRepeatRule {
        CustomRepeatRule(interval: n, unit: unit)
    }

    static func forKind(_ kind: UpkeepKind) -> [UpkeepTemplate] {
        switch kind {
        case .vehicle:
            return [
                UpkeepTemplate(title: "Oil change", km: 8_000, miles: 5_000, repeats: .customEvery,
                               rule: every(6, .months), supplies: ["Engine oil", "Oil filter"]),
                UpkeepTemplate(title: "Put on winter tires", repeats: .yearly, season: (11, 15)),
                UpkeepTemplate(title: "Put on summer tires", repeats: .yearly, season: (4, 15)),
                UpkeepTemplate(title: "Rotate tires", km: 10_000, miles: 6_000),
                UpkeepTemplate(title: "Replace engine air filter", km: 24_000, miles: 15_000,
                               supplies: ["Engine air filter"]),
                UpkeepTemplate(title: "Check brakes", repeats: .yearly),
                UpkeepTemplate(title: "Renew registration", repeats: .yearly),
            ]
        case .home:
            return [
                UpkeepTemplate(title: "Test smoke and CO alarms", repeats: .customEvery, rule: every(6, .months)),
                UpkeepTemplate(title: "Clean eavestroughs", repeats: .yearly, season: (11, 1)),
                UpkeepTemplate(title: "Clean dryer vent", repeats: .yearly),
                UpkeepTemplate(title: "Shut off outdoor taps", repeats: .yearly, season: (10, 25)),
            ]
        case .furnace:
            return [
                UpkeepTemplate(title: "Replace furnace filter", repeats: .customEvery, rule: every(3, .months),
                               supplies: ["Furnace filter"]),
                UpkeepTemplate(title: "Furnace service", repeats: .yearly, season: (9, 15)),
            ]
        case .airConditioner:
            return [
                UpkeepTemplate(title: "Clean AC filter", repeats: .customEvery, rule: every(3, .months)),
                UpkeepTemplate(title: "AC service", repeats: .yearly, season: (5, 1)),
            ]
        case .waterHeater:
            return [
                UpkeepTemplate(title: "Flush water heater", repeats: .yearly),
                UpkeepTemplate(title: "Check anode rod", repeats: .customEvery, rule: every(3, .years)),
            ]
        case .waterSoftener:
            return [
                UpkeepTemplate(title: "Add softener salt", repeats: .monthly, supplies: ["Softener salt"]),
                UpkeepTemplate(title: "Clean brine tank", repeats: .yearly),
            ]
        case .washer:
            return [
                UpkeepTemplate(title: "Clean washer drum", repeats: .monthly),
                UpkeepTemplate(title: "Check washer hoses", repeats: .yearly),
            ]
        case .dryer:
            return [UpkeepTemplate(title: "Clean dryer vent", repeats: .yearly)]
        case .fridge:
            return [
                UpkeepTemplate(title: "Replace water filter", repeats: .customEvery, rule: every(6, .months),
                               supplies: ["Fridge water filter"]),
                UpkeepTemplate(title: "Clean fridge coils", repeats: .yearly),
            ]
        case .dishwasher:
            return [UpkeepTemplate(title: "Clean dishwasher filter", repeats: .monthly)]
        case .stove:
            return [UpkeepTemplate(title: "Clean range hood filter", repeats: .customEvery, rule: every(3, .months))]
        case .tool, .electronics, .other:
            return []
        }
    }

    /// A draft chore for `item`, first due one interval after `last` (the
    /// same job in its history) or from now, or at the next season.
    func draft(for item: UpkeepItemDoc, last: ServiceRecordDoc? = nil, now: Date = .now) -> ChoreDoc {
        let cal = Calendar.current
        var chore = ChoreDoc.upkeepDraft(itemId: item.id, title: title)
        chore.repeatIntervalEnum = repeats
        chore.customRepeat = rule
        chore.supplies = supplies.isEmpty ? nil : supplies
        if let season {
            chore.dueDate = cal.nextDate(after: now, matching: DateComponents(month: season.month, day: season.day),
                                         matchingPolicy: .nextTime)
        } else if repeats != .none {
            chore.dueDate = chore.nextDueDate(from: cal.startOfDay(for: last?.date ?? now))
        }
        if chore.dueDate != nil { chore.dueDateTypeEnum = .specificDate }
        if item.tracksDistance, let every = item.unit == .km ? km : miles {
            chore.everyDistance = every
            let start = last.map { $0.odometer ?? UpkeepSchedule.estimate(on: $0.date, readings: item.readings, unit: item.unit) }
                ?? UpkeepSchedule.estimate(on: now, readings: item.readings, unit: item.unit)
            chore.dueDistance = start.map { $0 + every }
            chore = UpkeepSchedule.withDistanceDate(chore, readings: item.readings, unit: item.unit)
        }
        return chore
    }
}

extension ChoreDoc {
    /// A blank task for an upkeep item.
    static func upkeepDraft(itemId: String, title: String = "") -> ChoreDoc {
        ChoreDoc(id: UUID().uuidString, title: title, notes: nil, assignedToMembers: [],
                 dueDateType: DueDateType.none.rawValue, dueDate: nil, repeatInterval: 0,
                 isCompleted: false, completedAt: nil, completedByMembers: [],
                 categoryId: nil, sortOrder: 0, createdAt: Date(), upkeepItemId: itemId)
    }
}
