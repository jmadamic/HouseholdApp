// HousePlantDoc.swift
// Firestore-backed model for an indoor plant.
// Lives at /households/{id}/housePlants/{plantId}. Never cleaned up
// automatically. Its watering and other care is in PlantCareDoc.

import Foundation

/// One dated photo in a plant's timeline. The image itself is in PhotoStore.
struct PlantPhoto: Codable, Identifiable, Hashable {
    var id: String
    var takenAt: Date
}

enum PlantLight: String, CaseIterable, Identifiable {
    case low, medium, bright, direct

    var id: String { rawValue }
    var label: String {
        switch self {
        case .low:    return "Low light"
        case .medium: return "Medium light"
        case .bright: return "Bright, indirect"
        case .direct: return "Direct sun"
        }
    }
}

struct HousePlantDoc: Codable, Identifiable, Equatable {
    /// Photos kept per plant. A free-plan limit: every household shares 200
    /// (`PhotoStore.householdCap`) and the project 2,000. On a paid Firebase
    /// or Premium plan this can go up or away, together with those two caps;
    /// the rules allow 100 here so only this number has to change first.
    static let photoLimit = 12

    var id: String = UUID().uuidString
    var name: String
    var room: String? = nil
    var light: String? = nil        // PlantLight raw value
    var pot: String? = nil          // "6 inch terracotta"
    var notes: String? = nil
    var acquiredAt: Date? = nil
    var photos: [PlantPhoto]? = nil
    /// Remind once a month to add a photo.
    var photoReminder: Bool? = nil
    var createdAt: Date = Date()
    /// Expected harvests, for what's grown to eat. Unlike a garden plant, an
    /// indoor one never finishes: with none left it just has no harvest.
    var harvests: [PlantHarvest]? = nil
    /// Herbs and greens: pick any time, no dates.
    var isAlwaysReady: Bool? = nil

    var alwaysReady: Bool { isAlwaysReady == true }
    /// Soonest first.
    var allHarvests: [PlantHarvest] { alwaysReady ? [] : (harvests ?? []).sorted { $0.expectedDate < $1.expectedDate } }
    var pendingHarvests: [PlantHarvest] { allHarvests.filter { !$0.isHarvested } }
    var nextHarvest: PlantHarvest? { pendingHarvests.first }

    var lightEnum: PlantLight? { light.flatMap(PlantLight.init) }

    /// Oldest first.
    var timeline: [PlantPhoto] { (photos ?? []).sorted { $0.takenAt < $1.takenAt } }
    var latestPhoto: PlantPhoto? { timeline.last }

    /// A month after the last photo, or after the plant was added.
    var nextPhotoDue: Date? {
        guard photoReminder == true else { return nil }
        return Calendar.current.date(byAdding: .month, value: 1, to: latestPhoto?.takenAt ?? createdAt)
            .map { Calendar.current.startOfDay(for: $0) }
    }

    /// The photo to give up when the timeline is full: the oldest after the
    /// first, which stays as the "then" in then-and-now.
    var photoToReplace: PlantPhoto? {
        timeline.count >= Self.photoLimit ? timeline.dropFirst().first : nil
    }
}
