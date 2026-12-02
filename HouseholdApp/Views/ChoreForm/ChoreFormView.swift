// ChoreFormView.swift
import SwiftUI

struct ChoreFormView: View {

    @Environment(\.dismiss)           private var dismiss
    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var categoryStore: CategoryStore
    @EnvironmentObject private var tripStore:     TripStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    let chore: ChoreDoc?
    /// When true and creating a new chore, the Gardening toggle starts on
    /// (used by the Garden tab's "add chore" button).
    var defaultGardening: Bool = false
    /// True when `chore` is a prefilled draft (e.g. from voice entry)
    /// rather than an existing saved chore — affects the title only.
    var isPrefilledDraft: Bool = false

    @State private var title           = ""
    @State private var notes           = ""
    @State private var selectedMembers: Set<Int> = []
    @State private var dueDateType     = DueDateType.none
    @State private var dueDate         = Date()
    @State private var repeatInt       = RepeatInterval.none
    @State private var selectedCatId: String? = nil
    @State private var tripId: String?        = nil
    @State private var hasDueTime  = false
    @State private var customRepeat = CustomRepeatRule()
    @State private var isGardening = false

    @State private var showingAddCategory = false
    @State private var categoryToEdit: CategoryDoc? = nil

    private var isValid: Bool { !title.trimmingCharacters(in: .whitespaces).isEmpty }
    private var householdId: String { householdCtrl.household?.id ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Chore name", text: $title)
                }

                Section("Who") {
                    ForEach(Array(appSettings.members.indices), id: \.self) { idx in
                        Toggle(appSettings.memberName(at: idx), isOn: Binding(
                            get: { isMemberIncluded(idx) },
                            set: { _ in toggleMember(idx) }
                        ))
                        .tint(appSettings.memberColor(at: idx))
                    }
                    if !selectedMembers.isEmpty {
                        Button("Select All") { selectedMembers = [] }
                    }
                }

                Section("Category") {
                    Picker("Category", selection: $selectedCatId) {
                        Text("None").tag(nil as String?)
                        ForEach(categoryStore.categories) { cat in
                            AppIconLabel(title: cat.nameSafe, icon: cat.iconNameSafe).tag(cat.id as String?)
                        }
                    }
                    Button { showingAddCategory = true } label: {
                        Label("Add New Category...", systemImage: "plus.circle").font(.subheadline)
                    }
                    if let cid = selectedCatId, let cat = categoryStore.categories.first(where: { $0.id == cid }) {
                        Button { categoryToEdit = cat } label: {
                            Label("Edit \"\(cat.nameSafe)\"", systemImage: "pencil").font(.subheadline)
                        }
                    }
                }

                Section("Due") {
                    Picker("Due date", selection: $dueDateType) {
                        ForEach(DueDateType.allCases) { type in
                            Label(type.label, systemImage: type.systemImage).tag(type)
                        }
                    }
                    if dueDateType == .specificDate {
                        DatePicker("Date", selection: $dueDate, displayedComponents: .date)
                        Toggle("At a specific time", isOn: $hasDueTime)
                        if hasDueTime {
                            DatePicker("Time", selection: $dueDate, displayedComponents: .hourAndMinute)
                        }
                    } else if dueDateType == .week {
                        DatePicker("Week of", selection: $dueDate, displayedComponents: .date)
                    } else if dueDateType == .month {
                        DatePicker("Month", selection: $dueDate, displayedComponents: .date)
                        Text(dueDate.formatted(.dateTime.month(.wide).year()))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section {
                    Picker("Repeats", selection: $repeatInt) {
                        ForEach(RepeatInterval.presets) { interval in
                            Text(interval.label).tag(interval)
                        }
                        Divider()
                        Text("Every N days/weeks/months…").tag(RepeatInterval.customEvery)
                        Text("Ordinal weekday (e.g. third Tuesday)").tag(RepeatInterval.customWeekday)
                    }

                    if repeatInt == .customEvery {
                        Stepper(value: $customRepeat.interval, in: 1...99) {
                            Text("Every \(customRepeat.interval) \(customRepeat.unit.label(count: customRepeat.interval))")
                        }
                        Picker("Unit", selection: $customRepeat.unit) {
                            ForEach(RepeatUnit.allCases) { unit in
                                Text(unit.label(count: 2).capitalized).tag(unit)
                            }
                        }
                    }

                    if repeatInt == .customWeekday {
                        Picker("Which", selection: $customRepeat.ordinal) {
                            ForEach(WeekdayOrdinal.allCases) { ord in
                                Text(ord.label).tag(ord)
                            }
                        }
                        Picker("Weekday", selection: $customRepeat.weekday) {
                            ForEach(1...7, id: \.self) { day in
                                Text(Calendar.current.weekdaySymbols[day - 1]).tag(day)
                            }
                        }
                        Stepper(value: $customRepeat.monthInterval, in: 1...24) {
                            Text(customRepeat.monthInterval == 1
                                 ? "Every month"
                                 : "Every \(customRepeat.monthInterval) months")
                        }
                    }
                } header: {
                    Text("Repeat")
                } footer: {
                    if repeatInt.isCustom {
                        Text("Repeats: \(customRepeat.label(for: repeatInt)). After you complete it, the next due date is calculated from this rule.")
                    }
                }

                if !tripStore.activeTrips.isEmpty {
                    Section {
                        Picker("Trip / event", selection: $tripId) {
                            Text("None").tag(nil as String?)
                            ForEach(tripStore.activeTrips) { trip in
                                Text("\(trip.nameSafe) (\(trip.dateRangeLabel))").tag(trip.id as String?)
                            }
                        }
                    } header: {
                        Text("Trip")
                    } footer: {
                        if tripId != nil {
                            Text("This chore appears on the trip's packing screen, e.g. \"turn off water heater before leaving\".")
                        }
                    }
                }

                Section {
                    Toggle(isOn: $isGardening) {
                        Label("Gardening chore", systemImage: "leaf.fill")
                    }
                    .tint(.green)
                } footer: {
                    Text("Gardening chores also appear in the Garden tab.")
                }

                Section("Notes (optional)") {
                    TextEditor(text: $notes).frame(minHeight: 80).accessibilityLabel("Notes")
                }
            }
            .navigationTitle(chore == nil || isPrefilledDraft ? "New Chore" : "Edit Chore")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!isValid).fontWeight(.semibold)
                }
            }
            .onAppear(perform: populate)
            .sheet(isPresented: $showingAddCategory) {
                CategoryFormView(category: nil)
            }
            .sheet(item: $categoryToEdit) { cat in
                CategoryFormView(category: cat) { selectedCatId = nil }
            }
        }
    }

    private func isMemberIncluded(_ idx: Int) -> Bool {
        selectedMembers.isEmpty || selectedMembers.contains(idx)
    }

    private func toggleMember(_ idx: Int) {
        if selectedMembers.isEmpty {
            guard appSettings.members.count > 1 else { return }
            selectedMembers = Set(appSettings.members.indices.filter { $0 != idx })
        } else if selectedMembers.contains(idx) {
            var updated = selectedMembers; updated.remove(idx)
            if !updated.isEmpty { selectedMembers = updated }
        } else {
            var updated = selectedMembers; updated.insert(idx)
            selectedMembers = updated.count == appSettings.members.count ? [] : updated
        }
    }

    private func populate() {
        guard let c = chore else {
            isGardening = defaultGardening
            return
        }
        title          = c.title
        notes          = c.notes ?? ""
        selectedMembers = Set(c.assignedToMembers)
        dueDateType    = c.dueDateTypeEnum
        dueDate        = c.dueDate ?? Date()
        repeatInt      = c.repeatIntervalEnum
        selectedCatId  = c.categoryId
        tripId         = c.tripId
        hasDueTime     = c.hasDueTime ?? false
        if let rule = c.customRepeat { customRepeat = rule }
        isGardening    = c.isGardening ?? false
    }

    private func save() {
        var target = chore ?? ChoreDoc(
            id: UUID().uuidString, title: "", notes: nil, assignedToMembers: [],
            dueDateType: 3, dueDate: nil, repeatInterval: 0,
            isCompleted: false, completedAt: nil, completedByMembers: [],
            categoryId: nil, sortOrder: 0, createdAt: Date()
        )
        target.title              = title.trimmingCharacters(in: .whitespaces)
        target.notes              = notes.isEmpty ? nil : notes
        target.assignedToMembers  = selectedMembers.sorted()
        target.dueDateTypeEnum    = dueDateType
        // Without an explicit time, normalize to start of day so ordering
        // and the 9am notification default stay predictable.
        let timed = dueDateType == .specificDate && hasDueTime
        target.dueDate            = dueDateType == .none ? nil
                                    : (timed ? dueDate : Calendar.current.startOfDay(for: dueDate))
        target.hasDueTime         = timed
        target.repeatIntervalEnum = repeatInt
        target.customRepeat       = repeatInt.isCustom ? customRepeat : nil
        target.categoryId         = selectedCatId
        target.tripId             = tripId
        target.isGardening        = isGardening
        choreStore.save(target, householdId: householdId)
        dismiss()
    }
}
