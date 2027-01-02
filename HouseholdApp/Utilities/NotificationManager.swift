// NotificationManager.swift
// Local reminders for everything in the app with a date: chore due dates,
// shopping need-by dates, garden harvests, plant care, trip starts, planned
// meals, and upkeep (its tasks, warranties, return deadlines, odometer readings).
//
// Each store hands over its latest snapshot (update(chores:) etc.), and the
// whole set of reminders is rebuilt in one pass, shortly after the last
// change. One pass lets it keep the soonest reminders when there are more
// than iOS will hold: it keeps only the 64 soonest pending local
// notifications per app and silently drops the rest.
//
// What fires, and when, is device-local (NotifCategory's UserDefaults keys),
// so each phone chooses its own. Identifiers start with "hh-"; a rebuild
// replaces every pending request with that prefix.

import Foundation
import UserNotifications

/// The device's reminder settings, read fresh for each rebuild.
private struct NotifPrefs {
    private let d = UserDefaults.standard
    let timeMinutes: Int
    let filter: NotifChoreFilter
    let me: Int

    init() {
        timeMinutes = d.integer(forKey: NotifCategory.timeKey)
        filter = NotifChoreFilter(rawValue: d.string(forKey: "notifChoreFilter") ?? "") ?? .all
        me = d.integer(forKey: "myMemberIndex")
    }

    func isOn(_ c: NotifCategory) -> Bool  { d.bool(forKey: c.onKey) }
    func dayOf(_ c: NotifCategory) -> Bool { d.bool(forKey: c.dayOfKey) }
    func ahead(_ c: NotifCategory) -> Int  { d.integer(forKey: c.aheadKey) }

    /// "Remind me about": empty assignees means everyone.
    func includes(_ assignees: [Int]) -> Bool {
        switch filter {
        case .all:    return true
        case .mine:   return assignees.isEmpty || assignees.contains(me)
        case .shared: return assignees.isEmpty
        }
    }
}

@MainActor
final class NotificationManager {

    static let shared = NotificationManager()
    private init() {}

    private let center = UNUserNotificationCenter.current()
    private let idPrefix = "hh-"
    /// Under iOS's 64, with some headroom.
    private let maxPending = 60

    private var chores:   [ChoreDoc] = []
    private var shopping: [ShoppingItemDoc] = []
    private var plants:   [GardenPlantDoc] = []
    private var housePlants: [HousePlantDoc] = []
    private var plantCare:   [PlantCareDoc] = []
    private var trips:    [TripDoc] = []
    private var packing:  [PackingItemDoc] = []
    private var meals:    [MealDoc] = []
    private var upkeep:   [UpkeepItemDoc] = []

    /// Bumped by each change; a rebuild that's been overtaken stops.
    private var generation = 0

    // MARK: - Permission

    /// Asks for notification permission the first time, no-ops if already determined.
    func requestPermissionIfNeeded() async {
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    // MARK: - Inputs (called from each store's snapshot listener)

    func update(chores: [ChoreDoc])          { self.chores = chores;   setNeedsRebuild() }
    func update(shopping: [ShoppingItemDoc]) { self.shopping = shopping; setNeedsRebuild() }
    func update(plants: [GardenPlantDoc])    { self.plants = plants;   setNeedsRebuild() }
    func update(housePlants: [HousePlantDoc]) { self.housePlants = housePlants; setNeedsRebuild() }
    func update(plantCare: [PlantCareDoc])    { self.plantCare = plantCare;     setNeedsRebuild() }
    func update(trips: [TripDoc])            { self.trips = trips;     setNeedsRebuild() }
    func update(packing: [PackingItemDoc])   { self.packing = packing; setNeedsRebuild() }
    func update(meals: [MealDoc])            { self.meals = meals;     setNeedsRebuild() }
    func update(upkeep: [UpkeepItemDoc])     { self.upkeep = upkeep;   setNeedsRebuild() }

    /// Rebuilds every reminder shortly after the last call. Call after a
    /// settings change too.
    func setNeedsRebuild() {
        generation += 1
        let gen = generation
        Task {
            // At launch every store snapshots at once; wait for them to settle.
            try? await Task.sleep(for: .milliseconds(400))
            guard gen == generation else { return }
            let requests = buildRequests()
            let pending = await center.pendingNotificationRequests()
            guard gen == generation else { return }
            let old = pending.map(\.identifier).filter { $0.hasPrefix(idPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            #if DEBUG
            print("[Notifications] Scheduled \(requests.count):",
                  requests.map { "\($0.identifier) \($0.content.title) — \($0.content.body)" })
            #endif
            for request in requests {
                let id = request.identifier
                center.add(request) { error in
                    if let error { print("[Notifications] Failed to add \(id): \(error)") }
                }
            }
        }
    }

    // MARK: - Building

    private struct Entry {
        let id: String
        let date: Date
        let title: String
        let body: String
        let category: NotifCategory
    }

    private func buildRequests() -> [UNNotificationRequest] {
        let prefs = NotifPrefs()
        var entries: [Entry] = []

        // Upkeep tasks follow the Upkeep settings, even when shown in Chores.
        for chore in chores where !chore.isCompleted && prefs.includes(chore.assignedToMembers) {
            let category: NotifCategory = chore.upkeepItemId == nil ? .chores : .upkeep
            if prefs.isOn(category) { entries += choreEntries(chore, category, prefs) }
        }
        if prefs.isOn(.upkeep) {
            for item in upkeep where !item.isArchived { entries += upkeepEntries(item, prefs) }
        }
        if prefs.isOn(.shopping) {
            for item in shopping where !item.isPurchased && prefs.includes(item.assignedToMembers) {
                guard let due = item.needByDate else { continue }
                let timed = item.hasNeedByTime == true
                let time = timed ? " by \(due.formatted(date: .omitted, time: .shortened))" : ""
                entries += dated(.shopping, id: item.id, title: item.nameSafe, date: due,
                                 timed: timed, prefs) { "Needed \(Self.when($0))\(time)" }
            }
        }
        if prefs.isOn(.garden) {
            let growing = plants.filter { !$0.isFullyHarvested }.map { (id: $0.id, name: $0.nameSafe, harvests: $0.pendingHarvests) }
                + housePlants.map { (id: $0.id, name: $0.name, harvests: $0.pendingHarvests) }
            for plant in growing {
                for harvest in plant.harvests {
                    let amount = harvest.amount.flatMap { $0.isEmpty ? nil : $0 }
                    entries += dated(.garden, id: "\(plant.id)-\(harvest.id)", title: plant.name,
                                     date: harvest.expectedDate, timed: false, prefs) { days in
                        if let amount { return "\(amount) ready to pick \(Self.when(days))" }
                        return "Ready to harvest \(Self.when(days))"
                    }
                }
            }
        }
        if prefs.isOn(.plantCare) { entries += plantCareEntries(prefs) }
        if prefs.isOn(.trips) {
            for trip in trips where !trip.archived {
                let items = packing.filter { $0.tripId == trip.id }
                let left = items.filter { !$0.isPacked }.count
                let packed = items.isEmpty ? ""
                    : left == 0 ? " · All packed"
                    : " · \(left) \(left == 1 ? "item" : "items") left to pack"
                let body: (Int) -> String = { "Starts \(Self.when($0))\(packed)" }
                if let custom = trip.reminders {
                    // The trip's own schedule replaces this phone's default.
                    let base = "\(idPrefix)trips-\(trip.id)"
                    for days in Set(custom.daysBefore) {
                        guard let fire = fireDate(trip.startDate, daysBefore: days, timed: false,
                                                  prefs, minutes: custom.minutes) else { continue }
                        entries.append(Entry(id: "\(base)-d\(days)", date: fire, title: trip.nameSafe,
                                             body: body(days), category: .trips))
                    }
                } else {
                    entries += dated(.trips, id: trip.id, title: trip.nameSafe, date: trip.startDate,
                                     timed: false, prefs, body: body)
                }
            }
        }
        if prefs.isOn(.meals) {
            for meal in meals where !meal.archived && prefs.includes(meal.assignedToMembers) {
                let type = meal.mealTypeEnum.label
                let title = meal.name?.isEmpty == false ? "\(type): \(meal.displayName)" : type
                let missing = meal.missingIngredients.count
                let need = missing == 0 ? ""
                    : " · \(missing) \(missing == 1 ? "ingredient" : "ingredients") needed"
                entries += dated(.meals, id: meal.id, title: title, date: meal.day,
                                 timed: false, prefs) { "On the menu \(Self.when($0))\(need)" }
            }
        }

        let now = Date()
        let soonest = entries.filter { $0.date > now }
            .sorted { $0.date < $1.date }
            .prefix(maxPending)

        let cal = Calendar.current
        return soonest.map { entry in
            let content = UNMutableNotificationContent()
            content.title = entry.title
            content.body = entry.body
            content.sound = .default
            content.userInfo = ["category": entry.category.rawValue]
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: entry.date)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            return UNNotificationRequest(identifier: entry.id, content: content, trigger: trigger)
        }
    }

    /// Warranty, return deadline and odometer reminders. Fixed lead times:
    /// they need more notice than a chore does.
    private func upkeepEntries(_ item: UpkeepItemDoc, _ prefs: NotifPrefs) -> [Entry] {
        let base = "\(idPrefix)upkeep-\(item.id)"
        var out: [Entry] = []
        func add(_ key: String, _ date: Date, _ daysBefore: Int, _ body: String) {
            guard let fire = fireDate(date, daysBefore: daysBefore, timed: false, prefs) else { return }
            out.append(Entry(id: "\(base)-\(key)", date: fire, title: item.name, body: body, category: .upkeep))
        }
        if let ends = item.warrantyEnds {
            for days in [30, 7] {
                add("warranty\(days)", ends, days, "Warranty ends \(Self.when(days)). Check for anything it should cover.")
            }
        }
        if let by = item.returnBy {
            for days in [3, 0] { add("return\(days)", by, days, "Last day to return it is \(Self.when(days))") }
        }
        // Only worth asking when something depends on it.
        if item.tracksDistance, let last = item.readings.last,
           chores.contains(where: { $0.upkeepItemId == item.id && $0.dueDistance != nil && !$0.isCompleted }) {
            add("odometer", last.date, -UpkeepSchedule.readingMaxAgeDays,
                "What's on the odometer? A new reading keeps its reminders right.")
        }
        return out
    }

    /// One reminder a day for everything plants need, so ten plants don't send
    /// ten notifications. Anything overdue joins the next one.
    private func plantCareEntries(_ prefs: NotifPrefs) -> [Entry] {
        let cal = Calendar.current
        let now = Date()
        let today = cal.startOfDay(for: now)
        var jobs = PlantCareEntry.all(plantCare, indoor: housePlants, garden: plants)
            .map { (due: $0.care.nextDue, job: $0.care.labelBeforePlant, plant: $0.plantName) }
        jobs += housePlants.compactMap { plant in
            plant.nextPhotoDue.map { (due: $0, job: "New photo of", plant: plant.name) }
        }
        var out: [Entry] = []
        func add(_ byDay: [Date: [(due: Date, job: String, plant: String)]], daysBefore: Int, key: String) {
            for (day, jobs) in byDay {
                guard let fire = fireDate(day, daysBefore: daysBefore, timed: false, prefs) else { continue }
                let ordered = jobs.sorted { ($0.due, $0.plant) < ($1.due, $1.plant) }
                out.append(Entry(id: "\(idPrefix)plantCare-\(Int(day.timeIntervalSince1970))-\(key)", date: fire,
                                 title: daysBefore == 0 ? "Plant care today" : "Plant care \(Self.when(daysBefore))",
                                 body: PlantCareSchedule.summary(ordered.map { ($0.job, $0.plant) }), category: .plantCare))
            }
        }
        if prefs.dayOf(.plantCare) {
            // Today's reminder time may have passed: then it's tomorrow's.
            let todayFire = fireDate(today, daysBefore: 0, timed: false, prefs) ?? now
            let next = todayFire > now ? today : cal.date(byAdding: .day, value: 1, to: today) ?? today
            add(Dictionary(grouping: jobs) { max(cal.startOfDay(for: $0.due), next) }, daysBefore: 0, key: "0")
        }
        let ahead = prefs.ahead(.plantCare)
        if ahead > 0 {
            add(Dictionary(grouping: jobs) { cal.startOfDay(for: $0.due) }, daysBefore: ahead, key: "ahead")
        }
        return out
    }

    private func choreEntries(_ chore: ChoreDoc, _ category: NotifCategory, _ prefs: NotifPrefs) -> [Entry] {
        let cal = Calendar.current
        let (type, dueDate, timed, isEstimate) = chore.activeDue
        let title = chore.upkeepItemId.flatMap { id in upkeep.first { $0.id == id } }
            .map { "\($0.name): \(chore.titleSafe)" } ?? chore.titleSafe
        switch type {
        case .specificDate:
            guard let due = dueDate else { return [] }
            let time = timed ? " at \(due.formatted(date: .omitted, time: .shortened))" : ""
            return dated(category, id: chore.id, title: title, date: due,
                         timed: timed, prefs) { "\(isEstimate ? "Probably due" : "Due") \(Self.when($0))\(time)" }

        case .week, .month:
            // One reminder when the period starts.
            guard prefs.dayOf(category), let due = dueDate else { return [] }
            let isWeek = type == .week
            guard let start = cal.dateInterval(of: isWeek ? .weekOfYear : .month, for: due)?.start,
                  let fire = fireDate(start, daysBefore: 0, timed: false, prefs)
            else { return [] }
            return [Entry(id: "\(idPrefix)\(category.rawValue)-\(chore.id)-0", date: fire, title: title,
                          body: isWeek ? "Due this week" : "Due this month", category: category)]

        case .none:
            return []
        }
    }

    /// The day-of and early reminders for one dated thing. `body` gets the
    /// number of days before (0 = on the day).
    private func dated(_ category: NotifCategory, id: String, title: String, date: Date,
                       timed: Bool, _ prefs: NotifPrefs, body: (Int) -> String) -> [Entry] {
        var out: [Entry] = []
        let base = "\(idPrefix)\(category.rawValue)-\(id)"
        if prefs.dayOf(category),
           let fire = fireDate(date, daysBefore: 0, timed: timed, prefs) {
            out.append(Entry(id: "\(base)-0", date: fire, title: title, body: body(0), category: category))
        }
        let ahead = prefs.ahead(category)
        if ahead > 0, let fire = fireDate(date, daysBefore: ahead, timed: timed, prefs) {
            out.append(Entry(id: "\(base)-ahead", date: fire, title: title, body: body(ahead), category: category))
        }
        return out
    }

    /// Timed things remind at their own time; the rest at `minutes` if given
    /// (a trip's own reminder time), else the phone's reminder time.
    private func fireDate(_ date: Date, daysBefore: Int, timed: Bool, _ prefs: NotifPrefs,
                          minutes: Int? = nil) -> Date? {
        let cal = Calendar.current
        guard let day = cal.date(byAdding: .day, value: -daysBefore, to: date) else { return nil }
        if timed { return day }
        let m = minutes ?? prefs.timeMinutes
        return cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: day)
    }

    private static func when(_ days: Int) -> String {
        switch days {
        case 0:  return "today"
        case 1:  return "tomorrow"
        case 7:  return "in a week"
        case 14: return "in 2 weeks"
        default: return "in \(days) days"
        }
    }
}
