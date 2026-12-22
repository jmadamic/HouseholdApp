// MealStore.swift
// Real-time Firestore store for /households/{id}/meals.
//
// Meals are sorted by day, then meal-type order (breakfast → dessert).
// Meals planned more than 1 week in the past are deleted once per session
// on the first snapshot. Write failures surface on `errorMessage`.

import Foundation
import FirebaseFirestore

@MainActor
final class MealStore: ObservableObject {
    /// Every meal, archived included — Settings counts and delete-all use this.
    @Published private(set) var meals: [MealDoc] = []
    @Published var errorMessage: String?

    /// What the Meals tab shows.
    var activeMeals:   [MealDoc] { meals.filter { !$0.archived } }
    var archivedMeals: [MealDoc] { meals.filter { $0.archived } }

    private var listener: ListenerRegistration?
    private var hasCleanedUp = false
    private var db: Firestore { Firestore.firestore() }

    func startListening(householdId: String) {
        listener?.remove()
        hasCleanedUp = false
        listener = db.collection("households").document(householdId)
            .collection("meals")
            .addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let error = error { self.errorMessage = error.localizedDescription; return }
                    self.meals = (snapshot?.documents ?? []).compactMap {
                        try? $0.data(as: MealDoc.self)
                    }.sorted {
                        if $0.day != $1.day { return $0.day < $1.day }
                        return $0.mealTypeEnum.sortOrder < $1.mealTypeEnum.sortOrder
                    }
                    NotificationManager.shared.update(meals: self.meals)
                    if !self.hasCleanedUp {
                        self.hasCleanedUp = true
                        self.cleanupOldMeals(householdId: householdId)
                    }
                }
            }
    }

    func stopListening() { listener?.remove(); listener = nil }

    func save(_ meal: MealDoc, householdId: String) {
        guard !householdId.isEmpty else { return }
        let ref = db.collection("households").document(householdId)
            .collection("meals").document(meal.id)
        do { try ref.setData(from: meal) }
        catch { errorMessage = "Couldn't save: \(error.localizedDescription)" }
    }

    /// Also deletes its photos, unless `keepPhotos` (an Undo is on offer;
    /// the caller deletes them when it expires).
    func delete(_ meal: MealDoc, householdId: String, keepPhotos: Bool = false) {
        db.collection("households").document(householdId)
            .collection("meals").document(meal.id).delete()
        if !keepPhotos { PhotoStore.delete(ids: meal.photoIds ?? [], householdId: householdId) }
    }

    /// A shopping item from a meal was checked off (or back on): mark that
    /// ingredient bought (or needed) on the meal, so it stops showing as
    /// "On list" and "1 needed". Only on that user action, never a snapshot.
    func syncIngredients(for item: ShoppingItemDoc, bought: Bool,
                         shopping: [ShoppingItemDoc], householdId: String) {
        for meal in Self.ingredientUpdates(meals: meals, shopping: shopping, item: item, bought: bought) {
            save(meal, householdId: householdId)
        }
    }

    /// The meals that change, already changed. The item's own meal, plus any
    /// upcoming meal that lists the same ingredient as on the list without a
    /// shopping item of its own (the spreadsheet import links them to one).
    nonisolated static func ingredientUpdates(meals: [MealDoc], shopping: [ShoppingItemDoc],
                                              item: ShoppingItemDoc, bought: Bool) -> [MealDoc] {
        guard let mealId = item.mealId else { return [] }
        let key = ingredientKey(item.name)
        let otherItems = shopping.filter { $0.id != item.id && !$0.isPurchased && ingredientKey($0.name) == key }
        return meals.compactMap { meal in
            let isOwn = meal.id == mealId
            guard isOwn || (!meal.isPast && !otherItems.contains { $0.mealId == meal.id }) else { return nil }
            var updated = meal
            var changed = false
            for i in updated.ingredients.indices
            where updated.ingredients[i].addedToList
                && ingredientKey(updated.ingredients[i].name) == key
                && updated.ingredients[i].have != bought {
                updated.ingredients[i].have = bought
                changed = true
            }
            return changed ? updated : nil
        }
    }

    nonisolated static func ingredientKey(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func setArchived(_ meal: MealDoc, _ archived: Bool, householdId: String) {
        var updated = meal
        updated.isArchived = archived ? true : nil
        save(updated, householdId: householdId)
    }

    // MARK: - Auto-cleanup

    /// Deletes meals whose planned day is more than 1 week in the past.
    /// Archived meals are kept indefinitely. Called once per session on the
    /// first Firestore snapshot, matching the chore/shopping cleanup behavior.
    private func cleanupOldMeals(householdId: String) {
        guard let cutoff = Calendar.current.date(byAdding: .day, value: -7, to: Date()) else { return }
        let stale = meals.filter { $0.day < cutoff && !$0.archived }
        for meal in stale {
            delete(meal, householdId: householdId)
        }
    }
}
