// ChoreRowView.swift
import SwiftUI

struct ChoreRowView: View {

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var categoryStore: CategoryStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var upkeepStore:   UpkeepStore
    @EnvironmentObject private var router:        TabRouter

    let chore: ChoreDoc
    @State private var checkAnimating = false

    private var householdId: String { householdCtrl.household?.id ?? "" }
    private var category: CategoryDoc? {
        guard let cid = chore.categoryId else { return nil }
        return categoryStore.categories.first { $0.id == cid }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            completionButton
            VStack(alignment: .leading, spacing: 4) {
                Text(chore.titleSafe)
                    .font(.body)
                    .strikethrough(chore.isCompleted, color: .secondary)
                    .foregroundStyle(chore.isCompleted ? .secondary : .primary)
                TagRow {
                    if let cat = category { categoryBadge(for: cat) }
                    if chore.isGardening == true { gardeningBadge }
                    if let item = upkeepStore.item(chore.upkeepItemId) { UpkeepItemBadge(item: item) }
                    if chore.isRepeating { repeatBadge }
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 4) {
                if let label = chore.dueDateLabel {
                    Text(label).font(.caption)
                        .foregroundStyle(chore.isOverdue ? .red : .secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                AssigneeBadges(indices: chore.assignedToMembers)
            }
        }
        .opacity(chore.isCompleted ? 0.6 : 1.0)
        // One element: `.rowTap` wraps the row in a Button, which otherwise
        // reads its children's text run together and drops this summary.
        // The check button and Upkeep link become actions (swipe up/down).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityActions {
            Button(chore.isCompleted ? "Mark not done"
                   : chore.upkeepItemId != nil ? "Log as done" : "Mark done") { toggle() }
            if let item = upkeepStore.item(chore.upkeepItemId) {
                Button("Open \(item.name) in Upkeep") { router.openUpkeepItem(item.id) }
            }
        }
    }

    private func toggle() {
        if !chore.isCompleted, chore.upkeepItemId != nil { router.taskToLog = chore; return }
        if chore.isCompleted {
            choreStore.markIncomplete(chore, householdId: householdId)
        } else {
            choreStore.markComplete(chore, byMemberIndex: appSettings.myMemberIndex, householdId: householdId)
        }
    }

    /// One sentence VoiceOver summary: title, status, due date, assignee.
    private var accessibilitySummary: String {
        var parts = [chore.titleSafe]
        parts.append(chore.isCompleted ? "completed" : "not completed")
        if let cat = category { parts.append(cat.nameSafe) }
        if chore.isGardening == true { parts.append("gardening") }
        if let item = upkeepStore.item(chore.upkeepItemId) { parts.append("for \(item.name)") }
        if chore.isRepeating, let repeats = UpkeepSchedule.repeatLabel(chore, unit: upkeepStore.item(chore.upkeepItemId)?.unit ?? .km) {
            parts.append(repeats.lowercased())
        }
        if let label = chore.dueDateLabel {
            parts.append(chore.isOverdue ? "overdue, was due \(label)" : "due \(label)")
        }
        let indices = chore.assignedToMembers.sorted()
        if indices.isEmpty {
            parts.append("assigned to everyone")
        } else {
            let names = indices.map { appSettings.memberName(at: $0) }.joined(separator: " and ")
            parts.append("assigned to \(names)")
        }
        return parts.joined(separator: ", ")
    }

    private var completionButton: some View {
        Button {
            // Upkeep tasks are finished in the log sheet, so the history gets
            // the odometer, cost and receipt; nothing changes until Save.
            if !chore.isCompleted, chore.upkeepItemId != nil { router.taskToLog = chore; return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            if !prefersReducedMotion {   // the bounce is decoration
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { checkAnimating = true }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                checkAnimating = false
                toggle()
            }
        } label: {
            Image(systemName: chore.isCompleted ? "checkmark.circle.fill" : "circle")
                .font(.title2)
                .foregroundStyle(chore.isCompleted ? .green : .secondary)
                .scaleEffect(checkAnimating ? 1.3 : 1.0)
                .frame(width: 44, height: 44)   // minimum comfortable tap target
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(chore.isCompleted ? "Mark \(chore.titleSafe) incomplete" : "Mark \(chore.titleSafe) complete")
    }

    private func categoryBadge(for cat: CategoryDoc) -> some View {
        let color = Color(hex: cat.colorHex) ?? .gray
        return AppIconLabel(title: cat.nameSafe, icon: cat.iconNameSafe, color: nil, iconFont: .caption2)
            .tagPill(color)
    }

    private var gardeningBadge: some View {
        Image(systemName: "leaf.fill")
            .font(.caption2)
            .foregroundStyle(.green)
            .accessibilityLabel("Gardening chore")
    }

    private var repeatBadge: some View {
        Label(UpkeepSchedule.repeatLabel(chore, unit: upkeepStore.item(chore.upkeepItemId)?.unit ?? .km) ?? "",
              systemImage: "repeat")
            .labelStyle(.tag)
            .font(.caption2).foregroundStyle(.secondary)
            .lineLimit(1)
    }
}
