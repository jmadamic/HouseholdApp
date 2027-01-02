// PlantFormView.swift
// Add or edit a plant. A new one starts with Indoor or Outdoor, and the form
// shows that side's options. Both kinds can have dated harvests, each with an
// optional amount ("2 zucchinis") that the shopping-list hint shows, or be
// ready whenever you pick. The side can't change once saved: indoor and
// outdoor plants are separate documents (HousePlantDoc, GardenPlantDoc).

import SwiftUI

/// The two sides of the Plants tab. Raw values are stored on each phone.
enum PlantSide: String, CaseIterable {
    case indoor = "Indoor", outdoor = "Garden"

    static let storageKey = "gardenSide"
    var label: String { self == .indoor ? "Indoor" : "Outdoor" }
}

private enum HarvestMode: String {
    case none, dates, whenever
}

struct PlantFormView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    /// The outdoor plant to edit, or a draft to start from.
    private let plant: GardenPlantDoc?
    /// The indoor plant to edit.
    private let housePlant: HousePlantDoc?
    private let isNew: Bool

    /// The side shown in the Plants tab; follows a plant just added.
    @AppStorage(PlantSide.storageKey) private var shownSide = PlantSide.outdoor

    @State private var side: PlantSide
    @State private var loaded = false
    /// The fields as loaded, to tell an edited form from an untouched one.
    @State private var cleanDraft: String?
    @State private var newId = UUID().uuidString

    // Both kinds
    @State private var name = ""
    @State private var notes = ""
    /// Planted (outdoor) or got it (indoor).
    @State private var tracksDate = false
    @State private var startedAt = Calendar.current.startOfDay(for: .now)
    /// Kept per side, so looking at the other one doesn't lose the choice.
    @State private var indoorHarvest = HarvestMode.none
    @State private var outdoorHarvest = HarvestMode.dates
    @State private var harvests = [PlantHarvest(expectedDate: Calendar.current.startOfDay(for: .now))]
    @State private var care: [PlantCareDoc] = []
    @State private var originalCare: [PlantCareDoc] = []
    /// The watering job a new indoor plant starts with.
    @State private var starterCare: [PlantCareDoc] = []
    @StateObject private var photos = PhotoDraft()

    // Outdoor
    @State private var quantity = ""

    // Indoor
    @State private var room = ""
    @State private var light = ""
    @State private var pot = ""
    @State private var photoReminder = true

    /// A new plant, on the given side.
    init(newOn side: PlantSide) {
        plant = nil; housePlant = nil; isNew = true
        _side = State(initialValue: side)
    }
    /// A new plant handed over already filled in (voice entry).
    init(draft: GardenPlantDoc, side: PlantSide) {
        plant = draft; housePlant = nil; isNew = true
        _side = State(initialValue: side)
    }
    init(editing plant: GardenPlantDoc) {
        self.plant = plant; housePlant = nil; isNew = false
        _side = State(initialValue: .outdoor)
    }
    init(editing plant: HousePlantDoc) {
        self.plant = nil; housePlant = plant; isNew = false
        _side = State(initialValue: .indoor)
    }

    private var plantId: String { housePlant?.id ?? plant?.id ?? newId }
    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var harvestMode: HarvestMode { side == .indoor ? indoorHarvest : outdoorHarvest }
    private var isValid: Bool { !trimmedName.isEmpty && (harvestMode != .dates || !harvests.isEmpty) }
    private var draftSnapshot: String {
        String(describing: [name, notes, tracksDate, startedAt, indoorHarvest, outdoorHarvest, harvests, care,
                            photos.ids, quantity, room, light, pot, photoReminder] as [Any])
    }

    var body: some View {
        NavigationStack {
            Form {
                if isNew {
                    Section {
                        Picker("Where it grows", selection: $side) {
                            ForEach(PlantSide.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    } footer: {
                        Text(side == .indoor
                             ? "A houseplant or an indoor herb, with a room and a photo timeline."
                             : "Something in the garden, a bed or a planter outside.")
                    }
                }

                Section {
                    TextField(side == .indoor ? "Name, e.g. \"Monstera\"" : "What are you growing?", text: $name)
                    if side == .indoor { roomField } else {
                        TextField("Number of plants (optional, e.g. \"3 plants\")", text: $quantity)
                    }
                } footer: {
                    if harvestMode != .none {
                        Text("Use the same name you'd put on the grocery list (e.g. \"Basil\") so the shopping hint can match it.")
                    }
                }

                // What matters most comes first: watering indoors, harvests outdoors.
                if side == .indoor {
                    PlantCareEditor(plantId: plantId, care: $care)
                    harvestSection
                } else {
                    harvestSection
                    PlantCareEditor(plantId: plantId, care: $care)
                }

                // A saved indoor plant's photos are in its timeline, with their dates.
                if side == .outdoor || isNew { PhotoSection(draft: photos) }

                if side == .indoor { indoorSections } else { outdoorSections }
            }
            .navigationTitle(isNew ? "New Plant" : "Edit Plant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(!isValid || photos.isUploading).fontWeight(.semibold)
                }
            }
            .onAppear(perform: load)
            .onChange(of: side) { _, _ in sideChanged() }
            // Once edited, a stray swipe can't throw the form away; Cancel still can.
            .interactiveDismissDisabled(cleanDraft != nil && cleanDraft != draftSnapshot)
        }
    }

    // MARK: - Sections

    private var roomField: some View {
        HStack {
            TextField("Room (optional)", text: $room)
            if !plantStore.rooms.isEmpty {
                Menu {
                    ForEach(plantStore.rooms, id: \.self) { option in Button(option) { room = option } }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .frame(width: 44, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Choose a room")
            }
        }
    }

    private var harvestSection: some View {
        Section {
            Picker("Harvest", selection: side == .indoor ? $indoorHarvest : $outdoorHarvest) {
                if side == .indoor { Text("None").tag(HarvestMode.none) }
                Text("On dates").tag(HarvestMode.dates)
                Text("Ready whenever").tag(HarvestMode.whenever)
            }
            if harvestMode == .dates {
                ForEach($harvests) { $harvest in harvestRow($harvest) }
                    .onDelete { harvests.remove(atOffsets: $0) }
                Button {
                    // Next harvest defaults to a week after the last one.
                    let base = harvests.last?.expectedDate ?? Calendar.current.startOfDay(for: .now)
                    let next = Calendar.current.date(byAdding: .day, value: 7, to: base) ?? base
                    harvests.append(PlantHarvest(expectedDate: next))
                } label: {
                    Label(harvests.isEmpty ? "Add a Harvest" : "Add Another Harvest", systemImage: "plus.circle").font(.subheadline)
                }
            }
        } header: {
            Text("Harvest")
        } footer: {
            switch harvestMode {
            case .none:
                Text("For herbs, peppers, citrus or anything else you pick, choose when it's ready.")
            case .whenever:
                Text("For herbs and cut-and-come-again greens: no dates. It shows as \"Ready whenever\", and the shopping hint always applies.")
            case .dates:
                Text("Plants can produce more than once: add a row per expected batch. \"How much\" shows on the shopping hint, e.g. \"2 zucchinis ready now\". Swipe a row to remove it.")
            }
        }
    }

    @ViewBuilder
    private var indoorSections: some View {
        Section {
            Toggle("Monthly photo reminder", isOn: $photoReminder)
        } footer: {
            Text("A month after the last photo, so you can see how it's growing. Keeps up to \(HousePlantDoc.photoLimit) photos.")
        }

        Section("Details (optional)") {
            Picker("Light", selection: $light) {
                Text("Not set").tag("")
                ForEach(PlantLight.allCases) { Text($0.label).tag($0.rawValue) }
            }
            TextField("Pot, e.g. \"6 inch terracotta\"", text: $pot)
            Toggle("Track when you got it", isOn: $tracksDate)
            if tracksDate {
                DatePicker("Got it", selection: $startedAt, in: ...Date(), displayedComponents: .date)
            }
            TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...10)
        }
    }

    @ViewBuilder
    private var outdoorSections: some View {
        Section("Details (optional)") {
            Toggle("Track planted date", isOn: $tracksDate)
            if tracksDate {
                DatePicker("Planted", selection: $startedAt, in: ...Date(), displayedComponents: .date)
            }
            TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...10)
        }

        if let plant, !isNew {
            Section {
                Button {
                    gardenStore.setDoneForSeason(plant, !plant.isDoneForSeason, householdId: householdId)
                    dismiss()
                } label: {
                    if plant.isDoneForSeason {
                        Label("Still Growing — Undo Done for Season", systemImage: "arrow.uturn.backward")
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
    }

    private func harvestRow(_ harvest: Binding<PlantHarvest>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DatePicker("Ready", selection: harvest.expectedDate, displayedComponents: .date)

            TextField("How much? e.g. \"2 zucchinis\", \"some raspberries\"",
                      text: Binding(
                        get: { harvest.wrappedValue.amount ?? "" },
                        set: { harvest.wrappedValue.amount = $0.isEmpty ? nil : $0 }
                      ))
                .font(.subheadline)

            // Mark this batch as picked (or undo). Same effect as the
            // "Harvested" swipe in the Outdoor list, available while editing.
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                harvest.wrappedValue.isHarvested.toggle()
                harvest.wrappedValue.harvestedAt = harvest.wrappedValue.isHarvested ? Date() : nil
            } label: {
                Label(harvest.wrappedValue.isHarvested ? "Harvested — tap to undo" : "Mark as Harvested",
                      systemImage: harvest.wrappedValue.isHarvested ? "checkmark.circle.fill" : "basket")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(harvest.wrappedValue.isHarvested ? .green : .brown)
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }

    // MARK: - Loading and saving

    private func load() {
        guard !loaded else { return }
        loaded = true
        photos.start(ids: plant?.photoIds, householdId: householdId)
        if let p = housePlant {
            name = p.name
            notes = p.notes ?? ""
            room = p.room ?? ""
            light = p.light ?? ""
            pot = p.pot ?? ""
            photoReminder = p.photoReminder == true
            tracksDate = p.acquiredAt != nil
            startedAt = p.acquiredAt ?? startedAt
            indoorHarvest = p.alwaysReady ? .whenever : p.allHarvests.isEmpty ? .none : .dates
            if indoorHarvest == .dates { harvests = p.allHarvests }
        } else if let p = plant {
            name = p.name
            notes = p.notes ?? ""
            quantity = p.quantity ?? ""
            tracksDate = p.plantedAt != nil
            startedAt = p.plantedAt ?? startedAt
            outdoorHarvest = p.alwaysReady ? .whenever : .dates
            if !p.alwaysReady { harvests = p.allHarvests }
            // A draft's date is today when none was said, so only a later one counts indoors.
            if p.alwaysReady { indoorHarvest = .whenever }
            else if (p.nextHarvest?.daysUntilReady ?? 0) > 0 { indoorHarvest = .dates }
        }
        if isNew {
            starterCare = [.new(.water, plantId: plantId)]
            if side == .indoor { care = starterCare }
        } else {
            originalCare = plantStore.care(for: plantId)
            care = originalCare
        }
        cleanDraft = draftSnapshot
    }

    /// Indoor plants start with a watering reminder; drops it again for an
    /// outdoor one unless it was changed.
    private func sideChanged() {
        let wasClean = cleanDraft == draftSnapshot
        if side == .indoor, care.isEmpty { care = starterCare }
        else if side == .outdoor, care == starterCare { care = [] }
        if wasClean { cleanDraft = draftSnapshot }
    }

    private func save() {
        if side == .indoor { saveIndoor() } else { saveOutdoor() }
        plantStore.saveCare(care, replacing: originalCare, householdId: householdId)
        if isNew { shownSide = side }
        dismiss()
    }

    private func optional(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var startDate: Date? { tracksDate ? Calendar.current.startOfDay(for: startedAt) : nil }

    private var savedHarvests: [PlantHarvest] {
        guard harvestMode == .dates else { return [] }
        return harvests.map { harvest in
            var normalized = harvest
            normalized.expectedDate = Calendar.current.startOfDay(for: harvest.expectedDate)
            return normalized
        }
    }

    private func saveIndoor() {
        // The stored copy, so photos added on another phone meanwhile stay.
        var target = plantStore.plant(plantId) ?? housePlant ?? HousePlantDoc(id: plantId, name: "")
        target.name = trimmedName
        target.room = optional(room)
        target.light = optional(light)
        target.pot = optional(pot)
        target.notes = optional(notes)
        target.acquiredAt = startDate
        target.photoReminder = photoReminder
        target.isAlwaysReady = harvestMode == .whenever
        target.harvests = savedHarvests
        if isNew { target.photos = photos.commit()?.map { PlantPhoto(id: $0, takenAt: .now) } }
        plantStore.save(target, householdId: householdId)
    }

    private func saveOutdoor() {
        var target = plant ?? GardenPlantDoc(
            id: plantId, name: "", quantity: nil,
            expectedReadyDate: harvests.first?.expectedDate ?? .now,
            plantedAt: nil, notes: nil,
            isHarvested: false, harvestedAt: nil, createdAt: Date()
        )
        target.name          = trimmedName
        target.quantity      = optional(quantity)
        target.plantedAt     = startDate
        target.notes         = optional(notes)
        target.isAlwaysReady = harvestMode == .whenever
        target.harvests      = savedHarvests
        target.photoIds      = photos.commit()
        // save() syncs the legacy single-harvest fields for older builds.
        gardenStore.save(target, householdId: householdId)
    }
}
