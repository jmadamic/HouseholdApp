// GardenPlantDoc.swift
// Firestore-backed model for an outdoor plant. See PlantDoc for what it
// shares with indoor ones.
// Lives at /households/{id}/gardenPlants/{plantId}.
//
// A plant can produce MULTIPLE harvests over a season (raspberries every
// week, zucchini in waves). Each harvest has its own expected date and an
// optional amount ("2 zucchinis", "some raspberries"). The shopping list
// surfaces a "growing" hint on items matching a plant whose next harvest
// is ready or close, so you can hold off buying it.

import Foundation

// ── One expected harvest ──────────────────────────────────────────────────────

struct PlantHarvest: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    /// When this batch is expected to be ready.
    var expectedDate: Date
    /// How much: "2 zucchinis", "some raspberries", "a basket". Optional.
    var amount: String?
    var isHarvested: Bool = false
    var harvestedAt: Date? = nil

    var daysUntilReady: Int {
        Calendar.current.dateComponents([.day],
            from: Calendar.current.startOfDay(for: .now),
            to: Calendar.current.startOfDay(for: expectedDate)).day ?? 0
    }

    /// "Ready now" / "ready tomorrow" / "ready in 5 days" / "ready Jun 3",
    /// prefixed with the amount when given: "2 zucchinis ready now".
    var readyLabel: String {
        let when: String
        let d = daysUntilReady
        if d <= 0       { when = "ready now" }
        else if d == 1  { when = "ready tomorrow" }
        else if d <= 14 { when = "ready in \(d) days" }
        else            { when = "ready \(expectedDate.formatted(.dateTime.month(.abbreviated).day()))" }
        if let amount, !amount.isEmpty { return "\(amount) \(when)" }
        return when.prefix(1).uppercased() + when.dropFirst()
    }
}

// ── Plant ─────────────────────────────────────────────────────────────────────

struct GardenPlantDoc: Codable, Identifiable, PlantDoc {
    var id: String
    /// Photo IDs at /households/{id}/photos (see PhotoStore). Optional +
    /// defaulted so older documents and builds are unaffected.
    var photoIds: [String]? = nil
    var name: String              // e.g. "Zucchini"
    var quantity: String?         // e.g. "3 plants", "1 row"
    /// Legacy single-harvest fields — still written (mirrored from the
    /// harvests list) so older app builds and existing documents keep
    /// working. Prefer `allHarvests` in new code.
    var expectedReadyDate: Date
    var plantedAt: Date?
    var notes: String?
    var isHarvested: Bool
    var harvestedAt: Date?
    var createdAt: Date
    /// The season's expected harvests; empty = none wanted. nil means a
    /// pre-harvests document: `allHarvests` synthesizes one entry from the
    /// legacy fields.
    var harvests: [PlantHarvest]? = nil
    /// True for plants that are simply ready whenever you need them (herbs,
    /// cut-and-come-again greens). No dated harvests; never auto-completes
    /// or cleans up. Optional + defaulted for backward compat.
    var isAlwaysReady: Bool? = nil
    /// Set when the plant is marked "done for the season" — any plant,
    /// including always-ready herbs and ones with harvests still pending.
    /// It then counts as finished and is auto-deleted 7 days after this
    /// date. Optional + defaulted for backward compat; nil = still growing.
    var seasonEndedAt: Date? = nil

    /// Shared with indoor plants since 2.7 (11).
    var room: String? = nil
    var light: String? = nil
    var pot: String? = nil
    var photoReminder: Bool? = nil
    /// When each of `photoIds` was taken, by photo ID. The IDs stay the list
    /// that counts: every build reads and deletes by it. One missing here
    /// (added by an older build) dates from when the plant was added.
    var photoDates: [String: Date]? = nil

    var side: PlantSide { .outdoor }
    var isFinished: Bool { isFullyHarvested }
    var startedAt: Date? {
        get { plantedAt }
        set { plantedAt = newValue }
    }
    var plantPhotos: [PlantPhoto] {
        get { (photoIds ?? []).map { PlantPhoto(id: $0, takenAt: photoDates?[$0] ?? createdAt) } }
        set {
            photoIds = newValue.isEmpty ? nil : newValue.map(\.id)
            photoDates = newValue.isEmpty ? nil : Dictionary(newValue.map { ($0.id, $0.takenAt) }, uniquingKeysWith: { a, _ in a })
        }
    }
    var isDoneForSeason: Bool { seasonEndedAt != nil }

    // ── Harvest helpers ────────────────────────────────────────────────────────

    /// Every harvest, oldest first. Falls back to the legacy single-harvest
    /// fields for documents created before multi-harvest support.
    var allHarvests: [PlantHarvest] {
        if alwaysReady { return [] }
        if let harvests {
            return harvests.sorted { $0.expectedDate < $1.expectedDate }
        }
        return [PlantHarvest(id: "legacy-\(id)", expectedDate: expectedReadyDate,
                             amount: nil, isHarvested: isHarvested, harvestedAt: harvestedAt)]
    }

    /// True once every expected harvest has been collected. Always-ready
    /// plants, and ones without harvests, never complete.
    /// Ending the season counts as finished regardless of pending harvests.
    var isFullyHarvested: Bool {
        if isDoneForSeason { return true }
        return !allHarvests.isEmpty && pendingHarvests.isEmpty
    }

    /// When this plant finished: the season end if marked, else its last
    /// harvest. Auto-cleanup deletes 7 days after this.
    var finishedAt: Date? {
        seasonEndedAt ?? allHarvests.compactMap(\.harvestedAt).max()
    }

    /// Sort key for the garden list: always-ready plants first (they're
    /// pickable today), then by next pending harvest.
    var nextHarvestDate: Date {
        if isDoneForSeason { return .distantFuture }
        if alwaysReady { return .distantPast }
        return nextHarvest?.expectedDate ?? .distantFuture
    }

    /// Keeps the legacy single-harvest fields consistent with the harvests
    /// list so older builds and the store's sort stay correct. Call after
    /// any change to `harvests`.
    mutating func syncLegacyFields() {
        if let ended = seasonEndedAt {
            // Older builds read the legacy fields: present as harvested on
            // the season-end date, so they show it done and clean it up on
            // the same 7-day clock.
            isHarvested = true
            harvestedAt = ended
            return
        }
        if alwaysReady {
            // Older builds read the legacy fields: present as ready today,
            // never harvested.
            expectedReadyDate = Calendar.current.startOfDay(for: .now)
            isHarvested = false
            harvestedAt = nil
            return
        }
        let all = allHarvests
        if all.isEmpty {
            // Older builds always show a date: one far enough off that they
            // neither remind about it nor hint at it on the shopping list.
            expectedReadyDate = Calendar.current.date(byAdding: .year, value: 10, to: createdAt) ?? createdAt
            isHarvested = false
            harvestedAt = nil
            return
        }
        expectedReadyDate = nextHarvest?.expectedDate
            ?? all.last?.expectedDate ?? expectedReadyDate
        isHarvested = isFullyHarvested
        harvestedAt = all.compactMap(\.harvestedAt).max()
    }
}
