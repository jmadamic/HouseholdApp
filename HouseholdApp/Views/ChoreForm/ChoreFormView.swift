// ChoreFormView.swift
import SwiftUI

struct ChoreFormView: View {

    @Environment(\.dismiss)           private var dismiss
    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var categoryStore: CategoryStore
    @EnvironmentObject private var tripStore:     TripStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var upkeepStore:   UpkeepStore

    let chore: ChoreDoc?
    /// When true and creating a new chore, the Gardening toggle starts on
    /// (used by the Plants tab's "add chore" button).
    var defaultGardening: Bool = false
    /// True when `chore` is a prefilled draft (e.g. from voice entry)
    /// rather than an existing saved chore — affects the title only.
    var isPrefilledDraft: Bool = false

    /// The fields as loaded, to tell an edited form from an untouched one.
    @State private var cleanDraft: String? = nil
    private var draftSnapshot: String { String(describing: [title, notes, selectedMembers.sorted(), dueDateType, dueDate, repeatInt, selectedCatId, tripId, hasDueTime, customRepeat, isGardening, byDistance, everyDistance, dueDistance, supplies, newSupply, showInChores] as [Any?]) }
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

    // Upkeep
    @State private var upkeepItemId: String? = nil
    @State private var byDistance    = false
    @State private var everyDistance = ""
    @State private var dueDistance   = ""
    @State private var supplies: [String] = []
    @State private var newSupply     = ""
    @State private var showInChores  = true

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

                if !upkeepStore.activeItems.isEmpty || upkeepItemId != nil { upkeepSections }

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
                    Text("Gardening chores also appear in the Plants tab, under Outdoor.")
                }

                Section("Notes (optional)") {
                    TextEditor(text: $notes).frame(minHeight: 80).accessibilityLabel("Notes")
                }
            }
            .navigationTitle((chore == nil || isPrefilledDraft ? "New " : "Edit ") + (upkeepItemId == nil ? "Chore" : "Task"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(!isValid).fontWeight(.semibold)
                }
            }
            .onAppear {
                populate()
                if cleanDraft == nil { cleanDraft = draftSnapshot }
            }
            // Once edited, a stray swipe can't throw the form away; Cancel still can.
            .interactiveDismissDisabled(cleanDraft != nil && cleanDraft != draftSnapshot)
            .sheet(isPresented: $showingAddCategory) {
                CategoryFormView(category: nil)
            }
            .sheet(item: $categoryToEdit) { cat in
                CategoryFormView(category: cat) { selectedCatId = nil }
            }
        }
    }

    // ── Upkeep ────────────────────────────────────────────────────────────────

    private var upkeepItem: UpkeepItemDoc? { upkeepStore.item(upkeepItemId) }

    @ViewBuilder
    private var upkeepSections: some View {
        Section {
            Picker("For", selection: $upkeepItemId) {
                Text("None").tag(nil as String?)
                ForEach(upkeepStore.activeItems) { item in
                    Label(item.name, systemImage: item.kindEnum.icon).tag(item.id as String?)
                }
            }
            if upkeepItemId != nil {
                Toggle("Show in Chores", isOn: $showInChores)
            }
        } header: {
            Text("Upkeep")
        } footer: {
            if upkeepItemId != nil {
                Text("Finishing this adds it to the service history.")
            }
        }

        if let item = upkeepItem, item.tracksDistance {
            Section {
                Toggle("Also by distance", isOn: $byDistance)
                if byDistance {
                    distanceField("Every", text: $everyDistance, unit: item.unit)
                    distanceField("Next due at", text: $dueDistance, unit: item.unit)
                }
            } header: {
                Text("Distance")
            } footer: {
                if byDistance { Text(distanceFooter(item)) }
            }
            .onChange(of: everyDistance) { old, new in fillDueDistance(item, old: old, new: new) }
        }

        if upkeepItemId != nil {
            Section {
                ForEach(Array(supplies.enumerated()), id: \.offset) { index, supply in
                    HStack {
                        Text(supply)
                        Spacer()
                        Button { supplies.remove(at: index) } label: {
                            Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(supply)")
                    }
                }
                HStack {
                    TextField("Add a part or supply", text: $newSupply)
                        .onSubmit(addSupply)
                        .submitLabel(.done)
                    if newSupply.nilIfBlank != nil {
                        Button("Add", action: addSupply).buttonStyle(.borderless)
                    }
                }
            } header: {
                Text("Parts & supplies")
            } footer: {
                Text("Include the part number or type, like \"Oil filter PF64\". One tap in Upkeep puts these on the shopping list.")
            }
        }
    }

    private func distanceField(_ label: String, text: Binding<String>, unit: DistanceUnit) -> some View {
        LabeledContent(label) {
            HStack(spacing: 4) {
                TextField(label, text: text)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .accessibilityLabel(unit.label)   // after the row's own title
                Text(unit.rawValue).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }

    private func distanceFooter(_ item: UpkeepItemDoc) -> String {
        guard let due = dueDistance.digitsValue else {
            return "Due at whichever comes first, the date or the distance. Enter where the odometer will be when it's next due."
        }
        guard let date = UpkeepSchedule.date(reaching: due, readings: item.readings, unit: item.unit) else {
            return "Add an odometer reading to \(item.name) to get a reminder for this."
        }
        let month = Int((UpkeepSchedule.perDay(item.readings, unit: item.unit) * 30.4 / 10).rounded()) * 10
        return "Probably around \(date.formatted(date: .abbreviated, time: .omitted)), at about \(item.unit.format(month)) a month. Due at whichever comes first, the date or the distance."
    }

    /// Fills "Next due at" from the odometer while it's empty or still what
    /// this filled in.
    private func fillDueDistance(_ item: UpkeepItemDoc, old: String, new: String) {
        guard let now = UpkeepSchedule.estimate(on: .now, readings: item.readings, unit: item.unit),
              let every = new.digitsValue else { return }
        let filled = old.digitsValue.map { now + $0 }
        if dueDistance.isEmpty || dueDistance.digitsValue == filled { dueDistance = String(now + every) }
    }

    private func addSupply() {
        guard let supply = newSupply.nilIfBlank else { return }
        supplies.append(supply)
        newSupply = ""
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
        upkeepItemId   = c.upkeepItemId
        byDistance     = c.everyDistance != nil || c.dueDistance != nil
        everyDistance  = c.everyDistance.map(String.init) ?? ""
        dueDistance    = c.dueDistance.map(String.init) ?? ""
        supplies       = c.supplies ?? []
        showInChores   = c.hiddenFromChores != true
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

        addSupply()   // typed but not added yet
        let item = upkeepItem
        let distance = item?.tracksDistance == true && byDistance
        target.upkeepItemId       = upkeepItemId
        target.everyDistance      = distance ? everyDistance.digitsValue.flatMap { $0 > 0 ? $0 : nil } : nil
        target.dueDistance        = distance ? dueDistance.digitsValue : nil
        target.supplies           = upkeepItemId == nil || supplies.isEmpty ? nil : supplies
        target.hiddenFromChores   = upkeepItemId != nil && !showInChores ? true : nil
        target = UpkeepSchedule.withDistanceDate(target, readings: item?.readings ?? [], unit: item?.unit ?? .km)
        choreStore.save(target, householdId: householdId)
        dismiss()
    }
}
