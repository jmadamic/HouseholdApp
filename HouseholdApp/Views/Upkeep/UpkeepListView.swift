// UpkeepListView.swift
// The Upkeep tab: what's due soon across everything, then each car, part of
// the house and appliance. Also the small pieces shared by the Upkeep screens
// (task row, item badge).

import SwiftUI

struct UpkeepListView: View {

    @EnvironmentObject private var upkeepStore: UpkeepStore
    @EnvironmentObject private var choreStore:  ChoreStore
    @EnvironmentObject private var router:      TabRouter

    @State private var path: [String] = []
    @State private var showingAdd = false
    @State private var showingExport = false
    @State private var taskToEdit: ChoreDoc? = nil
    @State private var readingFor: UpkeepItemDoc? = nil

    /// How far ahead "Due soon" looks.
    private static let soonDays = 30

    private var dueTasks: [ChoreDoc] {
        let active = Set(upkeepStore.activeItems.map(\.id))
        return choreStore.chores
            .filter { chore in
                guard !chore.isCompleted, let id = chore.upkeepItemId, active.contains(id),
                      let due = chore.activeDue.date else { return false }
                return UpkeepSchedule.days(from: .now, to: due) <= Self.soonDays
            }
            .sorted { ($0.activeDue.date ?? .distantFuture) < ($1.activeDue.date ?? .distantFuture) }
    }

    /// Warranties and return deadlines coming up, soonest first.
    private var deadlines: [(item: UpkeepItemDoc, text: String, days: Int, key: String)] {
        var out: [(item: UpkeepItemDoc, text: String, days: Int, key: String)] = []
        for item in upkeepStore.activeItems {
            if let days = item.returnDaysLeft(), days <= Self.soonDays {
                out.append((item, "Last day to return it is \(UpkeepSchedule.inDays(days))", days, item.id + "-return"))
            }
            if case .endingSoon(let days) = item.warrantyStatus() {
                out.append((item, "Warranty ends \(UpkeepSchedule.inDays(days))", days, item.id + "-warranty"))
            }
        }
        return out.sorted { $0.days < $1.days }
    }

    private var staleOdometers: [UpkeepItemDoc] {
        upkeepStore.activeItems.filter { UpkeepSchedule.needsReading($0) }
    }

    private var hasDueSoon: Bool { !dueTasks.isEmpty || !deadlines.isEmpty || !staleOdometers.isEmpty }

    var body: some View {
        NavigationStack(path: $path) {
            // Overlaid, not swapped in: see "Lists stay mounted when empty" in CLAUDE.md.
            List {
                if hasDueSoon { dueSoonSection }
                ForEach(UpkeepGroup.allCases) { group in
                    let items = upkeepStore.activeItems.filter { $0.kindEnum.group == group }
                    if !items.isEmpty { itemSection(group.rawValue, items) }
                }
                if !upkeepStore.archivedItems.isEmpty {
                    itemSection("No Longer Owned", upkeepStore.archivedItems)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            .overlay {
                if upkeepStore.items.isEmpty {
                    ContentUnavailableView(
                        "Nothing to Look After Yet", systemImage: AppTab.upkeep.icon,
                        description: Text("Tap + to add a car, the furnace, the washer, or anything with a warranty. Log what you do to it, and it keeps the history and tells you what's due.")
                    )
                }
            }
            .navigationTitle("Upkeep")
            .navigationDestination(for: String.self) { UpkeepDetailView(itemId: $0) }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { GuideButton(tab: .upkeep) }
                if !upkeepStore.records.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Menu {
                            Button { showingExport = true } label: {
                                Label("Export All History", systemImage: "square.and.arrow.up")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityLabel("More")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingAdd = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .accessibilityLabel("Add something to look after")
                }
            }
            .sheet(isPresented: $showingAdd) { UpkeepItemFormView(item: nil) { path = [$0] } }
            .sheet(isPresented: $showingExport) { ServiceExportView(itemId: nil) }
            .sheet(item: $taskToEdit) { ChoreFormView(chore: $0) }
            .sheet(item: $readingFor) { OdometerView(itemId: $0.id) }
            .onAppear(perform: handleDeepLink)
            .onChange(of: router.upkeepItemToOpen) { _, _ in handleDeepLink() }
            .onChange(of: upkeepStore.items.count) { _, _ in handleDeepLink() }
        }
    }

    // ── Due soon ──────────────────────────────────────────────────────────────

    private var dueSoonSection: some View {
        Section {
            ForEach(dueTasks) { task in
                UpkeepTaskRow(task: task, showsItem: true) { taskToEdit = task }
            }
            ForEach(deadlines, id: \.key) { deadline in
                noticeRow(deadline.item, deadline.text,
                          icon: deadline.key.hasSuffix("return") ? "arrow.uturn.backward.circle.fill" : "checkmark.shield.fill",
                          color: .orange) { path = [deadline.item.id] }
            }
            ForEach(staleOdometers) { item in
                noticeRow(item, item.readings.isEmpty ? "Add its odometer reading" : "Update its odometer",
                          icon: "gauge.with.needle.fill", color: .blue) { readingFor = item }
            }
        } header: {
            header("Due Soon", count: dueTasks.count + deadlines.count + staleOdometers.count)
        }
    }

    private func noticeRow(_ item: UpkeepItemDoc, _ text: String, icon: String, color: Color,
                           action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3).foregroundStyle(color)
                .frame(width: 44, height: 44)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                Text(text).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .rowTap(action)
    }

    // ── Items ─────────────────────────────────────────────────────────────────

    private func itemSection(_ title: String, _ items: [UpkeepItemDoc]) -> some View {
        Section {
            ForEach(items) { item in
                NavigationLink(value: item.id) { itemRow(item) }
            }
        } header: {
            header(title, count: items.count)
        }
    }

    private func header(_ title: String, count: Int) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Text("\(count)").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func itemRow(_ item: UpkeepItemDoc) -> some View {
        let last = upkeepStore.records.first { $0.itemId == item.id }
        let next = choreStore.chores
            .filter { $0.upkeepItemId == item.id && !$0.isCompleted && $0.activeDue.date != nil }
            .min { $0.activeDue.date! < $1.activeDue.date! }
        return HStack(spacing: 12) {
            UpkeepIcon(kind: item.kindEnum, isArchived: item.isArchived)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.name)
                    PhotoBadge(ids: item.photoIds)
                }
                if let next, let due = next.dueDateLabel {
                    Text("\(next.titleSafe) · \(due)")
                        .font(.caption)
                        .foregroundStyle(next.isOverdue ? .red : .secondary)
                }
                if let last {
                    Text("Last: \(last.title), \(last.date.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary)
                } else if next == nil {
                    Text(item.modelLine ?? item.warrantyLabel() ?? "Nothing logged yet")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func handleDeepLink() {
        guard let id = router.upkeepItemToOpen, upkeepStore.item(id) != nil else { return }
        router.upkeepItemToOpen = nil
        path = [id]
    }
}

// ── Shared pieces ─────────────────────────────────────────────────────────────

struct UpkeepIcon: View {
    let kind: UpkeepKind
    var isArchived = false
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

    var body: some View {
        let color: Color = isArchived ? .gray : .teal
        Image(systemName: kind.icon)
            .font(.body)
            .readableText(color, wash: 0.12)
            .frame(width: size, height: size)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityHidden(true)
    }
}

/// Tag on chores and shopping items for something in Upkeep; opens it there.
struct UpkeepItemBadge: View {
    @EnvironmentObject private var router: TabRouter
    let item: UpkeepItemDoc

    var body: some View {
        Button { router.openUpkeepItem(item.id) } label: {
            Label(item.name, systemImage: item.kindEnum.icon).tagPill(.teal)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Open \(item.name) in Upkeep")
    }
}

/// An upkeep task: check it off (opens the log sheet), see when it's due, and
/// send its parts to Shopping.
struct UpkeepTaskRow: View {
    @EnvironmentObject private var upkeepStore:   UpkeepStore
    @EnvironmentObject private var shoppingStore: ShoppingStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var router:        TabRouter

    let task: ChoreDoc
    var showsItem = false
    let onEdit: () -> Void

    private var item: UpkeepItemDoc? { upkeepStore.item(task.upkeepItemId) }

    /// Supplies not already waiting on the list for this item.
    private var missing: [String] {
        let listed = shoppingStore.items
            .filter { !$0.isPurchased && $0.upkeepItemId == task.upkeepItemId }
            .map { $0.name.lowercased() }
        return (task.supplies ?? []).filter { !listed.contains($0.lowercased()) }
    }

    /// The row is one button to VoiceOver, so the check circle and cart are
    /// offered again as a swipe and an action.
    var body: some View {
        content
            .rowTap(onEdit)
            .swipeActions(edge: .leading) {
                if !task.isCompleted {
                    Button { router.taskToLog = task } label: { Label("Done", systemImage: "checkmark") }
                        .tint(.green)
                }
            }
            .accessibilityActions {
                if !missing.isEmpty && !task.isCompleted { Button("Add supplies to Shopping", action: addSupplies) }
            }
    }

    private var content: some View {
        HStack(spacing: 12) {
            Button { router.taskToLog = task } label: {
                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(task.isCompleted ? .green : .secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(task.isCompleted)
            .accessibilityLabel(task.isCompleted ? "\(task.titleSafe), done" : "Log \(task.titleSafe) as done")

            VStack(alignment: .leading, spacing: 4) {
                Text(task.titleSafe)
                    .strikethrough(task.isCompleted, color: .secondary)
                    .foregroundStyle(task.isCompleted ? .secondary : .primary)
                if let due = dueText {
                    Text(due).font(.caption).foregroundStyle(task.isOverdue ? .red : .secondary)
                }
                TagRow {
                    if showsItem, let item {
                        Label(item.name, systemImage: item.kindEnum.icon).tagPill(.teal)
                    }
                    if let repeats = UpkeepSchedule.repeatLabel(task, unit: item?.unit ?? .km) {
                        Label(repeats, systemImage: "repeat")
                            .labelStyle(.tag).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 8)
            if task.supplies?.isEmpty == false && !task.isCompleted { suppliesButton }
        }
        .accessibilityElement(children: .contain)
    }

    /// "Due about Mar 3 · 92,000 km"
    private var dueText: String? {
        var parts: [String] = []
        if let label = task.dueDateLabel { parts.append(label) }
        if let at = task.dueDistance, !task.isCompleted { parts.append("at \((item?.unit ?? .km).format(at))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func addSupplies() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        for name in missing {
            shoppingStore.save(
                ShoppingItemDoc(id: UUID().uuidString, name: name, quantity: nil, store: nil, itemType: nil,
                                assignedToMembers: task.assignedToMembers, isPurchased: false, purchasedAt: nil,
                                notes: nil, sortOrder: 0, createdAt: Date(), upkeepItemId: task.upkeepItemId),
                householdId: householdCtrl.household?.id ?? "")
        }
    }

    private var suppliesButton: some View {
        Button(action: addSupplies) {
            Image(systemName: missing.isEmpty ? "cart.fill" : "cart.badge.plus")
                .font(.title3)
                .foregroundStyle(missing.isEmpty ? Color.secondary : Color.accentColor)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(missing.isEmpty)
        .accessibilityLabel(missing.isEmpty
                            ? "Supplies are on the shopping list"
                            : "Add \(missing.joined(separator: " and ")) to Shopping")
    }
}
