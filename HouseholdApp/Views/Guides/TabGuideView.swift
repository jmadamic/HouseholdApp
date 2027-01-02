// TabGuideView.swift
// A short how-to for every tab: the "?" in each tab's top bar, and
// Settings → How-To Guides. The steps name real buttons and swipes, so update
// them in the same change as the screen they describe.

import SwiftUI

struct GuideStep: Identifiable {
    let icon: String
    let title: String
    let text: String
    var id: String { title }

    init(_ icon: String, _ title: String, _ text: String) {
        self.icon = icon
        self.title = title
        self.text = text
    }
}

extension AppTab {
    var guide: [GuideStep] {
        switch self {
        case .chores: return [
            .init("plus.circle.fill", "Add a chore", "Tap +. Choose who does it, a category, and a day, week or month for it to be due. Leave it with no one picked and it's for Everyone."),
            .init("mic.fill", "Or just say it", "Tap the microphone: \"take out the garbage every Tuesday night\". You can check it before it's saved."),
            .init("checkmark.circle.fill", "Check it off", "Tap the circle, or swipe right. A repeating chore comes back with its next date."),
            .init("repeat", "Make it repeat", "In the chore, set Repeat: daily, weekly, monthly, or your own, like the third Tuesday of every month."),
            .init("line.3.horizontal.decrease.circle", "See one person's chores", "Use the filter at the top. It shows theirs plus Everyone's."),
            .init("trash", "Change or delete", "Tap a chore to edit it. Swipe left to delete, and tap Undo if you didn't mean to. Finished chores clear after a week."),
        ]
        case .shopping: return [
            .init("plus.circle.fill", "Add an item", "Tap +. Add a quantity, a store and a type if you like. Everyone in the household sees the same list."),
            .init("mic.fill", "Add several at once", "Tap the microphone: \"2 dozen eggs, milk and paper towels from Costco\". Untick anything you don't want before adding."),
            .init("checkmark.circle.fill", "Check things off", "Tap the circle, or swipe right. Bought items move to Purchased. Clear removes them all."),
            .init("square.grid.2x2", "Group the list", "Switch between store and type at the top."),
            .init("calendar", "Need it by a date", "Set a need-by date on the item to get a reminder."),
            .init("leaf.fill", "Already growing it?", "A green Growing tag means it's ready, or nearly, in Plants. See what's ready soon, in the item, lists everything coming up."),
        ]
        case .meals: return [
            .init("plus.circle.fill", "Plan a meal", "Tap +. Pick the day and the kind of meal, and who's cooking."),
            .init("cart.badge.plus", "Shop for what's missing", "List the ingredients and tap the cart on the ones you need. They go on the Shopping list when you save, and show as Bought once they're checked off there."),
            .init("text.book.closed", "Keep favourites", "Save a meal to My Meals, in the … menu, to plan it again in one tap."),
            .init("tablecells", "Plan a lot at once", "… → Plan from Spreadsheet gives you a template to fill in and bring back. You see everything before it's added."),
            .init("link", "Keep the recipe", "Add a link, instructions or photos to the meal."),
            .init("archivebox", "Keep a past meal", "Meals clear a week after their day. Swipe right and choose Archive to keep one."),
        ]
        case .garden: return [
            .init("plus.circle.fill", "Add a plant", "Tap + and choose Indoor or Outdoor. The form shows what fits: a room and light indoors, number of plants outdoors."),
            .init("leaf.fill", "Switch sides", "Indoor and Outdoor are at the top of the tab."),
            .init("basket.fill", "Track harvests", "Set a date for each harvest, or Ready whenever for herbs. Indoor plants can have them too. Outdoors, swipe right on a plant for Harvested. Indoors, open it and tap the circle."),
            .init("cart.fill", "Buy less", "Anything ready, or nearly, shows a Growing tag on a matching Shopping item."),
            .init("drop.fill", "Set up care", "Add watering, feeding, repotting or your own job, with a longer gap in winter if you like. What's due is at the top: tap it when it's done, or swipe left for Not Yet."),
            .init("camera.fill", "Watch it grow", "Indoor plants keep up to \(HousePlantDoc.photoLimit) dated photos. Turn on the monthly reminder to take one."),
            .init("checklist", "Garden chores", "On the Outdoor side, tap the checklist to add a gardening chore. It shows in Chores too."),
            .init("moon.zzz.fill", "End the season", "Outdoors, swipe right and choose Done for Season. The plant is removed a week later. Indoor plants stay until you delete them."),
        ]
        case .packing: return [
            .init("plus.circle.fill", "Add a trip", "Tap + and set the name and dates. It works for events too."),
            .init("suitcase.rolling.fill", "Pack", "Open the trip, type an item and choose its section. Tap an item when it's packed. You can add your own sections."),
            .init("fork.knife", "Bring meals and chores", "Choose the trip on a meal and its ingredients join the Food section. Choose it on a chore, like turning off the water heater, and it's listed in the trip."),
            .init("bell.fill", "Set reminders", "Swipe right → Edit → Reminders → Custom, and pick how many days ahead. Everyone's phone gets them."),
            .init("archivebox", "Reuse a packing list", "Trips clear a week after they end. Swipe right and choose Archive to keep one."),
        ]
        case .wishes: return [
            .init("plus.circle.fill", "Add something you want", "Tap +, or say it: \"a dishwasher under $800 that's quiet\"."),
            .init("checklist", "List what matters", "Add must-haves and nice-to-haves, then tap each one an option meets."),
            .init("square.and.pencil", "Collect research together", "Add notes, links and photos as you shop around. Notes show who wrote them."),
            .init("cart.badge.plus", "Decide", "Add to Shopping List carries over the name and notes. Once you've got it, you can track its warranty in Upkeep."),
        ]
        case .upkeep: return [
            .init("plus.circle.fill", "Add something you look after", "Tap + for a car, the furnace, an appliance, or anything with a warranty."),
            .init("square.and.pencil", "Log what you've done", "Open it and tap Log Something Done. Add the date, cost, who did it and a photo of the receipt."),
            .init("repeat", "Set up regular jobs", "Add Task repeats by date, by distance, or whichever comes first. Tasks show in Chores, and checking one off adds it to the history."),
            .init("gauge.with.needle", "Keep the odometer current", "Add a reading now and then, so distance reminders come at the right time."),
            .init("exclamationmark.shield.fill", "Don't miss a warranty", "Add the end date and return deadline to be reminded before they pass."),
            .init("square.and.arrow.up", "Share the history", "Export History makes a PDF or spreadsheet, handy when you sell."),
        ]
        case .settings: return [
            .init("link", "Share your household", "Household Sharing → Send Invite Link. Everything syncs once they join."),
            .init("person.2.fill", "Say who you are", "In Household Members, add everyone and choose your own name under I am."),
            .init("bell.badge.fill", "Choose your reminders", "Notifications sets the time, which kinds you get, and whose items. Each phone has its own."),
            .init("rectangle.split.3x1.fill", "Arrange your tabs", "In Tabs, turn off what you don't use and drag the rest into order. Hidden tabs keep their data."),
            .init("person.crop.circle.fill", "Keep your household safe", "Sign in under Account, so you can get back in on a new phone."),
        ]
        }
    }
}

/// The steps for one tab.
struct TabGuideView: View {
    let tab: AppTab

    var body: some View {
        List {
            Section {
                ForEach(tab.guide) { step in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: step.icon)
                            .font(.body.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 32, height: 32)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.title).fontWeight(.semibold)
                            Text(step.text).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Using \(tab.label)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Every guide, for Settings. Includes tabs hidden on this phone.
struct GuideListView: View {
    var body: some View {
        List(AppTab.allCases) { tab in
            NavigationLink { TabGuideView(tab: tab) } label: {
                SettingsRow(icon: tab.icon, color: .accentColor, title: tab.label,
                            subtitle: tab == .settings ? "Sharing, reminders and your tabs" : tab.summary)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("How-To Guides")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The "?" in a tab's top bar.
struct GuideButton: View {
    let tab: AppTab
    @State private var isShowing = false

    var body: some View {
        Button { isShowing = true } label: {
            Image(systemName: "questionmark.circle").font(.title3)
        }
        .accessibilityLabel("How to use \(tab.label)")
        .sheet(isPresented: $isShowing) {
            NavigationStack {
                TabGuideView(tab: tab)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { isShowing = false } } }
            }
        }
    }
}
