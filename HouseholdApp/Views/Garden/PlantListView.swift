// PlantListView.swift
// One side of the Plants tab, the same for both: what needs doing now, then
// every plant by room (or spot, outdoors). Outdoors adds garden chores and the
// plants that are done.

import SwiftUI

struct PlantListView: View {
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter

    let side: PlantSide
    let open: (String) -> Void
    @State private var choreToEdit: ChoreDoc?

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var stores: PlantStores { PlantStores(indoor: plantStore, outdoor: gardenStore, householdId: householdId) }

    private var growing: [any PlantDoc] { stores.plants(on: side).filter { !$0.isFinished } }
    private var due: [PlantCareEntry] {
        PlantCareEntry.all(plantStore.care, indoor: side == .indoor ? plantStore.plants : [],
                           garden: side == .outdoor ? gardenStore.plants : [])
            .filter { PlantCareSchedule.daysLeft($0.care.nextDue) <= 0 }
    }
    private var photoDue: [any PlantDoc] {
        growing.filter { $0.nextPhotoDue.map { PlantCareSchedule.daysLeft($0) <= 0 } ?? false }
    }
    private var rooms: [(name: String, plants: [any PlantDoc])] {
        let grouped = Dictionary(grouping: growing) { $0.room ?? "" }
        let unplaced = side == .indoor ? "No Room" : "No Spot"
        return grouped.keys.sorted { ($0.isEmpty ? 1 : 0, $0) < ($1.isEmpty ? 1 : 0, $1) }
            .map { ($0.isEmpty ? (grouped.count == 1 ? "Plants" : unplaced) : $0, grouped[$0] ?? []) }
    }
    private var chores: [ChoreDoc] {
        side == .outdoor ? choreStore.chores.filter { $0.isGardening == true && !$0.isCompleted } : []
    }
    private var finished: [GardenPlantDoc] {
        side == .outdoor ? gardenStore.plants.filter(\.isFinished) : []
    }

    var body: some View {
        // Overlaid, not swapped in: see "Lists stay mounted when empty" in CLAUDE.md.
        List {
            if !due.isEmpty || !photoDue.isEmpty { dueSection }
            ForEach(rooms, id: \.name) { room in
                Section {
                    ForEach(room.plants, id: \.id) { plant in growingRow(plant) }
                } header: { header(room.name, room.plants.count) }
            }
            if !chores.isEmpty { choreSection }
            if !finished.isEmpty { finishedSection }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .overlay {
            if stores.plants(on: side).isEmpty && chores.isEmpty {
                ContentUnavailableView("No \(side.label) Plants Yet", systemImage: "leaf",
                                       description: Text("Tap + or the mic to add one. Set how often to water it, when it's ready to pick, and keep a photo from each month to see it grow."))
            }
        }
        .sheet(item: $choreToEdit) { ChoreFormView(chore: $0) }
    }

    // MARK: - Sections

    private var dueSection: some View {
        let water = due.filter { $0.care.kindEnum == .water }
        return Section {
            if water.count > 1 {
                Button {
                    plantStore.complete(water.map(\.care), message: "Watered \(water.count) plants",
                                        undoCenter: undoCenter, householdId: householdId)
                } label: {
                    Label("Watered All \(water.count)", systemImage: "drop.fill")
                }
            }
            ForEach(due) { entry in
                PlantCareRow(care: entry.care, plantName: entry.plantName) { open(entry.care.plantId) }
            }
            ForEach(photoDue, id: \.id) { plant in
                HStack(spacing: 12) {
                    Image(systemName: "camera.fill")
                        .font(.title3).foregroundStyle(Color.accentColor)
                        .frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New photo of \(plant.name)")
                        Text(plant.latestPhoto.map { "Last one \($0.takenAt.formatted(date: .abbreviated, time: .omitted))" } ?? "No photos yet")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                }
                .accessibilityElement(children: .combine)
                .rowTap { open(plant.id) }
            }
        } header: {
            header("Due Now", due.count + photoDue.count)
        }
    }

    private func growingRow(_ plant: any PlantDoc) -> some View {
        NavigationLink(value: plant.id) { PlantRow(plant: plant, householdId: householdId) }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) { deleteButton(plant) }
            .swipeActions(edge: .leading) {
                if let next = plant.nextHarvest {
                    Button { stores.toggleHarvest(next.id, of: plant.id) } label: { Label("Harvested", systemImage: "basket.fill") }
                        .tint(.green)
                }
                if let plant = plant as? GardenPlantDoc {
                    Button {
                        gardenStore.setDoneForSeason(plant, true, householdId: householdId)
                    } label: { Label("Done for Season", systemImage: "moon.zzz.fill") }
                    .tint(.brown)
                }
            }
    }

    private var choreSection: some View {
        Section {
            ForEach(chores) { chore in
                ChoreRowView(chore: chore).rowTap { choreToEdit = chore }
            }
        } header: {
            header("Garden Chores", chores.count)
        } footer: {
            Text("These also appear in the Chores tab.")
        }
    }

    private var finishedSection: some View {
        Section {
            ForEach(finished) { plant in
                NavigationLink(value: plant.id) { PlantRow(plant: plant, householdId: householdId) }
                    .swipeActions(edge: .trailing) { deleteButton(plant) }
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
            header("Done", finished.count)
        } footer: {
            Text("Removed automatically a week after the last harvest or the end of the season. Swipe right to undo.")
        }
    }

    private func deleteButton(_ plant: any PlantDoc) -> some View {
        Button(role: .destructive) { stores.delete(plant, undoCenter: undoCenter) } label: { Label("Delete", systemImage: "trash") }
    }

    private func header(_ title: String, _ count: Int) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Text("\(count)").font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Row

private struct PlantRow: View {
    @EnvironmentObject private var plantStore: HousePlantStore
    let plant: any PlantDoc
    let householdId: String
    @State private var missingPhoto: String?

    private var finishedLabel: String {
        (plant as? GardenPlantDoc)?.isDoneForSeason == true ? "Done for the season" : "Harvested"
    }

    var body: some View {
        HStack(spacing: 12) {
            if let photo = plant.latestPhoto, photo.id != missingPhoto {
                PhotoThumbnail(id: photo.id, householdId: householdId, size: 48) { missingPhoto = photo.id }
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "leaf.fill")
                    .foregroundStyle(plant.isFinished ? .brown : .green)
                    .frame(width: 48, height: 48)
                    .background((plant.isFinished ? Color.brown : .green).opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(plant.name)
                    .strikethrough(plant.isFinished, color: .secondary)
                    .foregroundStyle(plant.isFinished ? .secondary : .primary)
                let more = plant.pendingHarvests.count - 1
                let ready = ReadyPlant(plant)
                if plant.isFinished || ready != nil || plant.quantity != nil {
                    TagRow {
                        if plant.isFinished {
                            Text(finishedLabel).tagPill(.brown)
                        } else if let ready {
                            Text(ready.label).tagPill(ready.isReadyNow ? .green : .orange)
                            if more > 0 { detail("+\(more) more harvest\(more == 1 ? "" : "s")") }
                        }
                        if let quantity = plant.quantity, !quantity.isEmpty { detail(quantity) }
                    }
                }
                if !plant.isFinished, let next = plantStore.care(for: plant.id).first {
                    Text("\(next.label) · \(PlantCareSchedule.dueLabel(next.nextDue))")
                        .font(.caption)
                        .foregroundStyle(PlantCareSchedule.daysLeft(next.nextDue) < 0 ? .red : .secondary)
                }
            }
        }
        .opacity(plant.isFinished ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
    }
}
