// SubscriptionStore.swift
// HouseholdApp
//
// Free / Premium plans with StoreKit 2, behind SUBSCRIPTIONS_ENABLED
// (project.yml → Info.plist "SubscriptionsEnabled"). While it's off, every
// feature is unlocked and nothing about plans is shown.
//
// Plans (same IDs must exist in App Store Connect; local testing uses
// StoreKit/MapleHome.storekit, attached to the Run scheme):
//   maplehome.premium.monthly   auto-renewing, 1 month    ($2)
//   maplehome.premium.yearly    auto-renewing, 1 year     ($20)
//   maplehome.premium.lifetime  non-consumable, pay once  ($40)
// All are Family Sharing enabled.
//
// Premium covers the whole household: the buyer's phone writes it to the
// household document (HouseholdController.publishPremium), so a partner on
// a different Apple ID gets it too. `hasPremium` = this Apple ID's own
// entitlement OR an active household Premium.

import SwiftUI
import StoreKit

/// What Premium unlocks. The single place to change the Free / Premium split.
enum PremiumFeature: String, Identifiable, CaseIterable {
    case moreTabs, photos, voice, moreMembers

    var id: String { rawValue }

    /// Free plan keeps Chores, Shopping and Settings; the rest are Premium.
    static let freeTabs: Set<AppTab> = [.chores, .shopping, .settings]
    /// Members (people you can assign to) on the free plan.
    static let freeMemberLimit = 2

    var title: String {
        switch self {
        case .moreTabs:    return "Meals, Garden, Packing and Looking For"
        case .photos:      return "Photos on meals, items and plants"
        case .voice:       return "Add things by voice"
        case .moreMembers: return "More than \(Self.freeMemberLimit) people"
        }
    }

    /// Paywall headline when this feature is what was tapped.
    var headline: String {
        switch self {
        case .moreTabs:    return "Unlock Meals, Garden, Packing and Looking For"
        case .photos:      return "Add photos with Premium"
        case .voice:       return "Add things by voice with Premium"
        case .moreMembers: return "Add everyone with Premium"
        }
    }

    var icon: String {
        switch self {
        case .moreTabs:    return "square.grid.2x2.fill"
        case .photos:      return "photo.fill"
        case .voice:       return "mic.fill"
        case .moreMembers: return "person.3.fill"
        }
    }
}

@MainActor
final class SubscriptionStore: ObservableObject {
    static let monthlyID  = "maplehome.premium.monthly"
    static let yearlyID   = "maplehome.premium.yearly"
    static let lifetimeID = "maplehome.premium.lifetime"
    static let allIDs = [monthlyID, yearlyID, lifetimeID]

    static var isEnabled: Bool {
        (Bundle.main.object(forInfoDictionaryKey: "SubscriptionsEnabled") as? String) == "YES"
    }

    /// Loaded products, in display order: monthly, yearly, lifetime.
    @Published private(set) var products: [Product] = []
    @Published private(set) var loadFailed = false
    /// This Apple ID's own active entitlement, if any.
    @Published private(set) var ownEntitlement: HouseholdPremium?
    /// The household's shared Premium (set from the household document).
    @Published var householdPremium: HouseholdPremium?
    @Published private(set) var isPurchasing = false
    @Published var purchaseError: String?

    /// The UID recorded as the buyer when Premium is shared.
    var currentUID: String?

    private var updatesTask: Task<Void, Never>?

    init() {
        guard Self.isEnabled else { return }
        updatesTask = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                await self?.refreshEntitlements()
            }
        }
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    deinit { updatesTask?.cancel() }

    // ── Access ────────────────────────────────────────────────────────────────

    var hasPremium: Bool {
        guard Self.isEnabled else { return true }
        return ownEntitlement != nil || householdPremium?.isActive() == true
    }

    func isUnlocked(_ feature: PremiumFeature) -> Bool { hasPremium }

    func isTabUnlocked(_ tab: AppTab) -> Bool {
        hasPremium || PremiumFeature.freeTabs.contains(tab)
    }

    /// Whether another member can be added under the current plan.
    func canAddMember(currentCount: Int) -> Bool {
        hasPremium || currentCount < PremiumFeature.freeMemberLimit
    }

    /// Premium comes from someone else in the household, not this Apple ID.
    var isSharedByHousehold: Bool {
        ownEntitlement == nil && householdPremium?.isActive() == true
    }

    // ── Products ──────────────────────────────────────────────────────────────

    func loadProducts() async {
        do {
            let loaded = try await Product.products(for: Self.allIDs)
            products = Self.allIDs.compactMap { id in loaded.first { $0.id == id } }
            loadFailed = products.isEmpty
        } catch {
            loadFailed = true
        }
    }

    func product(_ id: String) -> Product? { products.first { $0.id == id } }

    /// "Save 17%" for yearly against twelve months of monthly.
    var yearlySavingsPercent: Int? {
        guard let monthly = product(Self.monthlyID), let yearly = product(Self.yearlyID),
              monthly.price > 0 else { return nil }
        let twelve = monthly.price * 12
        let saving = (twelve - yearly.price) / twelve * 100
        // Via Double: NSDecimalNumber.intValue returns garbage for
        // long-mantissa results like 16.666…; rounded down so it never overstates.
        let percent = Int(NSDecimalNumber(decimal: saving).doubleValue.rounded(.down))
        return percent > 0 ? percent : nil
    }

    // ── Purchase / restore ────────────────────────────────────────────────────

    /// Returns true when the purchase went through.
    func purchase(_ product: Product) async -> Bool {
        purchaseError = nil
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                guard case .verified(let transaction) = verification else {
                    purchaseError = "The App Store couldn't verify that purchase. You haven't been charged twice; try Restore Purchases."
                    return false
                }
                await transaction.finish()
                await refreshEntitlements()
                return true
            case .pending:
                purchaseError = "Your purchase is waiting for approval (for example, Ask to Buy). Premium turns on as soon as it's approved."
                return false
            case .userCancelled:
                return false
            @unknown default:
                return false
            }
        } catch {
            purchaseError = error.localizedDescription
            return false
        }
    }

    /// Restore Purchases: asks the App Store to resync (may prompt sign-in).
    func restore() async {
        purchaseError = nil
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if ownEntitlement == nil {
                purchaseError = "No MapleHome purchases were found for this Apple ID."
            }
        } catch {
            purchaseError = error.localizedDescription
        }
    }

    /// The best current entitlement: lifetime, else the latest-expiring plan.
    func refreshEntitlements() async {
        var best: HouseholdPremium?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil,
                  Self.allIDs.contains(t.productID) else { continue }
            let candidate = HouseholdPremium(productId: t.productID,
                                             expiresAt: t.productType == .nonConsumable ? nil : t.expirationDate,
                                             purchasedBy: currentUID ?? "")
            if candidate.isActive() == false { continue }
            if best == nil || candidate.isLifetime
                || (best?.isLifetime == false && (candidate.expiresAt ?? .distantPast) > (best?.expiresAt ?? .distantPast)) {
                best = candidate
            }
        }
        ownEntitlement = best
    }

    /// Plan name for Settings ("Yearly", "Lifetime").
    static func planName(_ productId: String) -> String {
        switch productId {
        case monthlyID:  return "Monthly"
        case yearlyID:   return "Yearly"
        case lifetimeID: return "Lifetime"
        default:         return "Premium"
        }
    }
}
