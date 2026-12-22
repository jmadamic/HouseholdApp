// UpkeepItemFormView.swift
// Add or edit something to look after. Only the name is required. A Want
// marked "Got it" opens this prefilled (WishDetailView).

import SwiftUI

struct UpkeepItemFormView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var upkeepStore:   UpkeepStore
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    let item: UpkeepItemDoc?
    /// True when `item` is a draft, not a saved item.
    var isPrefilledDraft = false
    var onAdd: (String) -> Void = { _ in }

    /// The fields as loaded, to tell an edited form from an untouched one.
    @State private var cleanDraft: String? = nil
    private var draftSnapshot: String { String(describing: [name, kind, make, model, year, serial, unit, odometer, purchaseDate, price, store, returnBy, warrantyEnds, warrantyNotes, notes] as [Any?]) }
    @State private var name = ""
    @State private var kind = UpkeepKind.vehicle
    @State private var make = ""
    @State private var model = ""
    @State private var year = ""
    @State private var serial = ""
    @State private var unit = DistanceUnit.regional
    @State private var odometer = ""
    @State private var purchaseDate: Date? = nil
    @State private var price = ""
    @State private var store = ""
    @State private var returnBy: Date? = nil
    @State private var warrantyEnds: Date? = nil
    @State private var warrantyNotes = ""
    @State private var notes = ""
    @State private var loaded = false

    private var isNew: Bool { item == nil || isPrefilledDraft }
    private var householdId: String { householdCtrl.household?.id ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(UpkeepKind.allCases) { Label($0.label, systemImage: $0.icon).tag($0) }
                    }
                    TextField(namePrompt, text: $name)
                }

                if kind == .vehicle {
                    Section {
                        Picker("Distance in", selection: $unit) {
                            ForEach(DistanceUnit.allCases) { Text($0.label).tag($0) }
                        }
                        if isNew {
                            LabeledContent("Odometer") {
                                TextField("Optional", text: $odometer)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .accessibilityLabel(unit.label)
                            }
                        }
                    } footer: {
                        Text("With an odometer reading, jobs can come due by distance as well as by date.")
                    }
                }

                if kind != .home {
                    Section("Make and model (optional)") {
                        TextField(kind == .vehicle ? "Make (Toyota)" : "Make", text: $make)
                        TextField(kind == .vehicle ? "Model (RAV4 Hybrid)" : "Model number", text: $model)
                            .autocorrectionDisabled()
                        TextField("Year", text: $year).keyboardType(.numberPad)
                        TextField(kind.serialLabel, text: $serial)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                    }

                    Section("Purchase (optional)") {
                        optionalDate("Bought", $purchaseDate, default: .now)
                        TextField("Store or seller", text: $store)
                        LabeledContent("Price") {
                            TextField("Optional", text: $price)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel(Money.code)
                        }
                        optionalDate("Can be returned until", $returnBy, default: adding(.day, 30))
                    }

                    Section {
                        optionalDate("Under warranty until", $warrantyEnds, default: adding(.year, 1))
                        if warrantyEnds != nil {
                            Menu("Set by length") {
                                ForEach([1, 2, 3, 5, 10], id: \.self) { years in
                                    Button("\(years) \(years == 1 ? "year" : "years") from \(purchaseDate == nil ? "today" : "when it was bought")") {
                                        warrantyEnds = adding(.year, years)
                                    }
                                }
                            }
                            TextField("What it covers, who to call", text: $warrantyNotes, axis: .vertical)
                        }
                    } header: {
                        Text("Warranty")
                    } footer: {
                        if warrantyEnds != nil {
                            Text("You'll get a reminder 30 days and 7 days before it ends.")
                        }
                    }
                }

                Section("Notes (optional)") {
                    TextEditor(text: $notes).frame(minHeight: 80)
                        .accessibilityLabel("Notes")
                        .accessibilityHint("Oil type, filter size, part numbers")
                }
            }
            .navigationTitle(isNew ? "New Item" : "Edit Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(name.nilIfBlank == nil).fontWeight(.semibold)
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

    private var namePrompt: String {
        switch kind {
        case .vehicle: return "Name (RAV4)"
        case .home:    return "Name (Our House)"
        case .other:   return "Name (Robot Vacuum)"
        default:       return "Name (\(kind.label))"
        }
    }

    /// From the purchase date when there is one, else today.
    private func adding(_ component: Calendar.Component, _ n: Int) -> Date {
        let cal = Calendar.current
        return cal.date(byAdding: component, value: n, to: cal.startOfDay(for: purchaseDate ?? .now)) ?? .now
    }

    @ViewBuilder
    private func optionalDate(_ title: String, _ date: Binding<Date?>, default start: Date) -> some View {
        Toggle(title, isOn: Binding(get: { date.wrappedValue != nil },
                                    set: { date.wrappedValue = $0 ? start : nil }))
        if date.wrappedValue != nil {
            DatePicker("Date", selection: Binding(get: { date.wrappedValue ?? start },
                                                  set: { date.wrappedValue = $0 }),
                       displayedComponents: .date)
                .accessibilityLabel(title)
        }
    }

    private func populate() {
        guard !loaded else { return }
        loaded = true
        guard let i = item else { return }
        name = i.name; kind = i.kindEnum
        make = i.make ?? ""; model = i.model ?? ""; year = i.year ?? ""; serial = i.serial ?? ""
        if !isPrefilledDraft { unit = i.unit }
        purchaseDate = i.purchaseDate; price = Money.editable(i.price); store = i.store ?? ""
        returnBy = i.returnBy; warrantyEnds = i.warrantyEnds; warrantyNotes = i.warrantyNotes ?? ""
        notes = i.notes ?? ""
    }

    private func save() {
        // The live copy, so photos or readings added meanwhile aren't lost.
        var target = upkeepStore.item(item?.id) ?? item
            ?? UpkeepItemDoc(id: UUID().uuidString, name: "", kind: kind.rawValue, createdAt: Date())
        target.name          = name.trimmingCharacters(in: .whitespacesAndNewlines)
        target.kindEnum      = kind
        target.make          = make.nilIfBlank
        target.model         = model.nilIfBlank
        target.year          = year.nilIfBlank
        target.serial        = serial.nilIfBlank
        target.distanceUnit  = kind == .vehicle ? unit.rawValue : target.distanceUnit
        target.purchaseDate  = purchaseDate
        target.price         = Money.parse(price)
        target.store         = store.nilIfBlank
        target.returnBy      = returnBy
        target.warrantyEnds  = warrantyEnds
        target.warrantyNotes = warrantyEnds == nil ? nil : warrantyNotes.nilIfBlank
        target.notes         = notes.nilIfBlank
        if isNew, kind == .vehicle, let value = odometer.digitsValue {
            target.odometer = [OdometerReading(date: Date(), value: value)]
        }
        upkeepStore.save(target, householdId: householdId)
        upkeepStore.refreshDistanceTasks(of: target, chores: choreStore, householdId: householdId)
        dismiss()
        if isNew { onAdd(target.id) }
    }
}
