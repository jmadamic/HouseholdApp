// HousePlantDetailView.swift
// One indoor plant: its care, harvests, photo timeline, details, and what's been done.

import SwiftUI

struct HousePlantDetailView: View {
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter
    @Environment(\.dismiss) private var dismiss

    let plantId: String
    @State private var showingEdit = false

    private var householdId: String { householdCtrl.household?.id ?? "" }

    var body: some View {
        Group {
            if let plant = plantStore.plant(plantId) { content(plant) } else {
                // Deleted, here or on another phone.
                ContentUnavailableView("Not Here Anymore", systemImage: "leaf")
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ plant: HousePlantDoc) -> some View {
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

            Section {
                Button("Delete Plant", role: .destructive) { delete(plant, care) }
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
    private func harvests(_ plant: HousePlantDoc) -> some View {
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

    private func harvestRow(_ harvest: PlantHarvest, of plant: HousePlantDoc) -> some View {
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
            var all = plant.allHarvests
            guard let index = all.firstIndex(where: { $0.id == harvest.id }) else { return }
            all[index].isHarvested.toggle()
            all[index].harvestedAt = all[index].isHarvested ? Date() : nil
            plantStore.setHarvests(all, plantId: plant.id, householdId: householdId)
        }
        .accessibilityHint(harvest.isHarvested ? "Marks it not harvested" : "Marks it harvested")
    }

    private func label(_ harvest: PlantHarvest) -> String {
        guard harvest.isHarvested else { return harvest.readyLabel }
        let day = (harvest.harvestedAt ?? harvest.expectedDate).formatted(date: .abbreviated, time: .omitted)
        return "\(harvest.amount.map { "\($0), harvested" } ?? "Harvested") \(day)"
    }

    @ViewBuilder
    private func details(_ plant: HousePlantDoc) -> some View {
        if plant.room != nil || plant.lightEnum != nil || plant.pot != nil || plant.acquiredAt != nil || plant.notes != nil {
            Section("Details") {
                if let room = plant.room { LabeledContent("Room", value: room) }
                if let light = plant.lightEnum { LabeledContent("Light", value: light.label) }
                if let pot = plant.pot { LabeledContent("Pot", value: pot) }
                if let date = plant.acquiredAt { LabeledContent("Got it", value: date.formatted(date: .abbreviated, time: .omitted)) }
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

    private func delete(_ plant: HousePlantDoc, _ care: [PlantCareDoc]) {
        plantStore.deleteWithUndo(plant, undoCenter: undoCenter, householdId: householdId)
        dismiss()
    }
}

extension HousePlantStore {
    func deleteWithUndo(_ plant: HousePlantDoc, undoCenter: UndoCenter, householdId: String) {
        let jobs = care(for: plant.id)
        delete(plant, householdId: householdId, keepPhotos: true)
        undoCenter.show("Deleted \"\(plant.name)\"", undo: { [self] in
            save(plant, householdId: householdId)
            for job in jobs { save(job, householdId: householdId) }
        }, expire: {
            PhotoStore.delete(ids: (plant.photos ?? []).map(\.id), householdId: householdId)
        })
    }
}
