// ShoppingListView.swift
import SwiftUI

enum ShoppingGroupBy: String, CaseIterable {
    case store = "Store"
    case type  = "Type"
}

struct ShoppingListView: View {

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var shoppingStore: ShoppingStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var undoCenter:    UndoCenter

    @State private var groupBy     = ShoppingGroupBy.store
    @State private var filterIndex = -2
    @State private var showingAddItem    = false
    @State private var itemToEdit: ShoppingItemDoc? = nil
    @State private var showingClearAlert = false
    @State private var showingVoice = false
    @State private var showingVoicePaywall = false
    @EnvironmentObject private var subscriptions: SubscriptionStore

    private var householdId: String { householdCtrl.household?.id ?? "" }

    private var filteredItems: [ShoppingItemDoc] {
        guard filterIndex >= 0 else { return shoppingStore.items }
        return shoppingStore.items.filter {
            $0.assignedToMembers.isEmpty || $0.assignedToMembers.contains(filterIndex)
        }
    }

    private var unpurchased: [ShoppingItemDoc] { filteredItems.filter { !$0.isPurchased } }
    private var purchased:   [ShoppingItemDoc] { filteredItems.filter { $0.isPurchased } }

    private var sectionKeys: [String] {
        let keys: [String]
        switch groupBy {
        case .store: keys = unpurchased.map(\.storeGroupKey)
        case .type:  keys = unpurchased.map(\.typeGroupKey)
        }
        return Array(Set(keys)).sorted()
    }

    private func items(for key: String) -> [ShoppingItemDoc] {
        unpurchased.filter {
            switch groupBy {
            case .store: return $0.storeGroupKey == key
            case .type:  return $0.typeGroupKey == key
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Group by", selection: $groupBy) {
                    ForEach(ShoppingGroupBy.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal).padding(.vertical, 5)
                .background(Color(.systemGroupedBackground))

                // Overlaid, not swapped in: see "Lists stay mounted when empty" in CLAUDE.md.
                List {
                    ForEach(sectionKeys, id: \.self) { key in
                        Section {
                            ForEach(items(for: key)) { item in
                                ShoppingRowView(item: item)
                                    .rowTap { itemToEdit = item }
                                    .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                        Button(role: .destructive) {
                                            delete(item)
                                        } label: { Label("Delete", systemImage: "trash") }
                                    }
                                    .swipeActions(edge: .leading) {
                                        Button {
                                            shoppingStore.markPurchased(item, householdId: householdId)
                                        } label: { Label("Got It", systemImage: "checkmark") }
                                        .tint(.green)
                                    }
                            }
                        } header: {
                            HStack {
                                sectionIcon(for: key)
                                Text(key).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(items(for: key).count)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    if !purchased.isEmpty {
                        Section {
                            ForEach(purchased) { item in
                                ShoppingRowView(item: item)
                                    .rowTap { itemToEdit = item }
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            delete(item)
                                        } label: { Label("Delete", systemImage: "trash") }
                                    }
                                    .swipeActions(edge: .leading) {
                                        Button {
                                            shoppingStore.markUnpurchased(item, householdId: householdId)
                                        } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                                        .tint(.orange)
                                    }
                            }
                        } header: {
                            HStack {
                                Text("Purchased").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                Spacer()
                                Text("\(purchased.count)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(.compact)
                .overlay {
                    if filteredItems.isEmpty {
                        if shoppingStore.items.isEmpty {
                            ContentUnavailableView("No Items", systemImage: "cart",
                                                  description: Text("Tap + to add an item, or the mic to say it. Everyone in the household shares this list."))
                        } else {
                            ContentUnavailableView("Nothing Here", systemImage: "line.3.horizontal.decrease.circle",
                                                  description: Text("No items for \(appSettings.memberName(at: filterIndex)). Switch the filter to All."))
                        }
                    }
                }
            }
            .navigationTitle("Shopping")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        if subscriptions.isUnlocked(.voice) { showingVoice = true } else { showingVoicePaywall = true }
                    } label: {
                        Image(systemName: "mic.fill").font(.title3)
                    }
                    .accessibilityLabel("Add by voice")
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    if !purchased.isEmpty {
                        Button(role: .destructive) { showingClearAlert = true } label: {
                            Text("Clear").font(.subheadline)
                        }
                        .accessibilityLabel("Clear purchased items")
                    }
                }
                ToolbarItem(placement: .navigationBarLeading) { GuideButton(tab: .shopping) }
                ToolbarItem(placement: .navigationBarTrailing) {
                    MemberFilterMenu(selection: $filterIndex)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingAddItem = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .accessibilityLabel("Add Shopping Item")
                }
            }
            .sheet(isPresented: $showingAddItem) { ShoppingFormView(item: nil) }
            .sheet(isPresented: $showingVoice)   { VoiceCaptureView(defaultKind: .shopping) }
            .paywall(isPresented: $showingVoicePaywall, feature: .voice)
            .sheet(item: $itemToEdit)            { ShoppingFormView(item: $0) }
            .alert("Clear Purchased Items?", isPresented: $showingClearAlert) {
                Button("Clear All", role: .destructive) {
                    purchased.forEach { shoppingStore.delete($0, householdId: householdId) }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("This will delete \(purchased.count) purchased item(s).") }
        }
    }

    private func delete(_ item: ShoppingItemDoc) {
        let hid = householdId
        shoppingStore.delete(item, householdId: hid, keepPhotos: true)
        undoCenter.show("Deleted \"\(item.nameSafe)\"", undo: { [shoppingStore] in
            shoppingStore.save(item, householdId: hid)
        }, expire: {
            PhotoStore.delete(ids: item.photoIds ?? [], householdId: hid)
        })
    }

    @ViewBuilder
    private func sectionIcon(for key: String) -> some View {
        switch groupBy {
        case .store: Image(systemName: "storefront").font(.caption).foregroundStyle(.secondary)
        case .type:  AppIcon(name: appSettings.iconForItemType(key), color: .secondary, font: .caption)
        }
    }
}
