// PlantCareViews.swift
// The pieces shared by every place plant care shows up (Garden, a plant's own
// screen, Chores): a job row, checking off and snoozing with Undo, and the
// editor used by the indoor and garden plant forms.

import SwiftUI

// MARK: - Jobs with their plant

/// A care job and the plant it's for. Jobs for deleted plants, and for garden
/// plants done for the season, are left out.
struct PlantCareEntry: Identifiable {
    let care: PlantCareDoc
    let plantName: String
    let isIndoor: Bool
    var id: String { care.id }

    static func all(_ care: [PlantCareDoc], indoor: [HousePlantDoc], garden: [GardenPlantDoc]) -> [PlantCareEntry] {
        let indoorNames = Dictionary(indoor.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let gardenNames = Dictionary(garden.filter { !$0.isFullyHarvested }.map { ($0.id, $0.nameSafe) },
                                     uniquingKeysWith: { a, _ in a })
        return care.compactMap { job in
            if let name = indoorNames[job.plantId] { return PlantCareEntry(care: job, plantName: name, isIndoor: true) }
            if let name = gardenNames[job.plantId] { return PlantCareEntry(care: job, plantName: name, isIndoor: false) }
            return nil
        }
    }
}

// MARK: - Actions

extension HousePlantStore {
    static let snoozeDays = 2

    func complete(_ jobs: [PlantCareDoc], message: String, undoCenter: UndoCenter, householdId: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        for job in jobs { markDone(job, householdId: householdId) }
        undoCenter.show(message, icon: "checkmark.circle", undo: { [self] in
            for job in jobs { restoreDates(job, householdId: householdId) }
        })
    }

    func complete(_ job: PlantCareDoc, plantName: String, undoCenter: UndoCenter, householdId: String) {
        complete([job], message: "\(plantName): \(job.label) done", undoCenter: undoCenter, householdId: householdId)
    }

    func snooze(_ job: PlantCareDoc, plantName: String, undoCenter: UndoCenter, householdId: String) {
        snooze(job, days: Self.snoozeDays, householdId: householdId)
        undoCenter.show("\(plantName): asking again in \(Self.snoozeDays) days", icon: "clock.arrow.circlepath", undo: { [self] in
            restoreDates(job, householdId: householdId)
        })
    }
}

// MARK: - Row

struct PlantCareRow: View {
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter

    let care: PlantCareDoc
    let plantName: String
    /// False on the plant's own screen, where the name is the title.
    var showsPlant = true
    let onTap: () -> Void

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var isOverdue: Bool { PlantCareSchedule.daysLeft(care.nextDue) < 0 }
    private var title: String { showsPlant ? "\(care.labelBeforePlant) \(plantName)" : care.label }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: complete) {
                Image(systemName: "circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                TagRow {
                    Label(PlantCareSchedule.dueLabel(care.nextDue), systemImage: care.kindEnum.icon)
                        .tagPill(isOverdue ? .red : care.kindEnum.color)
                    Label(PlantCareSchedule.repeatLabel(care), systemImage: "repeat")
                        .labelStyle(.tag).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(isOverdue ? "" : "due ")\(PlantCareSchedule.dueLabel(care.nextDue)), \(PlantCareSchedule.repeatLabel(care))")
        .rowTap(onTap)
        .swipeActions(edge: .leading) {
            Button(action: complete) { Label("Done", systemImage: "checkmark") }.tint(.green)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(action: snooze) { Label("Not Yet", systemImage: "clock.arrow.circlepath") }.tint(.orange)
        }
        .accessibilityActions {
            Button("Done", action: complete)
            Button("Not yet, ask again in \(HousePlantStore.snoozeDays) days", action: snooze)
        }
    }

    private func complete() {
        plantStore.complete(care, plantName: plantName, undoCenter: undoCenter, householdId: householdId)
    }

    private func snooze() {
        plantStore.snooze(care, plantName: plantName, undoCenter: undoCenter, householdId: householdId)
    }
}

// MARK: - Editor

/// "Care" section for a plant form. Edits a draft list; the form saves it.
struct PlantCareEditor: View {
    let plantId: String
    @Binding var care: [PlantCareDoc]
    @State private var editing: PlantCareDoc?

    /// One of each, except custom jobs.
    private var available: [PlantCareKind] {
        PlantCareKind.allCases.filter { kind in kind == .custom || !care.contains { $0.kindEnum == kind } }
    }

    var body: some View {
        Section {
            ForEach(care) { job in
                HStack(spacing: 12) {
                    Image(systemName: job.kindEnum.icon)
                        .foregroundStyle(job.kindEnum.color)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(job.label)
                        Text("\(PlantCareSchedule.repeatLabel(job)) · next \(PlantCareSchedule.dueLabel(job.nextDue))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(job.label), \(PlantCareSchedule.repeatLabel(job)), next \(PlantCareSchedule.dueLabel(job.nextDue))")
                .rowTap { editing = job }
            }
            .onDelete { care.remove(atOffsets: $0) }

            Menu {
                ForEach(available) { kind in
                    Button { editing = .new(kind, plantId: plantId) } label: { Label(kind.label, systemImage: kind.icon) }
                }
            } label: {
                Label("Add Care", systemImage: "plus.circle")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            // On one row: on the Section it would attach to every row.
            .sheet(item: $editing) { job in
                PlantCareJobForm(job: job, isNew: !care.contains { $0.id == job.id }) { saved in
                    if let index = care.firstIndex(where: { $0.id == saved.id }) { care[index] = saved }
                    else { care.append(saved) }
                } onDelete: {
                    care.removeAll { $0.id == job.id }
                }
            }
        } header: {
            Text("Care")
        } footer: {
            Text("The next date counts from the day it's done.")
        }
    }
}

private struct PlantCareJobForm: View {
    @Environment(\.dismiss) private var dismiss

    @State private var job: PlantCareDoc
    @State private var title: String
    @State private var differsInWinter: Bool
    @State private var winterEvery: Int
    private let original: PlantCareDoc
    private let isNew: Bool
    private let onSave: (PlantCareDoc) -> Void
    private let onDelete: () -> Void

    init(job: PlantCareDoc, isNew: Bool, onSave: @escaping (PlantCareDoc) -> Void, onDelete: @escaping () -> Void) {
        _job = State(initialValue: job)
        _title = State(initialValue: job.title ?? "")
        _differsInWinter = State(initialValue: job.winterEvery != nil)
        _winterEvery = State(initialValue: job.winterEvery ?? min(job.every * 2, 60))
        original = job
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var isValid: Bool {
        job.kindEnum != .custom || !title.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                if job.kindEnum == .custom {
                    Section { TextField("What needs doing? e.g. \"Wipe the leaves\"", text: $title) }
                }

                Section {
                    Stepper("Every \(job.unitEnum.phrase(job.every))", value: $job.every, in: 1...60)
                    Picker("Repeats in", selection: $job.unit) {
                        ForEach(PlantCareUnit.allCases) { Text($0.rawValue.capitalized).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Different in winter", isOn: $differsInWinter)
                    if differsInWinter {
                        Stepper("Every \(job.unitEnum.phrase(winterEvery)) in winter", value: $winterEvery, in: 1...60)
                    }
                } footer: {
                    if differsInWinter { Text("Winter is \(PlantCareSchedule.winterMonths()).") }
                }

                Section {
                    DatePicker("Next due", selection: $job.nextDue, displayedComponents: .date)
                    if let last = job.lastDoneAt {
                        LabeledContent("Last done", value: last.formatted(date: .abbreviated, time: .omitted))
                    }
                }

                Section {
                    Toggle("Also show in Chores", isOn: Binding(
                        get: { job.showInChores == true }, set: { job.showInChores = $0 ? true : nil }))
                } footer: {
                    Text("Shows in the Chores tab during the week before it's due.")
                }

                if !isNew {
                    Section {
                        Button("Remove \(original.label)", role: .destructive) { onDelete(); dismiss() }
                    }
                }
            }
            .navigationTitle(job.kindEnum == .custom ? "Care" : job.kindEnum.label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: save).disabled(!isValid).fontWeight(.semibold)
                }
            }
            .onChange(of: job.every) { _, _ in reschedule() }
            .onChange(of: job.unit) { _, _ in reschedule() }
            .onChange(of: differsInWinter) { _, _ in reschedule() }
            .onChange(of: winterEvery) { _, _ in reschedule() }
        }
    }

    /// A new interval counts from the last time it was done, or from today.
    private func reschedule() {
        job.winterEvery = differsInWinter ? winterEvery : nil
        job.nextDue = PlantCareSchedule.nextDue(job, after: job.lastDoneAt ?? .now)
    }

    private func save() {
        job.winterEvery = differsInWinter ? winterEvery : nil
        job.nextDue = Calendar.current.startOfDay(for: job.nextDue)
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        job.title = job.kindEnum == .custom ? trimmed : nil
        onSave(job)
        dismiss()
    }
}
