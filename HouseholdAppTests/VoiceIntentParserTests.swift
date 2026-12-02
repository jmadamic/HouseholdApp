// VoiceIntentParserTests.swift
// Pins how the rules parser reads everyday phrases. "Now" is Monday
// 30 November 2026, 10:00. Members: Sam, Alex. Stores: Grocery Store,
// Costco, Walmart. One trip: "Cottage weekend", 18–20 December.

import XCTest
@testable import HouseholdApp

final class VoiceIntentParserTests: XCTestCase {
    private let parser = RuleBasedVoiceIntentParser()
    private let cal = Calendar.current

    private var now: Date { date(2026, 11, 30, 10) }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func parse(_ text: String, from tab: VoiceIntentKind = .chore) -> VoiceIntent {
        let context = VoiceContext(
            members: ["Sam", "Alex"],
            stores: ["Grocery Store", "Costco", "Walmart"],
            trips: [VoiceTrip(id: "trip-1", name: "Cottage weekend", startDate: date(2026, 12, 18))],
            defaultKind: tab,
            now: now)
        return parser.parseNow(text, context: context)
    }

    private func names(_ i: VoiceIntent) -> [String] { i.items.map(\.name) }

    // MARK: Shopping

    func testShoppingListPhrase() {
        let i = parse("add milk to the shopping list")
        XCTAssertEqual(i.kind, .shopping)
        XCTAssertEqual(names(i), ["Milk"])
    }

    func testBareListIsShoppingEvenFromChores() {
        let i = parse("milk eggs and bread")
        XCTAssertEqual(i.kind, .shopping)
        XCTAssertEqual(names(i), ["Milk", "Eggs", "Bread"])
    }

    func testSeveralItems() {
        let i = parse("buy milk, eggs and bread")
        XCTAssertEqual(names(i), ["Milk", "Eggs", "Bread"])
    }

    func testWeNeedAndOutOf() {
        XCTAssertEqual(parse("we need paper towels").kind, .shopping)
        XCTAssertEqual(names(parse("we need paper towels")), ["Paper towels"])
        let soap = parse("I\u{2019}m out of dish soap")
        XCTAssertEqual(soap.kind, .shopping)
        XCTAssertEqual(names(soap), ["Dish soap"])
        XCTAssertEqual(names(parse("we're running low on coffee")), ["Coffee"])
    }

    func testNeedToIsAChore() {
        let i = parse("we need to clean the fridge")
        XCTAssertEqual(i.kind, .chore)
        XCTAssertEqual(i.title, "Clean the fridge")
    }

    func testQuantities() {
        let eggs = parse("get 2 dozen eggs")
        XCTAssertEqual(eggs.kind, .shopping)
        XCTAssertEqual(eggs.items, [VoiceItem(name: "Eggs", quantity: "2 dozen")])
        let milk = parse("two litres of milk")
        XCTAssertEqual(milk.items, [VoiceItem(name: "Milk", quantity: "2 litres")])
        let mixed = parse("buy 3 cans of tuna, a bag of chips and some apples")
        XCTAssertEqual(mixed.items, [VoiceItem(name: "Tuna", quantity: "3 cans"),
                                     VoiceItem(name: "Chips", quantity: "1 bag"),
                                     VoiceItem(name: "Apples")])
    }

    func testStore() {
        let i = parse("add paper towels from Costco")
        XCTAssertEqual(i.kind, .shopping)
        XCTAssertEqual(i.store, "Costco")
        XCTAssertEqual(names(i), ["Paper towels"])
        XCTAssertEqual(parse("buy dog food at walmart").store, "Walmart")
    }

    func testNewStoreAtTheEnd() {
        let i = parse("buy batteries from Canadian Tire")
        XCTAssertEqual(i.store, "Canadian Tire")
        XCTAssertEqual(names(i), ["Batteries"])
        XCTAssertNil(parse("buy milk on the way home from work").store)
    }

    func testCompoundItemsStayTogether() {
        XCTAssertEqual(names(parse("buy mac and cheese and apples")), ["Mac and cheese", "Apples"])
    }

    func testPickUpDependsOnTab() {
        XCTAssertEqual(parse("pick up the dry cleaning Friday").kind, .chore)
        XCTAssertEqual(parse("pick up the dry cleaning Friday").title, "Pick up the dry cleaning")
        XCTAssertEqual(parse("pick up bananas", from: .shopping).kind, .shopping)
    }

    func testShoppingTabDefault() {
        let i = parse("paper towels", from: .shopping)
        XCTAssertEqual(i.kind, .shopping)
        XCTAssertEqual(names(i), ["Paper towels"])
    }

    func testShoppingForMember() {
        let i = parse("add milk to the shopping list for Alex")
        XCTAssertEqual(names(i), ["Milk"])
        XCTAssertEqual(i.assignedMembers, [1])
    }

    // MARK: Repeats

    func testEveryWeekday() {
        let i = parse("take out the garbage every Tuesday")
        XCTAssertEqual(i.title, "Take out the garbage")
        XCTAssertEqual(i.repeatInterval, .weekly)
        XCTAssertEqual(i.date, date(2026, 12, 1))
    }

    func testEveryWeek() {
        let i = parse("clean the bathroom every week")
        XCTAssertEqual(i.title, "Clean the bathroom")
        XCTAssertEqual(i.repeatInterval, .weekly)
        XCTAssertEqual(i.date, date(2026, 11, 30))
    }

    func testEveryOtherThursday() {
        let i = parse("Remind me to take out the recycling every other Thursday")
        XCTAssertEqual(i.title, "Take out the recycling")
        XCTAssertEqual(i.repeatInterval, .biweekly)
        XCTAssertEqual(i.date, date(2026, 12, 3))
    }

    func testCustomInterval() {
        let i = parse("change the furnace filter every 3 months")
        XCTAssertEqual(i.title, "Change the furnace filter")
        XCTAssertEqual(i.repeatInterval, .customEvery)
        XCTAssertEqual(i.customRepeat?.interval, 3)
        XCTAssertEqual(i.customRepeat?.unit, .months)
    }

    func testDailyAndMonthlyWords() {
        XCTAssertEqual(parse("feed the cat every day").repeatInterval, .daily)
        XCTAssertEqual(parse("pay rent monthly").repeatInterval, .monthly)
        XCTAssertEqual(parse("water the plants every two weeks").repeatInterval, .biweekly)
        let i = parse("walk the dog every morning")
        XCTAssertEqual(i.repeatInterval, .daily)
        XCTAssertEqual(i.title, "Walk the dog")
        XCTAssertTrue(i.hasTime)
    }

    // MARK: People

    func testAssigneeForName() {
        let i = parse("vacuum the living room on Saturday for Alex")
        XCTAssertEqual(i.title, "Vacuum the living room")
        XCTAssertEqual(i.date, date(2026, 12, 5))
        XCTAssertEqual(i.assignedMembers, [1])
    }

    func testLeadingNameNeedsTo() {
        let i = parse("Alex needs to mow the lawn tomorrow")
        XCTAssertEqual(i.title, "Mow the lawn")
        XCTAssertEqual(i.assignedMembers, [1])
        XCTAssertEqual(i.date, date(2026, 12, 1))
    }

    func testTwoLeadingNames() {
        let i = parse("Sam and Alex clean the garage Sunday")
        XCTAssertEqual(i.title, "Clean the garage")
        XCTAssertEqual(i.assignedMembers, [0, 1])
        XCTAssertEqual(i.date, date(2026, 12, 6))
    }

    func testNameMidSentenceIsNotAnAssignee() {
        let context = VoiceContext(members: ["Mom", "Dad"], now: now)
        let i = parser.parseNow("call mom tomorrow", context: context)
        XCTAssertEqual(i.title, "Call mom")
        XCTAssertEqual(i.assignedMembers, [])
    }

    // MARK: Dates and times

    func testTimeToday() {
        let i = parse("remind me to call the plumber at 3")
        XCTAssertEqual(i.title, "Call the plumber")
        XCTAssertEqual(i.date, date(2026, 11, 30, 15))
        XCTAssertTrue(i.hasTime)
    }

    func testThisWeekend() {
        let i = parse("get the car washed this weekend")
        XCTAssertEqual(i.title, "Get the car washed")
        XCTAssertEqual(i.date, date(2026, 12, 5))
    }

    func testNextMonthAndNextWeek() {
        let i = parse("change the furnace filter next month")
        XCTAssertEqual(i.title, "Change the furnace filter")
        XCTAssertEqual(i.date, date(2026, 12, 1))
        XCTAssertEqual(parse("book the dentist next week").date, date(2026, 12, 7))
    }

    func testTonightAndEvening() {
        let water = parse("water the plants tonight")
        XCTAssertEqual(water.title, "Water the plants")
        XCTAssertEqual(water.date, date(2026, 11, 30, 19))
        let fold = parse("fold laundry this evening")
        XCTAssertEqual(fold.date, date(2026, 11, 30, 18))
    }

    func testTomorrowMorning() {
        let i = parse("tomorrow morning call mom")
        XCTAssertEqual(i.title, "Call mom")
        XCTAssertEqual(i.date, date(2026, 12, 1, 9))
        XCTAssertTrue(i.hasTime)
    }

    func testDayOfMonth() {
        let i = parse("pay the hydro bill by the 15th")
        XCTAssertEqual(i.title, "Pay the hydro bill")
        XCTAssertEqual(i.date, date(2026, 12, 15))
        XCTAssertFalse(i.hasTime)
    }

    func testExplicitDateHasNoMadeUpTime() {
        let i = parse("schedule oil change on December 12th")
        XCTAssertEqual(i.title, "Schedule oil change")
        XCTAssertEqual(i.date, date(2026, 12, 12))
        XCTAssertFalse(i.hasTime)
    }

    func testInTwoWeeks() {
        let i = parse("clean the gutters in two weeks")
        XCTAssertEqual(i.title, "Clean the gutters")
        XCTAssertEqual(i.date, date(2026, 12, 14))
        XCTAssertFalse(i.hasTime)
    }

    func testOldExamplesStillWork() {
        let i = parse("Add task due tomorrow to clean the bathroom")
        XCTAssertEqual(i.title, "Clean the bathroom")
        XCTAssertEqual(i.date, date(2026, 12, 1))
        let mow = parse("Remind me to mow the lawn Friday at 9am")
        XCTAssertEqual(mow.title, "Mow the lawn")
        XCTAssertEqual(mow.date, date(2026, 12, 4, 9))
    }

    func testDateNightStaysInTitle() {
        XCTAssertEqual(parse("plan date night").title, "Plan date night")
    }

    // MARK: Meals

    func testMealForDinner() {
        let i = parse("plan tacos for dinner Friday")
        XCTAssertEqual(i.kind, .meal)
        XCTAssertEqual(i.title, "Tacos")
        XCTAssertEqual(i.mealType, .dinner)
        XCTAssertEqual(i.date, date(2026, 12, 4))
    }

    func testMealFromMealsTab() {
        let i = parse("spaghetti on Wednesday", from: .meal)
        XCTAssertEqual(i.kind, .meal)
        XCTAssertEqual(i.title, "Spaghetti")
        XCTAssertEqual(i.mealType, .dinner)
        XCTAssertEqual(i.date, date(2026, 12, 2))
    }

    func testBreakfastTomorrow() {
        let i = parse("pancakes for breakfast tomorrow")
        XCTAssertEqual(i.title, "Pancakes")
        XCTAssertEqual(i.mealType, .breakfast)
        XCTAssertEqual(i.date, date(2026, 12, 1))
    }

    // MARK: Packing

    func testPackingList() {
        let i = parse("add sunscreen to the packing list")
        XCTAssertEqual(i.kind, .packing)
        XCTAssertEqual(names(i), ["Sunscreen"])
        XCTAssertEqual(i.tripId, "trip-1", "the only upcoming trip")
    }

    func testPackForNamedTrip() {
        let i = parse("pack sunscreen and towels for the cottage trip")
        XCTAssertEqual(i.kind, .packing)
        XCTAssertEqual(names(i), ["Sunscreen", "Towels"])
        XCTAssertEqual(i.tripId, "trip-1")
    }

    func testTripsTabDefault() {
        let i = parse("bug spray and flashlight", from: .packing)
        XCTAssertEqual(i.kind, .packing)
        XCTAssertEqual(names(i), ["Bug spray", "Flashlight"])
    }

    // MARK: Looser phrasing (found testing against Apple Intelligence)

    func testLooserPhrasing() {
        let soap = parse("we're totally out of dish soap")
        XCTAssertEqual(soap.kind, .shopping)
        XCTAssertEqual(names(soap), ["Dish soap"])

        let garbage = parse("Alex has to take the garbage out every Tuesday night")
        XCTAssertEqual(garbage.title, "Take the garbage out")
        XCTAssertEqual(garbage.repeatInterval, .weekly)
        XCTAssertEqual(garbage.assignedMembers, [1])
        XCTAssertEqual(garbage.date, date(2026, 12, 1, 19))

        let furnace = parse("ugh we should probably get the furnace looked at sometime next month")
        XCTAssertEqual(furnace.title, "Get the furnace looked at")
        XCTAssertEqual(furnace.date, date(2026, 12, 1))

        let errand = parse("Sam can you pick up some bananas and oat milk on the way home", from: .shopping)
        XCTAssertEqual(names(errand), ["Bananas", "Oat milk"])
        XCTAssertEqual(errand.assignedMembers, [0])

        let tomatoes = parse("remind Alex to water the tomatoes every other day")
        XCTAssertEqual(tomatoes.title, "Water the tomatoes")
        XCTAssertEqual(tomatoes.assignedMembers, [1])
        XCTAssertEqual(tomatoes.repeatInterval, .customEvery)
        XCTAssertEqual(tomatoes.customRepeat?.interval, 2)

        let tacos = parse("let's do tacos for dinner on Friday")
        XCTAssertEqual(tacos.kind, .meal)
        XCTAssertEqual(tacos.title, "Tacos")

        let cottage = parse("don't forget sunscreen and the bug spray for the cottage")
        XCTAssertEqual(cottage.kind, .packing)
        XCTAssertEqual(names(cottage), ["Sunscreen", "Bug spray"])
        XCTAssertEqual(cottage.tripId, "trip-1")

        XCTAssertEqual(parse("clean the cottage").kind, .chore, "a trip name alone isn't packing")
        XCTAssertEqual(parse("friday night take out the recycling").date, date(2026, 12, 4, 19))
    }

    // MARK: Garden

    func testPlantedWithHarvest() {
        let i = parse("planted 3 tomato plants yesterday, ready in 60 days", from: .plant)
        XCTAssertEqual(i.kind, .plant)
        XCTAssertEqual(i.title, "Tomato")
        XCTAssertEqual(i.quantity, "3 plants")
        XCTAssertEqual(i.plantedAt, date(2026, 11, 29))
        XCTAssertEqual(i.date, date(2027, 1, 29))
        XCTAssertFalse(i.alwaysReady)
    }

    func testPlantedIsAPlantFromAnyTab() {
        let i = parse("I planted garlic last Saturday")
        XCTAssertEqual(i.kind, .plant)
        XCTAssertEqual(i.title, "Garlic")
        XCTAssertEqual(i.plantedAt, date(2026, 11, 28))
    }

    func testAlwaysReadyAndHerbs() {
        let basil = parse("basil, always ready", from: .plant)
        XCTAssertEqual(basil.title, "Basil")
        XCTAssertTrue(basil.alwaysReady)
        XCTAssertTrue(parse("mint", from: .plant).alwaysReady, "herbs are picked as you go")
    }

    func testReadyMonthAndRows() {
        let zucchini = parse("zucchini ready mid August", from: .plant)
        XCTAssertEqual(zucchini.title, "Zucchini")
        XCTAssertEqual(zucchini.date, date(2027, 8, 15))
        let carrots = parse("a row of carrots ready in 8 weeks", from: .plant)
        XCTAssertEqual(carrots.title, "Carrots")
        XCTAssertEqual(carrots.quantity, "1 row")
        XCTAssertEqual(carrots.date, date(2027, 1, 25))
    }

    func testGardenChores() {
        let weed = parse("weed the vegetable beds on Saturday", from: .plant)
        XCTAssertEqual(weed.kind, .chore)
        XCTAssertEqual(weed.title, "Weed the vegetable beds")
        XCTAssertTrue(weed.isGardening)
        XCTAssertEqual(weed.date, date(2026, 12, 5))
        let garlic = parse("plant garlic next week", from: .plant)
        XCTAssertEqual(garlic.kind, .chore)
        XCTAssertEqual(garlic.title, "Plant garlic")
        let fromChores = parse("weed the garden Saturday")
        XCTAssertTrue(fromChores.isGardening, "says garden")
        XCTAssertFalse(parse("clean the bathroom").isGardening)
    }

    // MARK: Wants

    func testWantWithBudgetAndCriteria() {
        let i = parse("looking for a dishwasher under $800 that's quiet and has a third rack, ideally stainless")
        XCTAssertEqual(i.kind, .want)
        XCTAssertEqual(i.title, "Dishwasher")
        XCTAssertEqual(i.budget, "under $800")
        XCTAssertEqual(i.criteria, [VoiceCriterion(text: "Quiet"),
                                    VoiceCriterion(text: "Third rack"),
                                    VoiceCriterion(text: "Stainless", isMustHave: false)])
    }

    func testWantsTabDefault() {
        let i = parse("a new couch, must be comfy, ideally grey", from: .want)
        XCTAssertEqual(i.kind, .want)
        XCTAssertEqual(i.title, "Couch")
        XCTAssertEqual(i.criteria, [VoiceCriterion(text: "Comfy"), VoiceCriterion(text: "Grey", isMustHave: false)])
    }

    func testWantBudgetInWords() {
        let i = parse("we're thinking about getting a new mattress around 1500 dollars")
        XCTAssertEqual(i.kind, .want)
        XCTAssertEqual(i.title, "Mattress")
        XCTAssertEqual(i.budget, "around $1500")
    }

    func testPossessiveNameIsNotAnAssignee() {
        let i = parse("winter tires for Alex's car", from: .want)
        XCTAssertEqual(i.title, "Winter tires for Alex's car")
        XCTAssertEqual(i.assignedMembers, [])
        XCTAssertEqual(parse("a new bike for Sam", from: .want).assignedMembers, [0])
    }

    func testAddToWants() {
        let i = parse("add a stand mixer to my wants")
        XCTAssertEqual(i.kind, .want)
        XCTAssertEqual(i.title, "Stand mixer")
    }

    // MARK: Garden and Wants, looser (found testing against Apple Intelligence)

    func testLooserGardenAndWants() {
        let tomatoes = parse("so I just put in three tomato plants yesterday and they should be ready in about 60 days", from: .plant)
        XCTAssertEqual(tomatoes.title, "Tomato")
        XCTAssertEqual(tomatoes.quantity, "3 plants")
        XCTAssertEqual(tomatoes.plantedAt, date(2026, 11, 29))
        XCTAssertEqual(tomatoes.date, date(2027, 1, 29))

        let basil = parse("basil, we can pick it whenever", from: .plant)
        XCTAssertEqual(basil.title, "Basil")
        XCTAssertTrue(basil.alwaysReady)

        let dishwasher = parse("we're looking for a dishwasher under 800 bucks that's quiet and has a third rack, stainless would be nice", from: .want)
        XCTAssertEqual(dishwasher.budget, "under $800")
        XCTAssertEqual(dishwasher.criteria, [VoiceCriterion(text: "Quiet"), VoiceCriterion(text: "Third rack"),
                                             VoiceCriterion(text: "Stainless", isMustHave: false)])

        let bike = parse("Alex wants a new road bike, budget around two thousand, has to be carbon", from: .want)
        XCTAssertEqual(bike.title, "Road bike")
        XCTAssertEqual(bike.budget, "around $2000")
        XCTAssertEqual(bike.criteria, [VoiceCriterion(text: "Carbon")])
        XCTAssertEqual(bike.assignedMembers, [1])
    }

    // MARK: Robustness

    func testEmptyAndOddInput() {
        XCTAssertEqual(parse("").kind, .chore)
        XCTAssertEqual(parse("   ", from: .shopping).kind, .shopping)
        XCTAssertFalse(parse("tomorrow").title.isEmpty, "falls back to the spoken words")
        XCTAssertFalse(parse("the").title.isEmpty)
    }

    func testTranscriptKept() {
        XCTAssertEqual(parse("buy milk").transcript, "buy milk")
    }
}
