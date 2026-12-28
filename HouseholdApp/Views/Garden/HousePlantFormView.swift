// HousePlantFormView.swift
// Add or edit an indoor plant and its care schedule.

import SwiftUI

struct HousePlantFormView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    let plant: HousePlantDoc?
    /// Called with the ID of a plant just added.
    var onAdded: (String) -> Void = { _ in }

    @State private var newId = UUID().uuidString
    @State private var loaded = false
    @State private var cleanDraft: String?
    @State private var name = ""
    @State private var room = ""
    @State private var light = ""
    @State private var pot = ""
    @State private var notes = ""
    @State private var tracksAcquired = false
    @State private var acquiredAt = Calendar.current.startOfDay(for: .now)
    @State private var photoReminder = true
    @State private var care: [PlantCareDoc] = []
    @State private var originalCare: [PlantCareDoc] = []
    @StateObject private var photos = PhotoDraft()

    private var plantId: String { plant?.id ?? newId }
    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var draftSnapshot: String {
        String(describing: [name, room, light, pot, notes, tracksAcquired, acquiredAt, photoReminder, care, photos.ids] as [Any])
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. \"Monstera\"", text: $name)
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

                PlantCareEditor(plantId: plantId, care: $care)

                // Later photos go in the plant's timeline, with their dates.
                if plant == nil { PhotoSection(draft: photos) }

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
                    Toggle("Track when you got it", isOn: $tracksAcquired)
                    if tracksAcquired {
                        DatePicker("Got it", selection: $acquiredAt, in: ...Date(), displayedComponents: .date)
                    }
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...10)
                }
            }
            .navigationTitle(plant == nil ? "New Indoor Plant" : "Edit Plant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(trimmedName.isEmpty || photos.isUploading).fontWeight(.semibold)
                }
            }
            .onAppear(perform: load)
            .interactiveDismissDisabled(cleanDraft != nil && cleanDraft != draftSnapshot)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        photos.start(ids: nil, householdId: householdId)
        if let plant {
            name = plant.name
            room = plant.room ?? ""
            light = plant.light ?? ""
            pot = plant.pot ?? ""
            notes = plant.notes ?? ""
            tracksAcquired = plant.acquiredAt != nil
            acquiredAt = plant.acquiredAt ?? acquiredAt
            photoReminder = plant.photoReminder == true
            originalCare = plantStore.care(for: plant.id)
            care = originalCare
        } else {
            care = [.new(.water, plantId: newId)]
        }
        cleanDraft = draftSnapshot
    }

    private func save() {
        // The stored copy, so photos added on another phone meanwhile stay.
        var target = plantStore.plant(plantId) ?? plant ?? HousePlantDoc(id: newId, name: "")
        func optional(_ text: String) -> String? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        target.name = trimmedName
        target.room = optional(room)
        target.light = optional(light)
        target.pot = optional(pot)
        target.notes = optional(notes)
        target.acquiredAt = tracksAcquired ? Calendar.current.startOfDay(for: acquiredAt) : nil
        target.photoReminder = photoReminder
        if plant == nil { target.photos = photos.commit()?.map { PlantPhoto(id: $0, takenAt: .now) } }
        plantStore.save(target, householdId: householdId)
        plantStore.saveCare(care, replacing: originalCare, householdId: householdId)
        dismiss()
        if plant == nil { onAdded(target.id) }
    }
}
