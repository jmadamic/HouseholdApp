// TripFormView.swift
import SwiftUI

struct TripFormView: View {

    @Environment(\.dismiss)           private var dismiss
    @EnvironmentObject private var tripStore:     TripStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    let trip: TripDoc?

    /// The fields as loaded, to tell an edited form from an untouched one.
    @State private var cleanDraft: String? = nil
    private var draftSnapshot: String { String(describing: [name, startDate, endDate, notes, customReminders, reminderDays.sorted(), reminderTime] as [Any?]) }
    @State private var name      = ""
    @State private var startDate = Calendar.current.startOfDay(for: .now)
    @State private var endDate   = Calendar.current.startOfDay(for: .now)
    @State private var notes     = ""
    @State private var customReminders = false
    @State private var reminderDays: Set<Int> = [0, 1]
    @State private var reminderTime = TripFormView.time(fromMinutes: 9 * 60)

    // This phone's trip reminder settings, to describe the default.
    @AppStorage(NotifCategory.trips.onKey)    private var tripsOn = true
    @AppStorage(NotifCategory.trips.dayOfKey) private var tripsDayOf = true
    @AppStorage(NotifCategory.trips.aheadKey) private var tripsAhead = 0
    @AppStorage(NotifCategory.timeKey)        private var timeMinutes = 9 * 60

    private var isValid: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty }
    private var householdId: String { householdCtrl.household?.id ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Trip or event name", text: $name)
                } footer: {
                    Text("e.g. \"Cottage weekend\", \"Camping\", \"Family reunion\"")
                }

                Section("Dates") {
                    DatePicker("Starts", selection: $startDate, displayedComponents: .date)
                    DatePicker("Ends", selection: $endDate, in: startDate..., displayedComponents: .date)
                }

                remindersSection

                Section("Notes (optional)") {
                    TextEditor(text: $notes).frame(minHeight: 60).accessibilityLabel("Notes")
                }
            }
            .navigationTitle(trip == nil ? "New Trip" : "Edit Trip")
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
            .onChange(of: startDate) { _, newStart in
                if endDate < newStart { endDate = newStart }
            }
        }
    }

    // MARK: - Reminders

    @ViewBuilder
    private var remindersSection: some View {
        Section {
            Picker("Reminders", selection: $customReminders) {
                Text("Use default").tag(false)
                Text("Custom").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            if customReminders {
                ForEach(TripReminders.options, id: \.self) { days in
                    Button {
                        if reminderDays.contains(days) { reminderDays.remove(days) }
                        else { reminderDays.insert(days) }
                    } label: {
                        HStack {
                            // Color.primary, not .primary: inside a Button the
                            // style resolves to the tint and reads as a link.
                            Text(TripReminders.label(days)).foregroundStyle(Color.primary)
                            Spacer()
                            if reminderDays.contains(days) {
                                Image(systemName: "checkmark").fontWeight(.semibold)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(reminderDays.contains(days) ? .isSelected : [])
                }
                DatePicker("Time", selection: $reminderTime, displayedComponents: .hourAndMinute)
            }
        } header: {
            Text("Reminders")
        } footer: {
            Text(remindersFooter)
        }
    }

    private var remindersFooter: String {
        let off = tripsOn ? "" : " Trip reminders are off on this phone (Settings → Notifications), so it won't get any."
        if customReminders {
            if reminderDays.isEmpty { return "No reminders for this trip." + off }
            return "Everyone in the household gets these for this trip, with how much is left to pack." + off
        }
        guard tripsOn else { return "Trip reminders are off on this phone. Turn them on in Settings → Notifications, or choose Custom." }
        var parts: [String] = []
        if tripsAhead > 0 { parts.append(NotifCategory.aheadLabel(tripsAhead)) }
        if tripsDayOf { parts.append("on the day it starts") }
        guard !parts.isEmpty else { return "This phone's default is no trip reminders. Choose Custom to set some for this trip." }
        let time = Self.time(fromMinutes: timeMinutes).formatted(date: .omitted, time: .shortened)
        return "Default on this phone: \(parts.joined(separator: " and ")), at \(time). Change it in Settings → Notifications."
    }

    private static func time(fromMinutes m: Int) -> Date {
        Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: .now) ?? .now
    }

    private static func minutes(of date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 9) * 60 + (c.minute ?? 0)
    }

    private func populate() {
        reminderTime = Self.time(fromMinutes: timeMinutes)
        guard let t = trip else { return }
        name      = t.name
        startDate = t.startDate
        endDate   = t.endDate
        notes     = t.notes ?? ""
        if let r = t.reminders {
            customReminders = true
            reminderDays = Set(r.daysBefore)
            reminderTime = Self.time(fromMinutes: r.minutes ?? timeMinutes)
        }
    }

    private func save() {
        var target = trip ?? TripDoc(
            id: UUID().uuidString, name: "", startDate: startDate,
            endDate: endDate, notes: nil, createdAt: Date()
        )
        target.name      = name.trimmingCharacters(in: .whitespaces)
        target.startDate = Calendar.current.startOfDay(for: startDate)
        target.endDate   = Calendar.current.startOfDay(for: endDate)
        target.notes     = notes.isEmpty ? nil : notes
        target.reminders = customReminders
            ? TripReminders(daysBefore: reminderDays.sorted(), minutes: Self.minutes(of: reminderTime))
            : nil
        tripStore.save(target, householdId: householdId)
        dismiss()
    }
}
