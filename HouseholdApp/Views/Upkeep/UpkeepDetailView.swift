// UpkeepDetailView.swift
// One car, furnace or appliance: what's due, what to buy, its service
// history, and its details (warranty, serial number, part numbers).

import SwiftUI

struct UpkeepDetailView: View {

    @EnvironmentObject private var upkeepStore:   UpkeepStore
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var shoppingStore: ShoppingStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter
    @Environment(\.dismiss) private var dismiss

    let itemId: String

    @StateObject private var photos = PhotoDraft()
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingEdit = false
    @State private var showingLog = false
    @State private var showingOdometer = false
    @State private var showingExport = false
    @State private var recordToEdit: ServiceRecordDoc? = nil
    @State private var taskForm: TaskForm? = nil
    @State private var shoppingDraft: ShoppingItemDoc? = nil
    @State private var confirmingDelete = false
    @State private var confirmingArchive = false

    private struct TaskForm: Identifiable {
        let chore: ChoreDoc
        let isNew: Bool
        var id: String { chore.id }
    }

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var item: UpkeepItemDoc? { upkeepStore.item(itemId) }
    private var records: [ServiceRecordDoc] { upkeepStore.records(for: itemId) }
    private var tasks: [ChoreDoc] {
        choreStore.chores.filter { $0.upkeepItemId == itemId }
            .sorted {
                ($0.isCompleted ? 1 : 0, $0.activeDue.date ?? .distantFuture)
                    < ($1.isCompleted ? 1 : 0, $1.activeDue.date ?? .distantFuture)
            }
    }
    private var toBuy: [ShoppingItemDoc] {
        shoppingStore.items.filter { $0.upkeepItemId == itemId && !$0.isPurchased }
    }

    var body: some View {
        Group {
            if let item { content(item) } else {
                // Deleted, here or on another phone.
                ContentUnavailableView("Not Here Anymore", systemImage: AppTab.upkeep.icon)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private func content(_ item: UpkeepItemDoc) -> some View {
        List {
            summarySection(item)
            if !item.isArchived {
                tasksSection(item)
                shoppingSection(item)
            }
            historySection(item)
            detailsSection(item)
            PhotoSection(draft: photos, footer: "The label with the model number, the manual, the receipt.")
            manageSection(item)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .navigationTitle(item.name)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) { Button("Edit") { showingEdit = true } }
        }
        .onAppear {
            photos.start(ids: item.photoIds, householdId: householdId) { [upkeepStore] ids in
                guard var updated = upkeepStore.item(itemId) else { return }
                updated.photoIds = ids.isEmpty ? nil : ids
                upkeepStore.save(updated, householdId: householdId)
            }
        }
        .onChange(of: item.photoIds) { _, ids in photos.follow(ids) }
        .sheet(isPresented: $showingEdit)     { UpkeepItemFormView(item: item) }
        .sheet(isPresented: $showingLog)      { LogServiceView(itemId: itemId) }
        .sheet(isPresented: $showingOdometer) { OdometerView(itemId: itemId) }
        .sheet(isPresented: $showingExport)   { ServiceExportView(itemId: itemId) }
        .sheet(item: $recordToEdit)           { LogServiceView(itemId: itemId, record: $0) }
        .sheet(item: $taskForm)               { ChoreFormView(chore: $0.chore, isPrefilledDraft: $0.isNew) }
        .sheet(item: $shoppingDraft)          { ShoppingFormView(item: $0, isPrefilledDraft: true) }
    }

    // ── Summary ───────────────────────────────────────────────────────────────

    private func summarySection(_ item: UpkeepItemDoc) -> some View {
        Section {
            HStack(spacing: 12) {
                UpkeepIcon(kind: item.kindEnum, isArchived: item.isArchived)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.modelLine ?? item.kindEnum.label).font(.headline)
                    TagRow {
                        if let at = item.archivedAt {
                            Text("No longer owned, \(at.formatted(date: .abbreviated, time: .omitted))").tagPill(.gray)
                        }
                        if let warranty = item.warrantyLabel(), !item.isArchived {
                            Label(warranty, systemImage: "checkmark.shield.fill")
                                .tagPill(warrantyColor(item.warrantyStatus()))
                        }
                        if let days = item.returnDaysLeft(), !item.isArchived {
                            Label("Return by \(item.returnBy!.formatted(date: .abbreviated, time: .omitted))",
                                  systemImage: "arrow.uturn.backward")
                                .tagPill(days <= 7 ? .orange : .blue)
                        }
                    }
                }
            }
            .accessibilityElement(children: .combine)

            if item.tracksDistance {
                Button { showingOdometer = true } label: {
                    // Stacked at the largest text sizes, which would split the
                    // word. (ViewThatFits misjudges a List's Label width.)
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Odometer", systemImage: "gauge.with.needle")
                            lastReading(of: item, .leading)
                        }
                    } else {
                        HStack {
                            Label("Odometer", systemImage: "gauge.with.needle")
                            Spacer()
                            lastReading(of: item, .trailing)
                        }
                    }
                }
                .accessibilityHint("Add a new reading")
            }
            Button { showingLog = true } label: {
                Label("Log Something Done", systemImage: "square.and.pencil").fontWeight(.semibold)
            }
        }
    }

    private func lastReading(of item: UpkeepItemDoc, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 1) {
            if let last = item.readings.last {
                Text(item.unit.format(last.value)).foregroundStyle(Color.primary)
                Text(last.date.formatted(date: .abbreviated, time: .omitted))
                    .font(.caption).foregroundStyle(Color.secondary)
            } else {
                Text("Add a reading").foregroundStyle(Color.secondary)
            }
        }
    }

    private func warrantyColor(_ status: UpkeepItemDoc.WarrantyStatus) -> Color {
        switch status {
        case .active:         return .green
        case .endingSoon:     return .orange
        case .none, .ended:   return .gray
        }
    }

    // ── Tasks ─────────────────────────────────────────────────────────────────

    private func tasksSection(_ item: UpkeepItemDoc) -> some View {
        let used = Set(tasks.map { $0.titleSafe.lowercased() })
        let templates = UpkeepTemplate.forKind(item.kindEnum).filter { !used.contains($0.title.lowercased()) }
        return Section {
            ForEach(tasks) { task in
                UpkeepTaskRow(task: task) { taskForm = TaskForm(chore: task, isNew: false) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) { deleteTask(task) } label: { Label("Delete", systemImage: "trash") }
                    }
            }
            if templates.isEmpty {
                Button { taskForm = TaskForm(chore: .upkeepDraft(itemId: itemId), isNew: true) } label: {
                    Label("Add Task", systemImage: "plus.circle")
                }
            } else {
                Menu {
                    Section("Common jobs") {
                        ForEach(templates) { template in
                            Button(template.title) {
                                let last = records.first { $0.title.lowercased() == template.title.lowercased() }
                                taskForm = TaskForm(chore: template.draft(for: item, last: last), isNew: true)
                            }
                        }
                    }
                    Button { taskForm = TaskForm(chore: .upkeepDraft(itemId: itemId), isNew: true) } label: {
                        Label("Something Else", systemImage: "plus")
                    }
                } label: {
                    // A Menu only takes taps on its label, so fill the row.
                    Label("Add Task", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
            }
        } header: {
            Text("What's due")
        } footer: {
            Text(tasks.isEmpty
                 ? "Tasks repeat and remind you, and show in Chores too. Checking one off adds it to the history. Suggested intervals are typical ones; your manual has the right ones."
                 : "Check one off to log it and set the next one.")
        }
    }

    private func deleteTask(_ task: ChoreDoc) {
        let hid = householdId
        choreStore.delete(task, householdId: hid)
        undoCenter.show("Deleted \"\(task.titleSafe)\"") { [choreStore] in choreStore.save(task, householdId: hid) }
    }

    // ── Shopping ──────────────────────────────────────────────────────────────

    private func shoppingSection(_ item: UpkeepItemDoc) -> some View {
        Section("To buy") {
            ForEach(toBuy) { ShoppingRowView(item: $0) }
            Button {
                shoppingDraft = ShoppingItemDoc(
                    id: UUID().uuidString, name: "", quantity: nil, store: nil, itemType: nil,
                    assignedToMembers: [], isPurchased: false, purchasedAt: nil, notes: nil,
                    sortOrder: 0, createdAt: Date(), upkeepItemId: itemId)
            } label: {
                Label("Add to Shopping List", systemImage: "cart.badge.plus")
            }
        }
    }

    // ── History ───────────────────────────────────────────────────────────────

    private func historySection(_ item: UpkeepItemDoc) -> some View {
        Section {
            ForEach(records) { record in
                recordRow(record, item)
                    .rowTap { recordToEdit = record }
                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                        Button(role: .destructive) { deleteRecord(record) } label: { Label("Delete", systemImage: "trash") }
                    }
            }
            if records.isEmpty {
                Text("Nothing logged yet. Start with the next job you do; there's no need to enter the past.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Button { showingExport = true } label: {
                    Label("Export History", systemImage: "square.and.arrow.up")
                }
            }
        } header: {
            HStack {
                Text("Service history")
                Spacer()
                let total = records.compactMap(\.cost).reduce(0, +)
                if total > 0 { Text("\(Money.format(total)) total").font(.caption) }
            }
        }
    }

    private func recordRow(_ record: ServiceRecordDoc, _ item: UpkeepItemDoc) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(record.title)
                PhotoBadge(ids: record.photoIds)
                Spacer(minLength: 8)
                if let cost = record.cost { Text(Money.format(cost)).foregroundStyle(.secondary) }
            }
            Text([record.date.formatted(date: .abbreviated, time: .omitted),
                  record.odometer.map { item.unit.format($0) },
                  record.doneBy].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            if let notes = record.notes {
                Text(notes).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func deleteRecord(_ record: ServiceRecordDoc) {
        let hid = householdId
        upkeepStore.delete(record, householdId: hid, keepPhotos: true)
        undoCenter.show("Deleted \"\(record.title)\"", undo: { [upkeepStore] in
            upkeepStore.restore(record, householdId: hid)
        }, expire: {
            PhotoStore.delete(ids: record.photoIds ?? [], householdId: hid)
        })
    }

    // ── Details ───────────────────────────────────────────────────────────────

    @ViewBuilder
    private func detailsSection(_ item: UpkeepItemDoc) -> some View {
        let hasAny = item.serial != nil || item.purchaseDate != nil || item.price != nil || item.store != nil
            || item.warrantyNotes != nil || item.notes != nil
        if hasAny {
            Section("Details") {
                if let serial = item.serial {
                    LabeledContent(item.kindEnum.serialLabel) { Text(serial).textSelection(.enabled) }
                }
                if let date = item.purchaseDate {
                    LabeledContent("Bought", value: date.formatted(date: .abbreviated, time: .omitted))
                }
                if let store = item.store { LabeledContent("From", value: store) }
                if let price = item.price { LabeledContent("Price", value: Money.format(price)) }
                if let notes = item.warrantyNotes { longText("Warranty", notes) }
                if let notes = item.notes { longText("Notes", notes) }
            }
        }
    }

    private func longText(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(text).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }

    // ── Archive and delete ────────────────────────────────────────────────────

    private func manageSection(_ item: UpkeepItemDoc) -> some View {
        Section {
            if item.isArchived {
                Button("We Own This Again") { upkeepStore.unarchive(item, householdId: householdId) }
            } else {
                Button("No Longer Owned") { confirmingArchive = true }
            }
            Button("Delete", role: .destructive) { confirmingDelete = true }
                .foregroundStyle(.red)
        } footer: {
            if !item.isArchived { Text("No Longer Owned keeps the history and stops its tasks and reminders.") }
        }
        .alert("Move \(item.name) to No Longer Owned?", isPresented: $confirmingArchive) {
            Button("Move") { upkeepStore.archive(item, chores: choreStore, householdId: householdId) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(tasks.isEmpty ? "Its history is kept." : "Its history is kept. Its \(tasks.count == 1 ? "task is" : "\(tasks.count) tasks are") deleted.")
        }
        .alert("Delete \(item.name)?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                dismiss()
                upkeepStore.delete(item, chores: choreStore, householdId: householdId)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes its tasks, photos and \(records.count == 1 ? "1 service record" : "\(records.count) service records") for everyone in the household. It can't be undone.\(item.isArchived ? "" : " To keep the history, use No Longer Owned instead.")")
        }
    }
}
