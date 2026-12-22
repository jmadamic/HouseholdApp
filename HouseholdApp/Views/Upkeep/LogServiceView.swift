// LogServiceView.swift
// Adds or edits a service record. Opened on its own, from a record, or by
// checking off an upkeep task anywhere (TabRouter.taskToLog): then Save also
// finishes the task and sets the next one. Only the title is required, so a
// quick job is two taps. OdometerView, for a reading by itself, is below.

import SwiftUI

struct LogServiceView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var upkeepStore:   UpkeepStore
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    let itemId: String
    var chore: ChoreDoc? = nil
    var record: ServiceRecordDoc? = nil

    /// The fields as loaded, to tell an edited form from an untouched one.
    @State private var cleanDraft: String? = nil
    private var draftSnapshot: String { String(describing: [title, date, cost, odometer, doneBy, notes] as [Any?]) }
    @State private var title    = ""
    @State private var date     = Date()
    @State private var cost     = ""
    @State private var odometer = ""
    @State private var doneBy   = ""
    @State private var notes    = ""
    @State private var existing: ServiceRecordDoc? = nil
    @State private var loaded = false
    @StateObject private var photos = PhotoDraft()

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var item: UpkeepItemDoc? { upkeepStore.item(itemId) }
    private var isValid: Bool { title.nilIfBlank != nil }

    /// Household members, then shops used before.
    private var doneBySuggestions: [String] {
        var seen = Set<String>()
        return (appSettings.members + upkeepStore.records.compactMap(\.doneBy)).filter { seen.insert($0).inserted }
            .prefix(12).map { $0 }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What was done", text: $title)
                    DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date)
                    if let item, item.tracksDistance {
                        LabeledContent("Odometer") {
                            HStack(spacing: 4) {
                                TextField(odometerHint(item), text: $odometer)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .accessibilityLabel(item.unit.label)   // after the row's own title
                                Text(item.unit.rawValue).foregroundStyle(.secondary).accessibilityHidden(true)
                            }
                        }
                    }
                    LabeledContent("Cost") {
                        TextField("Optional", text: $cost)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel(Money.code)
                    }
                    HStack {
                        Text("Done by").accessibilityHidden(true)
                        TextField("You or a shop", text: $doneBy)
                            .multilineTextAlignment(.trailing)
                            .accessibilityLabel("Done by")
                        Menu {
                            ForEach(doneBySuggestions, id: \.self) { name in Button(name) { doneBy = name } }
                        } label: {
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.footnote)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Choose who did it")
                    }
                } footer: {
                    if let warning = odometerWarning { Text(warning) } else if let nextLabel { Text(nextLabel) }
                }

                PhotoSection(draft: photos, footer: "Snap the receipt so it's here when you need it.")

                Section("Notes (optional)") {
                    TextEditor(text: $notes).frame(minHeight: 80)
                        .accessibilityLabel("Notes")
                        .accessibilityHint("Oil type, part numbers, which tires are on which rims")
                }
            }
            .navigationTitle(existing != nil ? "Edit Record" : item?.name ?? "Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!isValid || photos.isUploading).fontWeight(.semibold)
                }
            }
            .onAppear {
                populate()
                if cleanDraft == nil { cleanDraft = draftSnapshot }
            }
            // Once edited, a stray swipe can't throw the form away; Cancel still can.
            .interactiveDismissDisabled(cleanDraft != nil && cleanDraft != draftSnapshot)
        }
    }

    private func odometerHint(_ item: UpkeepItemDoc) -> String {
        UpkeepSchedule.estimate(on: date, readings: item.readings, unit: item.unit)
            .map { "about \($0.formatted())" } ?? "Optional"
    }

    /// A reading lower than an earlier day's is usually a typo.
    private var odometerWarning: String? {
        guard let item, let value = odometer.digitsValue else { return nil }
        let cal = Calendar.current
        let before = item.readings.last { $0.date < cal.startOfDay(for: date) }
        if let before, value < before.value {
            return "That's lower than \(item.unit.format(before.value)) on \(before.date.formatted(date: .abbreviated, time: .omitted)). Check it's right."
        }
        return nil
    }

    /// What saving does to the task.
    private var nextLabel: String? {
        guard let chore, let item else { return nil }
        guard chore.isRepeating else { return "Saving marks the task done." }
        let next = UpkeepSchedule.advanced(chore, doneOn: date, odometer: odometer.digitsValue,
                                           readings: readingsAfterSave(item), unit: item.unit)
        var parts: [String] = []
        if let due = next.dueDate { parts.append(due.formatted(date: .abbreviated, time: .omitted)) }
        if let at = next.dueDistance { parts.append(item.unit.format(at)) }
        return parts.isEmpty ? nil
            : "Next one: \(parts.joined(separator: " or "))\(parts.count > 1 ? ", whichever comes first" : "")."
    }

    private func readingsAfterSave(_ item: UpkeepItemDoc) -> [OdometerReading] {
        guard let value = odometer.digitsValue else { return item.readings }
        return UpkeepSchedule.adding(OdometerReading(date: date, value: value), to: item.readings)
    }

    private func populate() {
        guard !loaded else { return }
        loaded = true
        // A one-off task that was un-done and is being finished again: edit
        // the record it already made rather than adding a second.
        existing = record ?? chore.flatMap { c in
            c.isRepeating ? nil : upkeepStore.records.first { $0.choreId == c.id }
        }
        if let r = existing {
            title = r.title; date = r.date; cost = Money.editable(r.cost)
            odometer = r.odometer.map(String.init) ?? ""
            doneBy = r.doneBy ?? ""; notes = r.notes ?? ""
        } else {
            title = chore?.titleSafe ?? ""
            if appSettings.hasChosenMember { doneBy = appSettings.memberName(at: appSettings.myMemberIndex) }
        }
        photos.start(ids: existing?.photoIds, householdId: householdId)
    }

    private func save() {
        var target = existing ?? ServiceRecordDoc(id: UUID().uuidString, itemId: itemId, title: "",
                                                  date: date, createdAt: Date())
        target.title    = title.trimmingCharacters(in: .whitespacesAndNewlines)
        target.date     = date
        target.cost     = Money.parse(cost)
        target.odometer = item?.tracksDistance == true ? odometer.digitsValue : target.odometer
        target.doneBy   = doneBy.nilIfBlank
        target.notes    = notes.nilIfBlank
        target.choreId  = chore?.id ?? target.choreId
        target.photoIds = photos.commit()
        upkeepStore.log(target, replacing: existing, completing: chore,
                        byMemberIndex: appSettings.myMemberIndex, chores: choreStore, householdId: householdId)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}

// ── Odometer ──────────────────────────────────────────────────────────────────

struct OdometerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var upkeepStore:   UpkeepStore
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    let itemId: String
    @State private var value = ""
    @FocusState private var focused: Bool

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var item: UpkeepItemDoc? { upkeepStore.item(itemId) }

    var body: some View {
        NavigationStack {
            Form {
                if let item {
                    Section {
                        HStack(spacing: 4) {
                            TextField("Odometer today", text: $value)
                                .keyboardType(.numberPad)
                                .font(.title2)
                                .focused($focused)
                                .accessibilityLabel("Odometer today, \(item.unit.label)")
                            Text(item.unit.rawValue).foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                    } footer: {
                        Text(footer(item))
                    }
                    if !item.readings.isEmpty {
                        Section("Readings") {
                            ForEach(item.readings.reversed(), id: \.self) { reading in
                                LabeledContent(reading.date.formatted(date: .abbreviated, time: .omitted),
                                               value: item.unit.format(reading.value))
                                    .swipeActions {
                                        Button(role: .destructive) {
                                            upkeepStore.setReadings(item.readings.filter { $0 != reading }, for: item,
                                                                    chores: choreStore, householdId: householdId)
                                        } label: { Label("Delete", systemImage: "trash") }
                                    }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Odometer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(value.digitsValue == nil).fontWeight(.semibold)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func footer(_ item: UpkeepItemDoc) -> String {
        if let typed = value.digitsValue, let last = item.readings.last, typed < last.value {
            return "That's lower than the last reading, \(item.unit.format(last.value)). Check it's right."
        }
        if UpkeepSchedule.isLearned(item.readings, unit: item.unit) {
            let month = Int((UpkeepSchedule.perDay(item.readings, unit: item.unit) * 30.4 / 10).rounded()) * 10
            return "Usually about \(item.unit.format(month)) a month. Between readings the app estimates, so once a month is enough."
        }
        return "Between readings the app estimates. After two readings a couple of weeks apart it knows how much you drive."
    }

    private func save() {
        guard let item, let reading = value.digitsValue else { return }
        upkeepStore.setReadings(UpkeepSchedule.adding(OdometerReading(date: Date(), value: reading), to: item.readings),
                                for: item, chores: choreStore, householdId: householdId)
        dismiss()
    }
}
