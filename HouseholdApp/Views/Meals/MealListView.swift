// MealListView.swift
import SwiftUI

struct MealListView: View {

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var mealStore:     MealStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter
    @EnvironmentObject private var router:        TabRouter

    @State private var filterIndex     = -2   // -2=All, 0+=member
    @State private var showingAddMeal  = false
    @State private var showingSavedMeals = false
    @State private var showingImport = false
    @State private var showingVoice = false
    @State private var showingVoicePaywall = false
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @State private var mealToEdit: MealDoc? = nil

    private var householdId: String { householdCtrl.household?.id ?? "" }

    private func delete(_ meal: MealDoc) {
        let hid = householdId
        mealStore.delete(meal, householdId: hid, keepPhotos: true)
        undoCenter.show("Deleted \"\(meal.displayName)\"", undo: { [mealStore] in
            mealStore.save(meal, householdId: hid)
        }, expire: {
            PhotoStore.delete(ids: meal.photoIds ?? [], householdId: hid)
        })
    }

    private var filteredMeals: [MealDoc] {
        guard filterIndex >= 0 else { return mealStore.activeMeals }
        return mealStore.activeMeals.filter {
            $0.assignedToMembers.isEmpty || $0.assignedToMembers.contains(filterIndex)
        }
    }

    /// Meals still to come (today or later) — grouped by day at the top.
    private var upcomingMeals: [MealDoc] { filteredMeals.filter { !$0.isPast } }
    /// Past meals auto-complete and sink to a single section at the bottom,
    /// most recent first.
    private var pastMeals: [MealDoc] {
        filteredMeals.filter(\.isPast).sorted { $0.day > $1.day }
    }

    /// Distinct upcoming days (start-of-day), ascending. Meals are pre-sorted by the store.
    private var days: [Date] {
        var seen = Set<Date>()
        var result: [Date] = []
        for meal in upcomingMeals {
            let d = Calendar.current.startOfDay(for: meal.day)
            if seen.insert(d).inserted { result.append(d) }
        }
        return result
    }

    private func meals(on day: Date) -> [MealDoc] {
        upcomingMeals.filter { Calendar.current.isDate($0.day, inSameDayAs: day) }
    }

    private func dayHeader(_ day: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(day)    { return "Today" }
        if cal.isDateInTomorrow(day) { return "Tomorrow" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Overlaid, not swapped in: see "Lists stay mounted when empty" in CLAUDE.md.
                List {
                    ForEach(days, id: \.self) { day in
                        Section {
                            ForEach(meals(on: day)) { meal in
                                MealRowView(meal: meal)
                                    .rowTap { mealToEdit = meal }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            delete(meal)
                                        } label: { Label("Delete", systemImage: "trash") }
                                    }
                                    .swipeActions(edge: .leading) { archiveAction(meal) }
                            }
                        } header: {
                            HStack {
                                Text(dayHeader(day)).font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Calendar.current.isDateInToday(day) ? .blue : .secondary)
                                Spacer()
                                Text("\(meals(on: day).count)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    // Past meals live at the bottom, newest first.
                    if !pastMeals.isEmpty {
                        Section {
                            ForEach(pastMeals) { meal in
                                MealRowView(meal: meal)
                                    .rowTap { mealToEdit = meal }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            delete(meal)
                                        } label: { Label("Delete", systemImage: "trash") }
                                    }
                                    .swipeActions(edge: .leading) { archiveAction(meal) }
                            }
                        } header: {
                            HStack {
                                Text("Completed").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(pastMeals.count)").font(.caption).foregroundStyle(.secondary)
                            }
                        } footer: {
                            Text("Completed meals clear after a week. Swipe right to archive one you want to keep.")
                        }
                    }

                    if !mealStore.archivedMeals.isEmpty {
                        Section {
                            NavigationLink {
                                ArchivedMealsView()
                            } label: {
                                Label("Archived Meals", systemImage: "archivebox")
                                    .badge(mealStore.archivedMeals.count)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(.compact)
                .overlay {
                    if filteredMeals.isEmpty && mealStore.archivedMeals.isEmpty {
                        if mealStore.activeMeals.isEmpty {
                            ContentUnavailableView("No Meals Planned", systemImage: "fork.knife",
                                                  description: Text("Tap + to plan a meal. Ingredients you don't have can go straight onto the Shopping list."))
                        } else {
                            ContentUnavailableView("Nothing Here", systemImage: "line.3.horizontal.decrease.circle",
                                                  description: Text("No meals for \(appSettings.memberName(at: filterIndex)). Switch the filter to All."))
                        }
                    }
                }
            }
            .navigationTitle("Meals")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        if subscriptions.isUnlocked(.voice) { showingVoice = true } else { showingVoicePaywall = true }
                    } label: {
                        Image(systemName: "mic.fill").font(.title3)
                    }
                    .accessibilityLabel("Add by voice")
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    // Text-labelled menu: the bare book and grid icons
                    // weren't self-explanatory.
                    Menu {
                        Button { showingSavedMeals = true } label: {
                            Label("My Meals", systemImage: "text.book.closed")
                        }
                        Button { showingImport = true } label: {
                            Label("Plan from Spreadsheet", systemImage: "tablecells")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3)
                    }
                    .accessibilityLabel("More meal options")
                }
                ToolbarItem(placement: .navigationBarLeading) { GuideButton(tab: .meals) }
                ToolbarItem(placement: .navigationBarTrailing) {
                    MemberFilterMenu(selection: $filterIndex)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingAddMeal = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .accessibilityLabel("Add Meal")
                }
            }
            .sheet(isPresented: $showingAddMeal) { MealFormView(meal: nil) }
            .sheet(isPresented: $showingVoice) { VoiceCaptureView(defaultKind: .meal) }
            .paywall(isPresented: $showingVoicePaywall, feature: .voice)
            .sheet(isPresented: $showingSavedMeals) { SavedMealsView() }
            .sheet(isPresented: $showingImport)     { MealPlanImportView() }
            .sheet(item: $mealToEdit)            { MealFormView(meal: $0) }
            .onAppear(perform: handleDeepLink)
            .onChange(of: router.mealToOpen) { _, _ in handleDeepLink() }
            .onChange(of: mealStore.meals.count) { _, _ in handleDeepLink() }
        }
    }

    private func archiveAction(_ meal: MealDoc) -> some View {
        Button {
            mealStore.setArchived(meal, true, householdId: householdId)
        } label: { Label("Archive", systemImage: "archivebox") }
        .tint(.indigo)
    }

    /// Opens a meal requested from another tab (grocery item badge).
    private func handleDeepLink() {
        guard let id = router.mealToOpen,
              let meal = mealStore.meals.first(where: { $0.id == id }) else { return }
        router.mealToOpen = nil
        mealToEdit = meal
    }

}
