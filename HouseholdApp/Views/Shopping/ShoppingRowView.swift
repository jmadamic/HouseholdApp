// ShoppingRowView.swift
import SwiftUI

struct ShoppingRowView: View {

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var shoppingStore: ShoppingStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var router:        TabRouter
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var upkeepStore:   UpkeepStore

    let item: ShoppingItemDoc
    @State private var checkAnimating = false

    private var householdId: String { householdCtrl.household?.id ?? "" }

    private var growing: ReadyPlant? {
        ReadyPlant.match(item.name, outdoor: gardenStore.plants, indoor: plantStore.plants)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                if !prefersReducedMotion {   // the bounce is decoration
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { checkAnimating = true }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    checkAnimating = false
                    toggle()
                }
            } label: {
                Image(systemName: item.isPurchased ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(item.isPurchased ? .green : .secondary)
                    .scaleEffect(checkAnimating ? 1.3 : 1.0)
                    .frame(width: 44, height: 44)   // minimum comfortable tap target
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isPurchased ? "Mark \(item.nameSafe) not purchased" : "Mark \(item.nameSafe) purchased")

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.nameSafe)
                        .font(.body)
                        .strikethrough(item.isPurchased, color: .secondary)
                        .foregroundStyle(item.isPurchased ? .secondary : .primary)
                    if let qty = item.quantitySafe {
                        // Same tinted capsule as the other row badges.
                        Text(qty).fontWeight(.semibold)
                            .tagPill(.blue)
                            .fixedSize()
                    }
                    PhotoBadge(ids: item.photoIds)
                }
                TagRow {
                    if let t = item.itemType, !t.isEmpty {
                        AppIconLabel(title: t, icon: appSettings.iconForItemType(t),
                                     color: nil, iconFont: .caption2)
                            .tagPill(.secondary)
                    }
                    if !item.isPurchased, let plant = growing {
                        // Growing at home — maybe hold off buying it.
                        Label("Growing — \(plant.label)", systemImage: "leaf.fill")
                            .tagPill(.green)
                            .accessibilityLabel("You're growing \(plant.name), \(plant.label)")
                    }
                    if let upkeep = upkeepStore.item(item.upkeepItemId) { UpkeepItemBadge(item: upkeep) }
                    if let mealId = item.mealId, let mealName = item.mealName {
                        // Link back to the meal this ingredient belongs to.
                        Button {
                            router.openMeal(mealId)
                        } label: {
                            Label(mealName, systemImage: "fork.knife")
                                .tagPill(.orange)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open meal \(mealName)")
                    }
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 4) {
                if let needBy = item.needByLabel, !item.isPurchased {
                    Label(needBy, systemImage: item.isNeedByOverdue ? "exclamationmark.circle.fill" : "clock")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(item.isNeedByOverdue ? .red : .secondary)
                        .lineLimit(1).fixedSize()
                }
                if let store = item.store, !store.isEmpty {
                    Text(store).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).fixedSize()
                }
                AssigneeBadges(indices: item.assignedToMembers)
            }
        }
        .opacity(item.isPurchased ? 0.6 : 1.0)
        // One element: `.rowTap` wraps the row in a Button, which reads its
        // children's text run together and hides the buttons inside. So the
        // summary is the name, and those buttons are actions (swipe up/down).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityActions {
            Button(item.isPurchased ? "Mark not purchased" : "Mark purchased") { toggle() }
            if let mealId = item.mealId, let mealName = item.mealName {
                Button("Open meal \(mealName)") { router.openMeal(mealId) }
            }
            if let upkeep = upkeepStore.item(item.upkeepItemId) {
                Button("Open \(upkeep.name) in Upkeep") { router.openUpkeepItem(upkeep.id) }
            }
        }
    }

    private func toggle() {
        if item.isPurchased {
            shoppingStore.markUnpurchased(item, householdId: householdId)
        } else {
            shoppingStore.markPurchased(item, householdId: householdId)
        }
    }

    /// One sentence VoiceOver summary: name, quantity, status, store, assignee.
    private var accessibilitySummary: String {
        var parts = [item.nameSafe]
        if let qty = item.quantitySafe { parts.append("quantity \(qty)") }
        if item.photoIds?.isEmpty == false { parts.append("has photos") }
        parts.append(item.isPurchased ? "purchased" : "not purchased")
        if let type = item.itemType, !type.isEmpty { parts.append(type) }
        if !item.isPurchased, let plant = growing {
            parts.append("You're growing \(plant.name), \(plant.label)")
        }
        if let store = item.store, !store.isEmpty { parts.append("at \(store)") }
        if let mealName = item.mealName, item.mealId != nil { parts.append("for the meal \(mealName)") }
        if let upkeep = upkeepStore.item(item.upkeepItemId) { parts.append("for \(upkeep.name)") }
        if let needBy = item.needByLabel, !item.isPurchased {
            parts.append(item.isNeedByOverdue ? "overdue, needed \(needBy)" : "needed by \(needBy)")
        }
        let indices = item.assignedToMembers.sorted()
        if indices.isEmpty {
            parts.append("for everyone")
        } else {
            let names = indices.map { appSettings.memberName(at: $0) }.joined(separator: " and ")
            parts.append("for \(names)")
        }
        return parts.joined(separator: ", ")
    }
}
