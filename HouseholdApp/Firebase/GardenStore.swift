// GardenStore.swift
// Real-time Firestore store for /households/{id}/gardenPlants.
//
// Plants sort by their NEXT pending harvest (soonest first). Finished
// plants (fully harvested, or marked done for the season) are deleted
// once per session on the first snapshot, 1 week after they finished. Write failures surface on
// `errorMessage`.

import Foundation
import FirebaseFirestore

@MainActor
final class GardenStore: ObservableObject {
    @Published private(set) var plants: [GardenPlantDoc] = []
    @Published var errorMessage: String?

    private var listener: ListenerRegistration?
    private var hasCleanedUp = false
    private var db: Firestore { Firestore.firestore() }

    func startListening(householdId: String) {
        listener?.remove()
        hasCleanedUp = false
        listener = db.collection("households").document(householdId)
            .collection("gardenPlants")
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let error = error { self.errorMessage = error.localizedDescription; return }
                    self.plants = (snapshot?.documents ?? []).compactMap {
                        try? $0.data(as: GardenPlantDoc.self)
                    }.sorted { $0.nextHarvestDate < $1.nextHarvestDate }
                    NotificationManager.shared.update(plants: self.plants)
                    if !self.hasCleanedUp {
                        self.hasCleanedUp = true
                        self.cleanupOldHarvested(householdId: householdId)
                    }
                }
            }
    }

    func stopListening() { listener?.remove(); listener = nil }

    func save(_ plant: GardenPlantDoc, householdId: String) {
        guard !householdId.isEmpty else { return }
        var synced = plant
        synced.syncLegacyFields()
        let ref = db.collection("households").document(householdId)
            .collection("gardenPlants").document(plant.id)
        do { try ref.setData(from: synced) }
        catch { errorMessage = "Couldn't save: \(error.localizedDescription)" }
    }

    /// Also deletes its photos, unless `keepPhotos` (an Undo is on offer;
    /// the caller deletes them when it expires).
    func delete(_ plant: GardenPlantDoc, householdId: String, keepPhotos: Bool = false) {
        db.collection("households").document(householdId)
            .collection("gardenPlants").document(plant.id).delete()
        if !keepPhotos { PhotoStore.delete(ids: plant.photoIds ?? [], householdId: householdId) }
    }

    /// Only the photos, so an edit made on another phone meanwhile stays.
    func setPhotos(_ photos: [PlantPhoto], plantId: String, householdId: String) {
        guard !householdId.isEmpty else { return }
        db.collection("households").document(householdId)
            .collection("gardenPlants").document(plantId).updateData([
                "photoIds": photos.map(\.id),
                "photoDates": Dictionary(photos.map { ($0.id, Timestamp(date: $0.takenAt)) }, uniquingKeysWith: { a, _ in a }),
            ])
    }

    /// Undoes the most recently collected harvest.
    func unmarkLastHarvested(_ plant: GardenPlantDoc, householdId: String) {
        var updated = plant
        var all = plant.allHarvests
        guard let idx = all.enumerated()
            .filter({ $0.element.isHarvested })
            .max(by: { ($0.element.harvestedAt ?? .distantPast) < ($1.element.harvestedAt ?? .distantPast) })?
            .offset else { return }
        all[idx].isHarvested = false
        all[idx].harvestedAt = nil
        updated.harvests = all
        save(updated, householdId: householdId)
    }

    /// Marks a plant done for the season (or, with `false`, puts it back
    /// to growing). Works for any plant, including always-ready ones.
    func setDoneForSeason(_ plant: GardenPlantDoc, _ done: Bool, householdId: String) {
        var updated = plant
        updated.seasonEndedAt = done ? Date() : nil
        save(updated, householdId: householdId)
    }

    // MARK: - Auto-cleanup

    /// Deletes plants that finished (every harvest collected, or marked
    /// done for the season) more than 1 week ago, matching the app's other
    /// cleanup behavior.
    private func cleanupOldHarvested(householdId: String) {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) else { return }
        let stale = plants.filter { plant in
            plant.isFullyHarvested && (plant.finishedAt ?? .distantFuture) < cutoff
        }
        for plant in stale {
            delete(plant, householdId: householdId)
            // Its care jobs live in their own collection (PlantCareDoc).
            db.collection("households").document(householdId).collection("plantCare")
                .whereField("plantId", isEqualTo: plant.id)
                .getDocuments { snapshot, _ in snapshot?.documents.forEach { $0.reference.delete() } }
        }
    }
}
