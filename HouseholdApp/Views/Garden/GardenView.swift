// GardenView.swift
// The Garden tab, in two sides. Garden: what's growing and when it'll be ready
// (to inform grocery shopping), plus gardening chores, which also appear in
// the Chores tab. Indoor: IndoorPlantsView. Either kind can have care jobs.

import SwiftUI

private enum GardenSide: String, CaseIterable {
    case garden = "Garden", indoor = "Indoor"
}

struct GardenView: View {

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var router:        TabRouter
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter

    @AppStorage("gardenSide") private var side = GardenSide.garden
    /// The indoor plant that's open.
    @State private var path: [String] = []
    @State private var showingAddIndoor = false
    @State private var showingAddPlant = false
    @State private var showingVoice = false
    @State private var showingVoicePaywall = false
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @State private var plantToEdit: GardenPlantDoc? = nil
    @State private var showingAddChore = false
    @State private var choreToEdit: ChoreDoc? = nil

    private var householdId: String { householdCtrl.household?.id ?? "" }

    private func delete(_ plant: GardenPlantDoc) {
        let hid = householdId
        let care = plantStore.care(for: plant.id)
        plantStore.deleteCare(for: plant.id, householdId: hid)
        gardenStore.delete(plant, householdId: hid, keepPhotos: true)
        undoCenter.show("Deleted \"\(plant.nameSafe)\"", undo: { [gardenStore, plantStore] in
            gardenStore.save(plant, householdId: hid)
            for job in care { plantStore.save(job, householdId: hid) }
        }, expire: {
            PhotoStore.delete(ids: plant.photoIds ?? [], householdId: hid)
        })
    }

    private var growing:   [GardenPlantDoc] { gardenStore.plants.filter { !$0.isFullyHarvested } }
    private var harvested: [GardenPlantDoc] { gardenStore.plants.filter { $0.isFullyHarvested } }
    private var careDue: [PlantCareEntry] {
        PlantCareEntry.all(plantStore.care, indoor: [], garden: gardenStore.plants)
            .filter { PlantCareSchedule.daysLeft($0.care.nextDue) <= 0 }
    }
    private var gardenChores: [ChoreDoc] {
        choreStore.chores.filter { $0.isGardening == true && !$0.isCompleted }
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("Show", selection: $side) {
                    ForEach(GardenSide.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                switch side {
                case .garden: gardenList
                case .indoor: IndoorPlantsView { path = [$0] }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationDestination(for: String.self) { HousePlantDetailView(plantId: $0) }
            .navigationTitle("Garden")
            .toolbar {
                // Voice and garden chores make garden things only.
                if side == .garden {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            if subscriptions.isUnlocked(.voice) { showingVoice = true } else { showingVoicePaywall = true }
                        } label: {
                            Image(systemName: "mic.fill").font(.title3)
                        }
                        .accessibilityLabel("Add by voice")
                    }
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button { showingAddChore = true } label: {
                            Image(systemName: "checklist").font(.title3)
                        }
                        .accessibilityLabel("Add Garden Chore")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { if side == .garden { showingAddPlant = true } else { showingAddIndoor = true } } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .accessibilityLabel(side == .garden ? "Add Plant" : "Add Indoor Plant")
                }
            }
            .sheet(isPresented: $showingAddIndoor) { HousePlantFormView(plant: nil) }
            .sheet(isPresented: $showingAddPlant) { PlantFormView(plant: nil) }
            .sheet(isPresented: $showingVoice) { VoiceCaptureView(defaultKind: .plant) }
            .paywall(isPresented: $showingVoicePaywall, feature: .voice)
            .sheet(item: $plantToEdit)            { PlantFormView(plant: $0) }
            .sheet(isPresented: $showingAddChore) { ChoreFormView(chore: nil, defaultGardening: true) }
            .sheet(item: $choreToEdit)            { ChoreFormView(chore: $0) }
            .onAppear(perform: handleDeepLink)
            .onChange(of: router.plantToOpen) { _, _ in handleDeepLink() }
        }
    }

    private var gardenList: some View {
        // The List stays mounted even when empty, with the empty state
        // overlaid: swapping the List out for ContentUnavailableView while
        // a swipe-delete of the last row is animating crashes UIKit
        // ("Invalid number of items in section").
        List {
            if !careDue.isEmpty {
                Section {
                    ForEach(careDue) { entry in
                        PlantCareRow(care: entry.care, plantName: entry.plantName) { openPlant(entry.care.plantId) }
                    }
                } header: {
                    Label("Care Due", systemImage: "drop.fill").font(.subheadline.weight(.semibold))
                }
            }
            if !growing.isEmpty {
                Section {
                    ForEach(growing) { plant in
                        plantRow(plant)
                            .rowTap { plantToEdit = plant }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    delete(plant)
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                            .swipeActions(edge: .leading) {
                                if !plant.alwaysReady {
                                    Button {
                                        gardenStore.markNextHarvested(plant, householdId: householdId)
                                    } label: { Label("Harvested", systemImage: "basket.fill") }
                                    .tint(.green)
                                }
                                Button {
                                    gardenStore.setDoneForSeason(plant, true, householdId: householdId)
                                } label: { Label("Done for Season", systemImage: "moon.zzz.fill") }
                                .tint(.brown)
                            }
                    }
                } header: {
                    HStack {
                        Label("Growing", systemImage: "leaf.fill")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text("\(growing.count)").font(.caption).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Items that are ready (or close) show a hint on the shopping list so you can hold off buying them. Swipe right on a plant to mark it done for the season.")
                }
            }

            if !gardenChores.isEmpty {
                Section {
                    ForEach(gardenChores) { chore in
                        ChoreRowView(chore: chore)
                            .rowTap { choreToEdit = chore }
                    }
                } header: {
                    Label("Garden Chores", systemImage: "checkmark.circle")
                        .font(.subheadline.weight(.semibold))
                } footer: {
                    Text("These also appear in the Chores tab.")
                }
            }

            if !harvested.isEmpty {
                Section {
                    ForEach(harvested) { plant in
                        plantRow(plant)
                            .rowTap { plantToEdit = plant }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    delete(plant)
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    if plant.isDoneForSeason {
                                        gardenStore.setDoneForSeason(plant, false, householdId: householdId)
                                    } else {
                                        gardenStore.unmarkLastHarvested(plant, householdId: householdId)
                                    }
                                } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                                .tint(.orange)
                            }
                    }
                } header: {
                    HStack {
                        Text("Done").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(harvested.count)").font(.caption).foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Removed automatically a week after the last harvest or the end of the season. Swipe right to undo.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .overlay {
            if gardenStore.plants.isEmpty && gardenChores.isEmpty {
                ContentUnavailableView("Nothing Growing Yet", systemImage: "leaf.fill",
                                      description: Text("Tap + or the mic to add something you're growing (\"planted 3 tomato plants today\"), or mark a chore as gardening to see it here."))
            }
        }
    }

    /// Opens a plant from a care job here or in Chores.
    private func openPlant(_ id: String) {
        if plantStore.plant(id) != nil { side = .indoor; path = [id] }
        else if let plant = gardenStore.plants.first(where: { $0.id == id }) { side = .garden; path = []; plantToEdit = plant }
    }

    private func handleDeepLink() {
        guard let id = router.plantToOpen else { return }
        router.plantToOpen = nil
        openPlant(id)
    }

    private func plantRow(_ plant: GardenPlantDoc) -> some View {
        let done = plant.isFullyHarvested
        let remaining = plant.pendingHarvests.count
        return HStack(spacing: 12) {
            Image(systemName: plant.isDoneForSeason ? "moon.zzz.fill"
                  : done ? "basket.fill" : (plant.alwaysReady ? "scissors" : "leaf.fill"))
                .font(.title3)
                .foregroundStyle(done ? .brown : .green)
                .frame(width: 36, height: 36)
                .background((done ? Color.brown : Color.green).opacity(0.1), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(plant.nameSafe)
                        .strikethrough(done, color: .secondary)
                        .foregroundStyle(done ? .secondary : .primary)
                    PhotoBadge(ids: plant.photoIds)
                }
                TagRow {
                    readyBadge(plant)
                    if remaining > 1 && !done {
                        Text("+\(remaining - 1) more harvest\(remaining - 1 == 1 ? "" : "s")")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let qty = plant.quantity, !qty.isEmpty {
                        Text(qty).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            Spacer()
        }
        .opacity(done ? 0.6 : 1.0)
        // One element, so the row's button reads this summary rather than
        // its children's text run together (see ShoppingRowView).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(plant.nameSafe), \(plant.readyLabel)\(remaining > 1 && !done ? ", \(remaining - 1) more harvests coming" : "")\(plant.photoIds?.isEmpty == false ? ", has photos" : "")")
    }

    private func readyBadge(_ plant: GardenPlantDoc) -> some View {
        let done  = plant.isFullyHarvested
        let ready = (plant.nextHarvest?.daysUntilReady ?? 1) <= 0
        let color: Color = done ? .brown : (ready ? .green : .orange)
        return Text(plant.readyLabel)
            .tagPill(color)
    }
}
