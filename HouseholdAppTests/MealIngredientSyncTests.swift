// MealIngredientSyncTests.swift
// Checking off a shopping item from a meal marks the ingredient bought.

import XCTest
@testable import HouseholdApp

final class MealIngredientSyncTests: XCTestCase {

    private let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now)!
    private let lastWeek = Calendar.current.date(byAdding: .day, value: -7, to: .now)!

    private func meal(_ id: String, day: Date? = nil, _ ingredients: [MealIngredient]) -> MealDoc {
        MealDoc(id: id, name: id, day: day ?? tomorrow, mealType: "dinner", assignedToMembers: [],
                ingredients: ingredients, notes: nil, isCompleted: false, completedAt: nil, createdAt: .now)
    }

    private func item(_ id: String, _ name: String, meal: String?, purchased: Bool = false) -> ShoppingItemDoc {
        ShoppingItemDoc(id: id, name: name, quantity: nil, store: nil, itemType: "Food", assignedToMembers: [],
                        isPurchased: purchased, purchasedAt: nil, notes: nil, sortOrder: 0, createdAt: .now,
                        mealId: meal, mealName: meal)
    }

    private func onList(_ name: String) -> MealIngredient { MealIngredient(name: name, have: false, addedToList: true) }

    func testBuyingMarksTheMealsIngredient() throws {
        let tacos = meal("tacos", [onList("Tortillas"), onList("Salsa"), MealIngredient(name: "Cheese")])
        let tortillas = item("i1", "tortillas ", meal: "tacos")
        let changed = MealStore.ingredientUpdates(meals: [tacos], shopping: [tortillas], item: tortillas, bought: true)
        let updated = try XCTUnwrap(changed.first)
        XCTAssertEqual(changed.count, 1)
        XCTAssertEqual(updated.ingredients.map(\.have), [true, false, true])
        XCTAssertEqual(updated.missingIngredients.map(\.name), ["Salsa"])
    }

    func testUncheckingPutsItBack() throws {
        var bought = onList("Tortillas"); bought.have = true
        let tacos = meal("tacos", [bought])
        let tortillas = item("i1", "Tortillas", meal: "tacos")
        let updated = try XCTUnwrap(MealStore.ingredientUpdates(meals: [tacos], shopping: [], item: tortillas, bought: false).first)
        XCTAssertFalse(updated.ingredients[0].have)
    }

    func testNothingChangesWhenAlreadyRight() {
        var bought = onList("Tortillas"); bought.have = true
        let tortillas = item("i1", "Tortillas", meal: "tacos")
        XCTAssertTrue(MealStore.ingredientUpdates(meals: [meal("tacos", [bought])], shopping: [], item: tortillas, bought: true).isEmpty)
        XCTAssertTrue(MealStore.ingredientUpdates(meals: [meal("tacos", [onList("Tortillas")])], shopping: [],
                                                  item: item("x", "Tortillas", meal: nil), bought: true).isEmpty)
    }

    func testIngredientsNotOnTheListAreLeftAlone() {
        // "Buy" was tapped but the meal wasn't saved: not on the list yet.
        let tacos = meal("tacos", [MealIngredient(name: "Tortillas", have: false)])
        XCTAssertTrue(MealStore.ingredientUpdates(meals: [tacos], shopping: [],
                                                  item: item("i1", "Tortillas", meal: "tacos"), bought: true).isEmpty)
    }

    func testSharedImportItemCoversOtherUpcomingMeals() {
        // The import makes one "Eggs" item for two meals; the second only links.
        let a = meal("a", [onList("Eggs")])
        let b = meal("b", [onList("Eggs")])
        let past = meal("past", day: lastWeek, [onList("Eggs")])
        let eggs = item("i1", "Eggs", meal: "a")
        let ids = MealStore.ingredientUpdates(meals: [a, b, past], shopping: [eggs], item: eggs, bought: true).map(\.id)
        XCTAssertEqual(ids, ["a", "b"])
    }

    func testMealWithItsOwnItemWaitsForThatOne() {
        let a = meal("a", [onList("Milk")])
        let b = meal("b", [onList("Milk")])
        let milkA = item("i1", "Milk", meal: "a")
        let milkB = item("i2", "Milk", meal: "b")
        let ids = MealStore.ingredientUpdates(meals: [a, b], shopping: [milkA, milkB], item: milkA, bought: true).map(\.id)
        XCTAssertEqual(ids, ["a"])
    }
}
