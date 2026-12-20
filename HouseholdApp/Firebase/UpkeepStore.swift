// UpkeepStore.swift
// Real-time Firestore store for /households/{id}/upkeepItems and
// /households/{id}/serviceRecords: the things we look after and what's been
// done to them. Neither is ever cleaned up automatically.
//
// Tasks live in ChoreStore. Anything that changes a car's readings also has
// to move its distance tasks, so those methods take the ChoreStore. They run
// only from a person's action, never from a snapshot (write-loop rule in
// CLAUDE.md), and skip tasks that wouldn't change.
// Write failures surface on `errorMessage`.

import Foundation
import FirebaseFirestore

@MainActor
final class UpkeepStore: ObservableObject {
    /// Everything, including archived ("no longer owned") items, by name.
    @Published private(set) var items: [UpkeepItemDoc] = []
    /// Newest first.
    @Published private(set) var records: [ServiceRecordDoc] = []
    @Published var errorMessage: String?

    private var listeners: [ListenerRegistration] = []
    private var db: Firestore { Firestore.firestore() }

    var activeItems:   [UpkeepItemDoc] { items.filter { !$0.isArchived } }
    var archivedItems: [UpkeepItemDoc] { items.filter(\.isArchived) }

    func item(_ id: String?) -> UpkeepItemDoc? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    func records(for itemId: String) -> [ServiceRecordDoc] { records.filter { $0.itemId == itemId } }

    func startListening(householdId: String) {
        stopListening()
        let household = db.collection("households").document(householdId)
        listeners.append(household.collection("upkeepItems").addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                if let error { self.errorMessage = error.localizedDescription; return }
                self.items = (snapshot?.documents ?? [])
                    .compactMap { try? $0.data(as: UpkeepItemDoc.self) }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
                NotificationManager.shared.update(upkeep: self.items)
            }
        })
        listeners.append(household.collection("serviceRecords").addSnapshotListener { [weak self] snapshot, error in
            Task { @MainActor in
                guard let self else { return }
                if let error { self.errorMessage = error.localizedDescription; return }
                self.records = (snapshot?.documents ?? [])
                    .compactMap { try? $0.data(as: ServiceRecordDoc.self) }
                    .sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }
            }
        })
    }

    func stopListening() { listeners.forEach { $0.remove() }; listeners = [] }

    // MARK: - Items

    func save(_ item: UpkeepItemDoc, householdId: String) {
        set(item, "upkeepItems", item.id, householdId)
    }

    /// Deletes the item with its whole history, photos and tasks. Confirm
    /// first. Shopping items stay; they just lose their badge.
    func delete(_ item: UpkeepItemDoc, chores: ChoreStore, householdId: String) {
        guard !householdId.isEmpty else { return }
        for record in records(for: item.id) { delete(record, householdId: householdId) }
        for chore in chores.chores where chore.upkeepItemId == item.id {
            chores.delete(chore, householdId: householdId)
        }
        ref("upkeepItems", item.id, householdId).delete()
        PhotoStore.delete(ids: item.photoIds ?? [], householdId: householdId)
    }

    /// Sold or thrown out: keeps the item and its history, removes its tasks.
    func archive(_ item: UpkeepItemDoc, chores: ChoreStore, householdId: String) {
        var updated = item
        updated.archivedAt = Date()
        save(updated, householdId: householdId)
        for chore in chores.chores where chore.upkeepItemId == item.id {
            chores.delete(chore, householdId: householdId)
        }
    }

    func unarchive(_ item: UpkeepItemDoc, householdId: String) {
        var updated = item
        updated.archivedAt = nil
        save(updated, householdId: householdId)
    }

    // MARK: - Odometer

    /// Saves the item with new readings and moves its distance tasks.
    func setReadings(_ readings: [OdometerReading], for item: UpkeepItemDoc,
                     chores: ChoreStore, householdId: String) {
        var updated = item
        updated.odometer = readings.isEmpty ? nil : readings
        save(updated, householdId: householdId)
        refreshDistanceTasks(of: updated, chores: chores, householdId: householdId)
    }

    /// Re-estimates when each distance task is due. `except` is a task being
    /// completed in the same step.
    func refreshDistanceTasks(of item: UpkeepItemDoc, except: String? = nil,
                              chores: ChoreStore, householdId: String) {
        for chore in chores.chores where chore.upkeepItemId == item.id && chore.id != except
            && chore.dueDistance != nil && !chore.isCompleted {
            let next = UpkeepSchedule.withDistanceDate(chore, readings: item.readings, unit: item.unit)
            if next.distanceDueDate != chore.distanceDueDate { chores.save(next, householdId: householdId) }
        }
    }

    // MARK: - History

    /// Saves a record and, when it finishes a task, sets that task's next
    /// due. A reading on the record counts as an odometer reading too.
    func log(_ record: ServiceRecordDoc, replacing old: ServiceRecordDoc?, completing chore: ChoreDoc?,
             byMemberIndex member: Int, chores: ChoreStore, householdId: String) {
        guard !householdId.isEmpty else { return }
        set(record, "serviceRecords", record.id, householdId)

        guard var item = item(record.itemId) else { return }
        var readings = item.readings
        if let old, let was = old.odometer {   // corrected: drop the reading it gave before
            readings.removeAll { $0.value == was && Calendar.current.isDate($0.date, inSameDayAs: old.date) }
        }
        if let value = record.odometer {
            readings = UpkeepSchedule.adding(OdometerReading(date: record.date, value: value), to: readings)
        }
        if readings != item.readings {
            item.odometer = readings.isEmpty ? nil : readings
            save(item, householdId: householdId)
            refreshDistanceTasks(of: item, except: chore?.id, chores: chores, householdId: householdId)
        }
        if let chore {
            let next = UpkeepSchedule.advanced(chore, doneOn: record.date, odometer: record.odometer,
                                               readings: readings, unit: item.unit)
            chores.finishUpkeep(chore, next: next, byMemberIndex: member, householdId: householdId)
        } else if let old, let value = record.odometer, value != old.odometer,
                  // The odometer was filled in or corrected later: the task
                  // counts its distance from there, if this is its latest.
                  let task = chores.chores.first(where: { $0.id == record.choreId }), !task.isCompleted,
                  let every = task.everyDistance,
                  !records.contains(where: { $0.choreId == task.id && $0.id != record.id && $0.date > record.date }) {
            var next = task
            next.dueDistance = value + every
            chores.save(UpkeepSchedule.withDistanceDate(next, readings: readings, unit: item.unit), householdId: householdId)
        }
    }

    func restore(_ record: ServiceRecordDoc, householdId: String) {
        set(record, "serviceRecords", record.id, householdId)
    }

    /// Also deletes its photos, unless `keepPhotos` (an Undo is on offer).
    func delete(_ record: ServiceRecordDoc, householdId: String, keepPhotos: Bool = false) {
        guard !householdId.isEmpty else { return }
        ref("serviceRecords", record.id, householdId).delete()
        if !keepPhotos { PhotoStore.delete(ids: record.photoIds ?? [], householdId: householdId) }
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
