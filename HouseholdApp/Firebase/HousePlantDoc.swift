// HousePlantDoc.swift
// Firestore-backed model for an indoor plant. See PlantDoc for what it shares
// with outdoor ones.
// Lives at /households/{id}/housePlants/{plantId}. Never cleaned up
// automatically. Its watering and other care is in PlantCareDoc.

import Foundation

struct HousePlantDoc: Codable, Identifiable, Equatable, PlantDoc {
    var id: String = UUID().uuidString
    var name: String
    var room: String? = nil
    var light: String? = nil
    var pot: String? = nil
    var notes: String? = nil
    var acquiredAt: Date? = nil
    var photos: [PlantPhoto]? = nil
    var photoReminder: Bool? = nil
    var createdAt: Date = Date()
    var harvests: [PlantHarvest]? = nil
    var isAlwaysReady: Bool? = nil
    var quantity: String? = nil

    var side: PlantSide { .indoor }
    /// An indoor plant never finishes: with everything picked it just has no
    /// harvest coming.
    var isFinished: Bool { false }
    var startedAt: Date? {
        get { acquiredAt }
        set { acquiredAt = newValue }
    }
    var plantPhotos: [PlantPhoto] {
        get { photos ?? [] }
        set { photos = newValue }
    }
    var allHarvests: [PlantHarvest] {
        alwaysReady ? [] : (harvests ?? []).sorted { $0.expectedDate < $1.expectedDate }
    }
}
