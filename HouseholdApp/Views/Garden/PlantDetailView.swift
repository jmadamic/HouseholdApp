// PlantDetailView.swift
// One plant, indoors or out: its care, harvests, photo timeline, details, and what's been done.

import SwiftUI

struct PlantDetailView: View {
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter
    @Environment(\.dismiss) private var dismiss

    let plantId: String
    @State private var showingEdit = false

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var stores: PlantStores { PlantStores(indoor: plantStore, outdoor: gardenStore, householdId: householdId) }

    var body: some View {
        Group {
            if let plant = stores.plant(plantId) { content(plant) } else {
                // Deleted, here or on another phone.
                ContentUnavailableView("Not Here Anymore", systemImage: "leaf")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ plant: any PlantDoc) -> some View {
        let care = plantStore.care(for: plant.id)
        return List {
            Section {
                ForEach(care) { job in
                    PlantCareRow(care: job, plantName: plant.name, showsPlant: false) { showingEdit = true }
                }
                if care.isEmpty {
                    Button { showingEdit = true } label: { Label("Add Care Reminders", systemImage: "plus.circle") }
                }
            } header: {
                Text("Care")
            } footer: {
                if !care.isEmpty { Text("Soil still wet? Swipe left for Not Yet to be asked again in \(HousePlantStore.snoozeDays) days.") }
            }

            harvests(plant)

            PlantPhotoSection(plant: plant)

            details(plant)
            history(care)

            if let plant = plant as? GardenPlantDoc { seasonSection(plant) }

            Section {
                Button("Delete Plant", role: .destructive) {
                    stores.delete(plant, undoCenter: undoCenter)
                    dismiss()
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle(plant.name)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("Edit") { showingEdit = true } } }
        .sheet(isPresented: $showingEdit) { PlantFormView(editing: plant) }
    }

    /// What's coming, then the last few picked. Nothing for a plant without harvests.
    @ViewBuilder
    private func harvests(_ plant: any PlantDoc) -> some View {
        let picked = plant.allHarvests.filter(\.isHarvested)
            .sorted { ($0.harvestedAt ?? .distantPast) > ($1.harvestedAt ?? .distantPast) }
        if plant.alwaysReady {
            Section("Harvest") { Label("Ready whenever", systemImage: "scissors") }
        } else if !plant.allHarvests.isEmpty {
            Section("Harvest") {
                ForEach(plant.pendingHarvests + picked.prefix(3)) { harvest in harvestRow(harvest, of: plant) }
                Button { showingEdit = true } label: { Label("Add a Harvest", systemImage: "plus.circle") }
            }
        }
    }

    private func harvestRow(_ harvest: PlantHarvest, of plant: any PlantDoc) -> some View {
        HStack(spacing: 12) {
            Image(systemName: harvest.isHarvested ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(harvest.isHarvested ? Color.green : Color.secondary)
                .frame(width: 44, height: 44)
            Text(label(harvest)).foregroundStyle(harvest.isHarvested ? .secondary : .primary)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(harvest))
        .rowTap {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            stores.toggleHarvest(harvest.id, of: plant.id)
        }
        .accessibilityHint(harvest.isHarvested ? "Marks it not harvested" : "Marks it harvested")
    }

    private func label(_ harvest: PlantHarvest) -> String {
        guard harvest.isHarvested else { return harvest.readyLabel }
        let day = (harvest.harvestedAt ?? harvest.expectedDate).formatted(date: .abbreviated, time: .omitted)
        return "\(harvest.amount.map { "\($0), harvested" } ?? "Harvested") \(day)"
    }

    /// Outdoor plants end; indoor ones don't.
    private func seasonSection(_ plant: GardenPlantDoc) -> some View {
        Section {
            Button {
                gardenStore.setDoneForSeason(plant, !plant.isDoneForSeason, householdId: householdId)
            } label: {
                if plant.isDoneForSeason {
                    Label("Still Growing", systemImage: "arrow.uturn.backward")
                } else {
                    Label("Done for the Season", systemImage: "moon.zzz.fill")
                }
            }
        } footer: {
            Text(plant.isDoneForSeason
                 ? "This plant is removed automatically a week after the season ended."
                 : "Marks it done (even with harvests left) and removes it automatically after a week.")
        }
    }

    @ViewBuilder
    private func details(_ plant: any PlantDoc) -> some View {
        if plant.quantity != nil || plant.room != nil || plant.lightEnum != nil || plant.pot != nil
            || plant.startedAt != nil || plant.notes != nil {
            Section("Details") {
                if let quantity = plant.quantity { LabeledContent("How many", value: quantity) }
                if let room = plant.room { LabeledContent(plant.side == .indoor ? "Room" : "Spot", value: room) }
                if let light = plant.lightEnum { LabeledContent("Light", value: light.label) }
                if let pot = plant.pot { LabeledContent("Pot", value: pot) }
                if let date = plant.startedAt { LabeledContent("Planted or got it", value: date.formatted(date: .abbreviated, time: .omitted)) }
                if let notes = plant.notes { Text(notes) }
            }
        }
    }

    @ViewBuilder
    private func history(_ care: [PlantCareDoc]) -> some View {
        let done = care.flatMap { job in (job.doneDates ?? []).map { (label: job.label, icon: job.kindEnum.icon, date: $0) } }
            .sorted { $0.date > $1.date }
            .prefix(10)
        if !done.isEmpty {
            Section("Recently Done") {
                ForEach(Array(done.enumerated()), id: \.offset) { _, entry in
                    LabeledContent {
                        Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                    } label: {
                        Label(entry.label, systemImage: entry.icon)
                    }
                }
            }
        }
    }
}
