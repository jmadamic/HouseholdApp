// PaywallView.swift
// HouseholdApp
//
// The plans sheet: Free vs Premium, Monthly / Yearly / Lifetime, Restore,
// and the auto-renewal terms App Review requires next to the buy button.
// Shown only when SubscriptionStore.isEnabled.

import SwiftUI
import StoreKit

struct PaywallView: View {
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @Environment(\.dismiss) private var dismiss

    /// What the person tried to use, for the headline. nil = opened from Settings.
    var feature: PremiumFeature? = nil

    @State private var selectedID = SubscriptionStore.yearlyID

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    features
                    plans
                    footerLinks
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) { buyBar }
            .navigationTitle("MapleHome Premium")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not Now") { dismiss() }
                }
            }
            .alert("Purchase", isPresented: errorBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(subscriptions.purchaseError ?? "")
            }
            .task {
                if subscriptions.products.isEmpty { await subscriptions.loadProducts() }
            }
            .onChange(of: subscriptions.hasPremium) { _, has in
                if has { dismiss() }
            }
        }
    }

    // ── Sections ──────────────────────────────────────────────────────────────

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "star.fill")
                .font(.largeTitle)
                .foregroundStyle(Color.accentColor)
                .frame(width: 64, height: 64)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                .accessibilityHidden(true)
            Text(feature?.headline ?? "Get more from MapleHome")
                .font(.title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("One purchase covers everyone in your household.")
                .font(.body).foregroundStyle(.secondary)
        }
    }

    private var features: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("PREMIUM").font(.footnote).foregroundStyle(.secondary).padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(PremiumFeature.allCases) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: item.icon)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 28)
                            .accessibilityHidden(true)
                        Text(item.title)
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            Text("Free always includes Chores, Shopping, reminders, sharing with your household and up to \(PremiumFeature.freeMemberLimit) people.")
                .font(.footnote).foregroundStyle(.secondary)
                .padding(.top, 6)
        }
    }

    @ViewBuilder
    private var plans: some View {
        if subscriptions.products.isEmpty {
            VStack(spacing: 8) {
                if subscriptions.loadFailed {
                    Text("Plans couldn't be loaded. Check your connection and try again.")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Try Again") { Task { await subscriptions.loadProducts() } }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            VStack(spacing: 10) {
                ForEach(subscriptions.products) { product in
                    planRow(product)
                }
            }
        }
    }

    private func planRow(_ product: Product) -> some View {
        let selected = product.id == selectedID
        return Button { selectedID = product.id } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(SubscriptionStore.planName(product.id)).font(.headline)
                        if let badge = badge(for: product) {
                            Text(badge)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                    }
                    Text(detail(for: product)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(product.displayPrice).font(.headline)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func badge(for product: Product) -> String? {
        switch product.id {
        case SubscriptionStore.yearlyID:
            return subscriptions.yearlySavingsPercent.map { "Save \($0)%" }
        case SubscriptionStore.lifetimeID:
            return "Pay once"
        default:
            return nil
        }
    }

    private func detail(for product: Product) -> String {
        switch product.id {
        case SubscriptionStore.monthlyID:  return "\(product.displayPrice) a month, renews monthly"
        case SubscriptionStore.yearlyID:   return "\(product.displayPrice) a year, renews yearly"
        case SubscriptionStore.lifetimeID: return "One payment, Premium for good"
        default:                           return product.description
        }
    }

    private var footerLinks: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button("Restore Purchases") { Task { await subscriptions.restore() } }
                .font(.subheadline)
            Text("Monthly and Yearly renew automatically until cancelled. Cancel at least 24 hours before the end of a period to avoid the next charge, in the iPhone's Settings → your name → Subscriptions. Payment is charged to your Apple ID. Lifetime is a one-time purchase. Family Sharing is supported.")
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 16) {
                Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Link("Privacy Policy", destination: SettingsView.privacyPolicyURL)
            }
            .font(.caption)
        }
    }

    private var buyBar: some View {
        let product = subscriptions.product(selectedID)
        return VStack(spacing: 6) {
            Button {
                guard let product else { return }
                Task { if await subscriptions.purchase(product) { dismiss() } }
            } label: {
                Group {
                    if subscriptions.isPurchasing {
                        ProgressView()
                    } else {
                        Text(buyTitle(product)).font(.headline)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .disabled(product == nil || subscriptions.isPurchasing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }

    private func buyTitle(_ product: Product?) -> String {
        guard let product else { return "Continue" }
        switch product.id {
        case SubscriptionStore.lifetimeID: return "Buy Lifetime for \(product.displayPrice)"
        case SubscriptionStore.yearlyID:   return "Subscribe for \(product.displayPrice) a year"
        default:                           return "Subscribe for \(product.displayPrice) a month"
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { subscriptions.purchaseError != nil },
                set: { if !$0 { subscriptions.purchaseError = nil } })
    }
}

/// Shown in place of a Premium tab's content on the free plan.
struct PremiumLockedView: View {
    let tab: AppTab
    @State private var showingPaywall = false

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("\(tab.label) is Premium", systemImage: tab.icon)
            } description: {
                Text("\(tab.summary). Premium unlocks it for everyone in your household.")
            } actions: {
                Button("See Plans") { showingPaywall = true }
                    .buttonStyle(.borderedProminent)
            }
            .navigationTitle(tab.label)
        }
        .paywall(isPresented: $showingPaywall, feature: .moreTabs)
    }
}

extension View {
    /// Presents the plans sheet. Attach it where the locked action lives
    /// (sheets can't present over RootView's own sheets).
    func paywall(isPresented: Binding<Bool>, feature: PremiumFeature? = nil) -> some View {
        sheet(isPresented: isPresented) { PaywallView(feature: feature) }
    }
}
