// PlantFormView.swift
// Add or edit a plant. The form is the same indoors and out; a new plant picks
// its side at the top, which only changes a few words and what's filled in to
// start with. Harvests are optional: dated, each with an optional amount ("2
// zucchinis") that the shopping-list hint shows, or ready whenever you pick.
// The side can't change once saved: the two kinds are separate collections.

import SwiftUI

private enum HarvestMode: String {
    case none, dates, whenever
}

struct PlantFormView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    /// The plant to edit, or a draft to start from.
    private let plant: (any PlantDoc)?
    private let isNew: Bool

    /// The side shown in the Plants tab; follows a plant just added.
    @AppStorage(PlantSide.storageKey) private var shownSide = PlantSide.outdoor

    @State private var side: PlantSide
    @State private var loaded = false
    /// The fields as loaded, to tell an edited form from an untouched one.
    @State private var cleanDraft: String?
    @State private var newId = UUID().uuidString

    @State private var name = ""
    @State private var quantity = ""
    @State private var room = ""
    @State private var light = ""
    @State private var pot = ""
    @State private var notes = ""
    @State private var tracksDate = false
    @State private var startedAt = Calendar.current.startOfDay(for: .now)
    @State private var harvestMode = HarvestMode.none
    @State private var harvests = [PlantHarvest(expectedDate: Calendar.current.startOfDay(for: .now))]
    /// nil until chosen: on for a new indoor plant, off outdoors.
    @State private var photoReminder: Bool?
    @State private var care: [PlantCareDoc] = []
    @State private var originalCare: [PlantCareDoc] = []
    /// The watering job a new indoor plant starts with.
    @State private var starterCare: [PlantCareDoc] = []
    @StateObject private var photos = PhotoDraft()

    /// A new plant, on the given side.
    init(newOn side: PlantSide) {
        plant = nil; isNew = true
        _side = State(initialValue: side)
    }
    /// A new plant handed over already filled in (voice entry).
    init(draft: any PlantDoc, side: PlantSide) {
        plant = draft; isNew = true
        _side = State(initialValue: side)
    }
    init(editing plant: any PlantDoc) {
        self.plant = plant; isNew = false
        _side = State(initialValue: plant.side)
    }

    private var plantId: String { plant?.id ?? newId }
    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var stores: PlantStores { PlantStores(indoor: plantStore, outdoor: gardenStore, householdId: householdId) }
    private var remindsPhoto: Bool { photoReminder ?? (isNew && side == .indoor) }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var isValid: Bool { !trimmedName.isEmpty && (harvestMode != .dates || !harvests.isEmpty) }
    private var draftSnapshot: String {
        String(describing: [name, quantity, room, light, pot, notes, tracksDate, startedAt, harvestMode, harvests,
                            photoReminder as Any, care, photos.ids] as [Any])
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
                    }
                }

                Section {
                    TextField(side == .indoor ? "Name, e.g. \"Monstera\"" : "Name, e.g. \"Zucchini\"", text: $name)
                    roomField
                    TextField("How many (optional), e.g. \"3 plants\"", text: $quantity)
                } footer: {
                    if harvestMode != .none {
                        Text("Use the same name you'd put on the grocery list (e.g. \"Basil\") so the shopping hint can match it.")
                    }
                }

                PlantCareEditor(plantId: plantId, care: $care)
                harvestSection
                // Later photos go in the plant's timeline, with their dates.
                if isNew { PhotoSection(draft: photos) }
                Section {
                    Toggle("Monthly photo reminder", isOn: Binding(get: { remindsPhoto }, set: { photoReminder = $0 }))
                } footer: {
                    Text("A month after the last photo, so you can see how it's growing. Keeps up to \(PlantPhoto.limit) photos.")
                }
                detailsSection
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
        let used = stores.rooms(on: side)
        return HStack {
            TextField(side == .indoor ? "Room (optional)" : "Spot (optional), e.g. \"Raised bed\"", text: $room)
            if !used.isEmpty {
                Menu {
                    ForEach(used, id: \.self) { option in Button(option) { room = option } }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .frame(width: 44, height: 32).contentShape(Rectangle())
                }
                .accessibilityLabel(side == .indoor ? "Choose a room" : "Choose a spot")
            }
        }
    }

    private var harvestSection: some View {
        Section {
            Picker("Harvest", selection: $harvestMode) {
                Text("None").tag(HarvestMode.none)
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
                Text("Optional. For anything you pick, choose when it's ready and the shopping list will tell you.")
            case .whenever:
                Text("For herbs and cut-and-come-again greens: no dates. It shows as \"Ready whenever\", and the shopping hint always applies.")
            case .dates:
                Text("Plants can produce more than once: add a row per expected batch. \"How much\" shows on the shopping hint, e.g. \"2 zucchinis ready now\". Swipe a row to remove it.")
            }
        }
    }

    private var detailsSection: some View {
        Section("Details (optional)") {
            Picker("Light", selection: $light) {
                Text("Not set").tag("")
                ForEach(PlantLight.allCases) { Text($0.label).tag($0.rawValue) }
            }
            TextField("Pot, e.g. \"6 inch terracotta\"", text: $pot)
            Toggle("Track when you planted or got it", isOn: $tracksDate)
            if tracksDate {
                DatePicker("Planted or got it", selection: $startedAt, in: ...Date(), displayedComponents: .date)
            }
            TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...10)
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
            // "Harvested" swipe in the list, available while editing.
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
        photos.start(ids: nil, householdId: householdId)
        if let plant {
            name = plant.name
            quantity = plant.quantity ?? ""
            room = plant.room ?? ""
            light = plant.light ?? ""
            pot = plant.pot ?? ""
            notes = plant.notes ?? ""
            tracksDate = plant.startedAt != nil
            startedAt = plant.startedAt ?? startedAt
            photoReminder = plant.photoReminder
            harvestMode = plant.alwaysReady ? .whenever : plant.allHarvests.isEmpty ? .none : .dates
            if harvestMode == .dates { harvests = plant.allHarvests }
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
        // The stored copy, so photos added on another phone meanwhile stay.
        // A draft is a new plant, and may be for the other side than it says.
        let existing = isNew ? nil : stores.plant(plantId) ?? plant
        var target: any PlantDoc = existing ?? (side == .indoor
            ? HousePlantDoc(id: plantId, name: "")
            : GardenPlantDoc(id: plantId, name: "", quantity: nil, expectedReadyDate: .now, plantedAt: nil, notes: nil,
                             isHarvested: false, harvestedAt: nil, createdAt: Date()))
        target.name = trimmedName
        target.quantity = optional(quantity)
        target.room = optional(room)
        target.light = optional(light)
        target.pot = optional(pot)
        target.notes = optional(notes)
        target.startedAt = tracksDate ? Calendar.current.startOfDay(for: startedAt) : nil
        target.photoReminder = remindsPhoto
        target.isAlwaysReady = harvestMode == .whenever
        target.harvests = savedHarvests
        if isNew { target.plantPhotos = (photos.commit() ?? []).map { PlantPhoto(id: $0, takenAt: .now) } }
        stores.save(target)
        plantStore.saveCare(care, replacing: originalCare, householdId: householdId)
        if isNew { shownSide = side }
        dismiss()
    }

    private func optional(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var savedHarvests: [PlantHarvest] {
        guard harvestMode == .dates else { return [] }
        return harvests.map { harvest in
            var normalized = harvest
            normalized.expectedDate = Calendar.current.startOfDay(for: harvest.expectedDate)
            return normalized
        }
    }
}
