// IndoorPlantsView.swift
// The Indoor side of the Plants tab: what needs doing now, then every plant
// by room.

import SwiftUI

struct IndoorPlantsView: View {
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter

    let open: (String) -> Void

    private var householdId: String { householdCtrl.household?.id ?? "" }

    private var due: [PlantCareEntry] {
        PlantCareEntry.all(plantStore.care, indoor: plantStore.plants, garden: [])
            .filter { PlantCareSchedule.daysLeft($0.care.nextDue) <= 0 }
    }
    private var photoDue: [HousePlantDoc] {
        plantStore.plants.filter { $0.nextPhotoDue.map { PlantCareSchedule.daysLeft($0) <= 0 } ?? false }
    }
    private var rooms: [(name: String, plants: [HousePlantDoc])] {
        let grouped = Dictionary(grouping: plantStore.plants) { $0.room ?? "" }
        return grouped.keys.sorted { ($0.isEmpty ? 1 : 0, $0) < ($1.isEmpty ? 1 : 0, $1) }
            .map { ($0.isEmpty ? (grouped.count == 1 ? "Plants" : "No Room") : $0, grouped[$0] ?? []) }
    }

    var body: some View {
        // Overlaid, not swapped in: see "Lists stay mounted when empty" in CLAUDE.md.
        List {
            if !due.isEmpty || !photoDue.isEmpty { dueSection }
            ForEach(rooms, id: \.name) { room in
                Section {
                    ForEach(room.plants) { plant in
                        NavigationLink(value: plant.id) { HousePlantRow(plant: plant, householdId: householdId) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    plantStore.deleteWithUndo(plant, undoCenter: undoCenter, householdId: householdId)
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                    }
                } header: { header(room.name, room.plants.count) }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .overlay {
            if plantStore.plants.isEmpty {
                ContentUnavailableView("No Indoor Plants Yet", systemImage: "leaf",
                                       description: Text("Tap + to add one. Set how often to water it, and keep a photo from each month to see it grow."))
            }
        }
    }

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
            ForEach(photoDue) { plant in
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

    private func header(_ title: String, _ count: Int) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Text("\(count)").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct HousePlantRow: View {
    @EnvironmentObject private var plantStore: HousePlantStore
    let plant: HousePlantDoc
    let householdId: String
    @State private var missingPhoto: String?

    var body: some View {
        HStack(spacing: 12) {
            if let photo = plant.latestPhoto, photo.id != missingPhoto {
                PhotoThumbnail(id: photo.id, householdId: householdId, size: 48) { missingPhoto = photo.id }
                    .accessibilityHidden(true)
            } else {
                Image(systemName: "leaf.fill")
                    .foregroundStyle(.green)
                    .frame(width: 48, height: 48)
                    .background(Color.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(plant.name)
                if let ready = ReadyPlant(plant) {
                    Text(ready.label).tagPill(ready.isReadyNow ? .green : .orange)
                }
                if let next = plantStore.care(for: plant.id).first {
                    Text("\(next.label) · \(PlantCareSchedule.dueLabel(next.nextDue))")
                        .font(.caption)
                        .foregroundStyle(PlantCareSchedule.daysLeft(next.nextDue) < 0 ? .red : .secondary)
                } else {
                    Text("No care set").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
