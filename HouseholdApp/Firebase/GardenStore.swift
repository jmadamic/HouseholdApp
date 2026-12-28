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

    /// Marks the plant's NEXT pending harvest as collected.
    func markNextHarvested(_ plant: GardenPlantDoc, householdId: String) {
        var updated = plant
        var all = plant.allHarvests
        guard let idx = all.firstIndex(where: { !$0.isHarvested }) else { return }
        all[idx].isHarvested = true
        all[idx].harvestedAt = Date()
        updated.harvests = all
        save(updated, householdId: householdId)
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

    /// First plant with a pending harvest ready (or within a week) whose
    /// name matches a shopping-item name — powers the "growing" hint.
    func readySoonPlant(matching itemName: String) -> GardenPlantDoc? {
        plants.first { $0.isReadySoon && $0.matches(itemName: itemName) }
    }

    /// Everything worth knowing about before a grocery run: plants ready
    /// now or coming up within `days`, soonest first. Always-ready plants
    /// (herbs) sort to the top. Powers the "What's ready soon" browser in
    /// the shopping form.
    func readySoon(withinDays days: Int = 14) -> [GardenPlantDoc] {
        plants
            .filter { plant in
                guard !plant.isFullyHarvested else { return false }
                if plant.alwaysReady { return true }
                guard let next = plant.nextHarvest else { return false }
                return next.daysUntilReady <= days
            }
            .sorted { $0.nextHarvestDate < $1.nextHarvestDate }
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
