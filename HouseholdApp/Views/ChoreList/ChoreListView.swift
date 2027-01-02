// ChoreListView.swift
import SwiftUI

struct ChoreListView: View {

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var categoryStore: CategoryStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter
    @EnvironmentObject private var router:        TabRouter

    @State private var filterIndex     = -2   // -2=All, 0+=member
    @State private var showingAddChore = false
    @State private var choreToEdit: ChoreDoc?  = nil
    @State private var showingVoice = false
    @State private var showingVoicePaywall = false
    @EnvironmentObject private var subscriptions: SubscriptionStore

    private var householdId: String { householdCtrl.household?.id ?? "" }

    private var filteredChores: [ChoreDoc] {
        // Upkeep tasks can be kept to their own tab.
        let shown = choreStore.chores.filter { $0.hiddenFromChores != true }
        guard filterIndex >= 0 else { return shown }
        return shown.filter {
            $0.assignedToMembers.isEmpty || $0.assignedToMembers.contains(filterIndex)
        }
    }

    private var sections: [ChoreSection] {
        let order: [ChoreSection] = [.overdue, .today, .thisWeek, .thisMonth, .upcoming, .noDate, .completed]
        let present = Set(filteredChores.map { $0.section })
        return order.filter { present.contains($0) }
    }

    /// Plant care set to "Also show in Chores", from a week before it's due.
    /// It's for everyone, so the person filter doesn't hide it.
    private var plantCare: [PlantCareEntry] {
        PlantCareEntry.all(plantStore.care, indoor: plantStore.plants, garden: gardenStore.plants)
            .filter { $0.care.showInChores == true && PlantCareSchedule.daysLeft($0.care.nextDue) <= 7 }
    }

    /// Overdue and today's chores come before plant care, the rest after.
    private static let urgent: [ChoreSection] = [.overdue, .today]

    private func chores(in section: ChoreSection) -> [ChoreDoc] {
        filteredChores.filter { $0.section == section }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Overlaid, not swapped in: see "Lists stay mounted when empty" in CLAUDE.md.
                List {
                    choreSections(sections.filter { Self.urgent.contains($0) })
                    if !plantCare.isEmpty {
                        Section {
                            ForEach(plantCare) { entry in
                                PlantCareRow(care: entry.care, plantName: entry.plantName) { router.openPlant(entry.care.plantId) }
                            }
                        } header: {
                            HStack {
                                Text("Plant Care").font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondary)
                                Spacer()
                                Text("\(plantCare.count)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    choreSections(sections.filter { !Self.urgent.contains($0) })
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(.compact)
                .overlay {
                    if filteredChores.isEmpty && plantCare.isEmpty {
                        if !choreStore.chores.contains(where: { $0.hiddenFromChores != true }) {
                            ContentUnavailableView("No Chores", systemImage: "checkmark.seal.fill",
                                                  description: Text("Tap + to add a chore, or the mic to say it. Repeating chores come back on their own once they're done."))
                        } else {
                            ContentUnavailableView("Nothing Here", systemImage: "line.3.horizontal.decrease.circle",
                                                  description: Text("No chores for \(appSettings.memberName(at: filterIndex)). Switch the filter to All."))
                        }
                    }
                }
            }
            .navigationTitle("Chores")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        if subscriptions.isUnlocked(.voice) { showingVoice = true } else { showingVoicePaywall = true }
                    } label: {
                        Image(systemName: "mic.fill").font(.title3)
                    }
                    .accessibilityLabel("Add by voice")
                }
                ToolbarItem(placement: .navigationBarLeading) { GuideButton(tab: .chores) }
                ToolbarItem(placement: .navigationBarTrailing) {
                    MemberFilterMenu(selection: $filterIndex)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingAddChore = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .accessibilityLabel("Add Chore")
                }
            }
            .sheet(isPresented: $showingAddChore)   { ChoreFormView(chore: nil) }
            .sheet(isPresented: $showingVoice)      { VoiceCaptureView(defaultKind: .chore) }
            .paywall(isPresented: $showingVoicePaywall, feature: .voice)
            .sheet(item: $choreToEdit)              { ChoreFormView(chore: $0) }
        }
    }

    private func choreSections(_ sections: [ChoreSection]) -> some View {
        ForEach(sections, id: \.self) { section in
            Section {
                ForEach(chores(in: section)) { chore in
                    ChoreRowView(chore: chore)
                        .rowTap { choreToEdit = chore }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            Button(role: .destructive) {
                                delete(chore)
                            } label: { Label("Delete", systemImage: "trash") }
                        }
                        .swipeActions(edge: .leading) {
                            completeSwipeAction(for: chore)
                        }
                }
            } header: { sectionHeader(section) }
        }
    }

    private func delete(_ chore: ChoreDoc) {
        let hid = householdId
        choreStore.delete(chore, householdId: hid)
        undoCenter.show("Deleted \"\(chore.titleSafe)\"") { [choreStore] in
            choreStore.save(chore, householdId: hid)
        }
    }

    private func sectionHeader(_ section: ChoreSection) -> some View {
        HStack {
            Text(section.rawValue)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(section == .overdue ? .red : .secondary)
            Spacer()
            Text("\(chores(in: section).count)").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func completeSwipeAction(for chore: ChoreDoc) -> some View {
        if chore.isCompleted {
            Button {
                choreStore.markIncomplete(chore, householdId: householdId)
            } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
            .tint(.orange)
        } else {
            Button {
                if chore.upkeepItemId != nil { router.taskToLog = chore; return }
                choreStore.markComplete(chore, byMemberIndex: appSettings.myMemberIndex, householdId: householdId)
            } label: { Label("Done", systemImage: "checkmark") }
            .tint(.green)
        }
    }
}
