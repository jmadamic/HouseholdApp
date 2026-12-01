// StoreKitTests.swift
// Checks the Premium plans end to end against StoreKit/MapleHome.storekit,
// locally (SKTestSession), without App Store Connect.
//
//   xcodebuild test -project HouseholdApp.xcodeproj -scheme HouseholdApp \
//     -destination 'id=<simulator>' -only-testing:HouseholdAppTests

import XCTest
import StoreKit
import StoreKitTest
@testable import HouseholdApp

@MainActor
final class StoreKitTests: XCTestCase {
    private var session: SKTestSession!

    override func setUp() async throws {
        session = try SKTestSession(configurationFileNamed: "MapleHome")
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
    }

    /// Test purchases otherwise stay in the simulator's local StoreKit data,
    /// and the app (same bundle ID) would then think this simulator is Premium.
    override func tearDown() async throws {
        session?.clearTransactions()
    }

    func testPlansAndPrices() async throws {
        let store = SubscriptionStore()
        await store.loadProducts()
        XCTAssertEqual(store.products.map(\.id), SubscriptionStore.allIDs, "monthly, yearly, lifetime, in that order")
        XCTAssertEqual(store.product(SubscriptionStore.monthlyID)?.price, 2)
        XCTAssertEqual(store.product(SubscriptionStore.yearlyID)?.price, 20)
        XCTAssertEqual(store.product(SubscriptionStore.lifetimeID)?.price, 40)
        XCTAssertEqual(store.product(SubscriptionStore.monthlyID)?.subscription?.subscriptionPeriod.unit, .month)
        XCTAssertEqual(store.product(SubscriptionStore.yearlyID)?.subscription?.subscriptionPeriod.unit, .year)
        XCTAssertEqual(store.product(SubscriptionStore.lifetimeID)?.type, .nonConsumable)
        XCTAssertTrue(store.products.allSatisfy(\.isFamilyShareable))
        XCTAssertEqual(store.yearlySavingsPercent, 16, "$20 vs 12 × $2 = $24")
    }

    func testYearlyPurchaseGivesExpiringEntitlement() async throws {
        let store = SubscriptionStore()
        await store.loadProducts()
        await store.refreshEntitlements()
        XCTAssertNil(store.ownEntitlement)
        let ok = await store.purchase(try XCTUnwrap(store.product(SubscriptionStore.yearlyID)))
        XCTAssertTrue(ok, store.purchaseError ?? "")
        let entitlement = try XCTUnwrap(store.ownEntitlement)
        XCTAssertEqual(entitlement.productId, SubscriptionStore.yearlyID)
        XCTAssertNotNil(entitlement.expiresAt)
        XCTAssertTrue(entitlement.isActive())
    }

    func testLifetimeBeatsSubscription() async throws {
        let store = SubscriptionStore()
        await store.loadProducts()
        _ = await store.purchase(try XCTUnwrap(store.product(SubscriptionStore.monthlyID)))
        _ = await store.purchase(try XCTUnwrap(store.product(SubscriptionStore.lifetimeID)))
        let entitlement = try XCTUnwrap(store.ownEntitlement)
        XCTAssertEqual(entitlement.productId, SubscriptionStore.lifetimeID)
        XCTAssertTrue(entitlement.isLifetime)
    }

    func testRefundRemovesEntitlement() async throws {
        let store = SubscriptionStore()
        await store.loadProducts()
        _ = await store.purchase(try XCTUnwrap(store.product(SubscriptionStore.lifetimeID)))
        XCTAssertNotNil(store.ownEntitlement)
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: UInt(transaction.identifier))
        // The refund lands asynchronously (the app hears it via Transaction.updates).
        for _ in 0..<30 where store.ownEntitlement != nil {
            try await Task.sleep(for: .milliseconds(100))
            await store.refreshEntitlements()
        }
        XCTAssertNil(store.ownEntitlement)
    }

    func testHouseholdPremiumSharing() {
        let past = HouseholdPremium(productId: SubscriptionStore.monthlyID,
                                    expiresAt: Date().addingTimeInterval(-60), purchasedBy: "a")
        let future = HouseholdPremium(productId: SubscriptionStore.yearlyID,
                                      expiresAt: Date().addingTimeInterval(86_400), purchasedBy: "b")
        let lifetime = HouseholdPremium(productId: SubscriptionStore.lifetimeID, expiresAt: nil, purchasedBy: "c")
        XCTAssertFalse(past.isActive())
        XCTAssertTrue(future.isActive())
        XCTAssertTrue(lifetime.isActive())
        XCTAssertTrue(lifetime.isLifetime)
    }
}
