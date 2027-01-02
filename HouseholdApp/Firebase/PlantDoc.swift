// PlantDoc.swift
// What indoor (HousePlantDoc) and outdoor (GardenPlantDoc) plants share: the
// same fields, harvests and photo timeline, so one form, one screen and one
// list serve both. They stay two collections because documents already live
// there and older builds read them. What differs is only outdoors: a plant
// whose harvests are all picked, or that's done for the season, is finished.

import Foundation

/// The two sides of the Plants tab. Raw values are stored on each phone.
enum PlantSide: String, CaseIterable {
    case indoor = "Indoor", outdoor = "Garden"

    static let storageKey = "gardenSide"
    var label: String { self == .indoor ? "Indoor" : "Outdoor" }
}

protocol PlantDoc {
    var side: PlantSide { get }
    var id: String { get }
    var name: String { get set }
    var quantity: String? { get set }       // "3 plants"
    /// A room indoors; a spot such as "Raised bed" outdoors.
    var room: String? { get set }
    var light: String? { get set }          // PlantLight raw value
    var pot: String? { get set }            // "6 inch terracotta"
    var notes: String? { get set }
    /// Planted, or got it.
    var startedAt: Date? { get set }
    var createdAt: Date { get }
    /// Remind once a month to add a photo.
    var photoReminder: Bool? { get set }
    /// The dated photos. Order isn't guaranteed; use `timeline`.
    var plantPhotos: [PlantPhoto] { get set }
    var harvests: [PlantHarvest]? { get set }
    /// Herbs and greens: pick any time, no dates.
    var isAlwaysReady: Bool? { get set }
    /// Soonest first. Empty for a plant without harvests.
    var allHarvests: [PlantHarvest] { get }
    /// Outdoor only: all picked, or done for the season.
    var isFinished: Bool { get }
}

extension PlantDoc {
    var alwaysReady: Bool { isAlwaysReady == true }
    var pendingHarvests: [PlantHarvest] { allHarvests.filter { !$0.isHarvested } }
    var nextHarvest: PlantHarvest? { pendingHarvests.first }

    var lightEnum: PlantLight? { light.flatMap(PlantLight.init) }

    /// Oldest first.
    var timeline: [PlantPhoto] { plantPhotos.sorted { $0.takenAt < $1.takenAt } }
    var latestPhoto: PlantPhoto? { timeline.last }

    /// A month after the last photo, or after the plant was added.
    var nextPhotoDue: Date? {
        guard photoReminder == true, !isFinished else { return nil }
        return Calendar.current.date(byAdding: .month, value: 1, to: latestPhoto?.takenAt ?? createdAt)
            .map { Calendar.current.startOfDay(for: $0) }
    }

    /// The photo to give up when the timeline is full: the oldest after the
    /// first, which stays as the "then" in then-and-now.
    var photoToReplace: PlantPhoto? {
        timeline.count >= PlantPhoto.limit ? timeline.dropFirst().first : nil
    }
}

/// One dated photo in a plant's timeline. The image itself is in PhotoStore.
struct PlantPhoto: Codable, Identifiable, Hashable {
    /// Photos kept per plant. A free-plan limit: every household shares 200
    /// (`PhotoStore.householdCap`) and the project 2,000. On a paid Firebase
    /// or Premium plan this can go up or away, together with those two caps;
    /// the rules allow 100 here so only this number has to change first.
    static let limit = 12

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
