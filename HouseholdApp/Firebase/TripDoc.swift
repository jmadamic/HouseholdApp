// TripDoc.swift
// Firestore-backed model for a trip or event being packed for.
// Lives at /households/{id}/trips/{tripId}.

import Foundation

struct TripDoc: Codable, Identifiable {
    var id: String
    var name: String
    var startDate: Date
    var endDate: Date
    var notes: String?
    var createdAt: Date
    /// Archived trips keep their packing list but leave the main list, the
    /// trip pickers, and auto-cleanup. Optional + defaulted for backward compat.
    var isArchived: Bool? = nil
    /// This trip's own reminders, shared by every phone. nil = each phone's
    /// default (Settings → Notifications → Trips). Optional for older builds.
    var reminders: TripReminders? = nil

    var archived: Bool { isArchived == true }
    var nameSafe: String { name }

    /// "Jul 10–14" / "Jul 30 – Aug 2" / single day "Jul 10".
    var dateRangeLabel: String {
        let cal = Calendar.current
        if cal.isDate(startDate, inSameDayAs: endDate) {
            return startDate.formatted(.dateTime.month(.abbreviated).day())
        }
        let start = startDate.formatted(.dateTime.month(.abbreviated).day())
        let end: String
        if cal.isDate(startDate, equalTo: endDate, toGranularity: .month) {
            end = endDate.formatted(.dateTime.day())
        } else {
            end = endDate.formatted(.dateTime.month(.abbreviated).day())
        }
        return "\(start)–\(end)"
    }

    /// Days until the trip starts (negative once started).
    var daysUntilStart: Int {
        Calendar.current.dateComponents([.day],
            from: Calendar.current.startOfDay(for: .now),
            to: Calendar.current.startOfDay(for: startDate)).day ?? 0
    }

    var countdownLabel: String? {
        let d = daysUntilStart
        if d > 1  { return "in \(d) days" }
        if d == 1 { return "tomorrow" }
        if d == 0 { return "today" }
        if Calendar.current.startOfDay(for: .now) <= Calendar.current.startOfDay(for: endDate) {
            return "ongoing"
        }
        return nil   // past
    }
}

/// Custom reminders for one trip.
struct TripReminders: Codable, Equatable {
    /// Days before the start to remind (0 = on the day). Empty = no reminders
    /// for this trip.
    var daysBefore: [Int] = [0, 1]
    /// Time of day in minutes after midnight; nil = the phone's reminder time.
    var minutes: Int? = nil

    /// The choices offered in the trip form.
    static let options = [0, 1, 2, 3, 7, 14, 30]

    static func label(_ days: Int) -> String {
        switch days {
        case 0:  return "On the day it starts"
        case 1:  return "1 day before"
        case 7:  return "1 week before"
        case 14: return "2 weeks before"
        default: return "\(days) days before"
        }
    }

    static func shortLabel(_ days: Int) -> String {
        switch days {
        case 0:  return "day of"
        case 7:  return "1 wk"
        case 14: return "2 wk"
        default: return "\(days) d"
        }
    }

    /// "2 wk, 1 d, day of" for the trip row; nil when there are none.
    var summary: String? {
        let days = Array(Set(daysBefore)).sorted(by: >)
        guard !days.isEmpty else { return nil }
        return days.map(Self.shortLabel).joined(separator: ", ")
    }
}
