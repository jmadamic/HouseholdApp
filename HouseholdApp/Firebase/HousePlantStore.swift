// HousePlantStore.swift
// Real-time Firestore store for /households/{id}/housePlants (indoor plants)
// and /households/{id}/plantCare (care jobs for indoor and garden plants).
// Neither is cleaned up automatically. All writes come from a person's
// action, never from a snapshot. Write failures surface on `errorMessage`.

import Foundation
import FirebaseFirestore

@MainActor
final class HousePlantStore: ObservableObject {
    /// By name.
    @Published private(set) var plants: [HousePlantDoc] = []
    /// Soonest due first.
    @Published private(set) var care: [PlantCareDoc] = []
    @Published var errorMessage: String?

    private var listeners: [ListenerRegistration] = []
    private var db: Firestore { Firestore.firestore() }

    func plant(_ id: String?) -> HousePlantDoc? {
        guard let id else { return nil }
        return plants.first { $0.id == id }
    }

    func care(for plantId: String) -> [PlantCareDoc] { care.filter { $0.plantId == plantId } }

    /// Rooms in use, for suggestions.
    var rooms: [String] { Array(Set(plants.compactMap(\.room))).sorted() }

    func startListening(householdId: String) {
        stopListening()
        let household = db.collection("households").document(householdId)
        listeners.append(household.collection("housePlants").addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                if let error { self.errorMessage = error.localizedDescription; return }
                self.plants = (snapshot?.documents ?? [])
                    .compactMap { try? $0.data(as: HousePlantDoc.self) }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                NotificationManager.shared.update(housePlants: self.plants)
            }
        })
        listeners.append(household.collection("plantCare").addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                if let error { self.errorMessage = error.localizedDescription; return }
                self.care = (snapshot?.documents ?? [])
                    .compactMap { try? $0.data(as: PlantCareDoc.self) }
                    .sorted { ($0.nextDue, $0.createdAt) < ($1.nextDue, $1.createdAt) }
                NotificationManager.shared.update(plantCare: self.care)
            }
        })
    }

    func stopListening() { listeners.forEach { $0.remove() }; listeners = [] }

    // MARK: - Plants

    func save(_ plant: HousePlantDoc, householdId: String) {
        set(plant, "housePlants", plant.id, householdId)
    }

    /// Only the photo list, so an edit made on another phone meanwhile stays.
    func setPhotos(_ photos: [PlantPhoto], plantId: String, householdId: String) {
        guard !householdId.isEmpty else { return }
        do {
            let encoded = try photos.map { try Firestore.Encoder().encode($0) }
            ref("housePlants", plantId, householdId).updateData(["photos": encoded])
        } catch { errorMessage = "Couldn't save: \(error.localizedDescription)" }
    }

    /// Only the harvest list, for the same reason.
    func setHarvests(_ harvests: [PlantHarvest], plantId: String, householdId: String) {
        guard !householdId.isEmpty else { return }
        do {
            let encoded = try harvests.map { try Firestore.Encoder().encode($0) }
            ref("housePlants", plantId, householdId).updateData(["harvests": encoded])
        } catch { errorMessage = "Couldn't save: \(error.localizedDescription)" }
    }

    /// Deletes the plant and its care. Its photos go too, unless `keepPhotos`
    /// (an Undo is on offer; the caller deletes them when it expires).
    func delete(_ plant: HousePlantDoc, householdId: String, keepPhotos: Bool = false) {
        guard !householdId.isEmpty else { return }
        deleteCare(for: plant.id, householdId: householdId)
        ref("housePlants", plant.id, householdId).delete()
        if !keepPhotos { PhotoStore.delete(ids: (plant.photos ?? []).map(\.id), householdId: householdId) }
    }

    // MARK: - Care

    func save(_ care: PlantCareDoc, householdId: String) {
        set(care, "plantCare", care.id, householdId)
    }

    /// Writes only what a form changed.
    func saveCare(_ edited: [PlantCareDoc], replacing original: [PlantCareDoc], householdId: String) {
        for care in edited where !original.contains(care) { save(care, householdId: householdId) }
        for care in original where !edited.contains(where: { $0.id == care.id }) {
            ref("plantCare", care.id, householdId).delete()
        }
    }

    func markDone(_ care: PlantCareDoc, on date: Date = .now, householdId: String) {
        updateDates(PlantCareSchedule.done(care, on: date), householdId: householdId)
    }

    func snooze(_ care: PlantCareDoc, days: Int, householdId: String) {
        updateDates(PlantCareSchedule.snoozed(care, days: days), householdId: householdId)
    }

    /// Puts back the dates a job had before it was checked off or snoozed.
    func restoreDates(_ care: PlantCareDoc, householdId: String) {
        updateDates(care, householdId: householdId)
    }

    func deleteCare(for plantId: String, householdId: String) {
        for job in care(for: plantId) { ref("plantCare", job.id, householdId).delete() }
    }

    /// Only the dates, so a schedule edit made on another phone stays.
    private func updateDates(_ care: PlantCareDoc, householdId: String) {
        guard !householdId.isEmpty else { return }
        ref("plantCare", care.id, householdId).updateData([
            "nextDue": Timestamp(date: care.nextDue),
            "lastDoneAt": care.lastDoneAt.map { Timestamp(date: $0) as Any } ?? FieldValue.delete(),
            "doneDates": (care.doneDates ?? []).map { Timestamp(date: $0) },
        ])
    }

    // MARK: - Firestore

    private func ref(_ collection: String, _ id: String, _ householdId: String) -> DocumentReference {
        db.collection("households").document(householdId).collection(collection).document(id)
    }

    private func set<T: Encodable>(_ value: T, _ collection: String, _ id: String, _ householdId: String) {
        guard !householdId.isEmpty else { return }
        do { try ref(collection, id, householdId).setData(from: value) }
        catch { errorMessage = "Couldn't save: \(error.localizedDescription)" }
    }
}
