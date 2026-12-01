// HouseholdDoc.swift
// HouseholdApp
//
// Firestore-backed model for a household — the top-level "group" that owns
// all chores, categories, completions, and shopping items.
// Lives at `/households/{id}`.

import Foundation
import FirebaseFirestore

struct HouseholdDoc: Identifiable, Codable, Hashable {
    @DocumentID var id: String?

    /// User-friendly name e.g. "The Smiths". Optional.
    var name: String?

    /// 6-character invite code (uppercase alphanumeric). Rotated on demand.
    var inviteCode: String

    /// Array of Firebase Auth user UIDs who belong to this household.
    /// Firestore security rules grant read/write access to anyone in this list.
    var memberIds: [String]

    /// UID of the user who created the household (initial "owner").
    var ownerId: String

    var createdAt: Date

    /// Shared member display names. Stored in Firestore so all devices stay in sync.
    var memberNames: [String]?

    /// Signed-in accounts keyed by UID: each phone writes its own email and
    /// which member it is ("I am"), so Settings can show the email beside
    /// each member. Optional for backward compat; other users' emails can't
    /// be looked up from the client any other way.
    var accounts: [String: HouseholdAccount]? = nil

    /// Premium bought by any member, shared with the whole household (one
    /// purchase covers everyone). Written by the buyer's phone from its
    /// StoreKit entitlement; see `HouseholdController.publishPremium`.
    /// Optional for backward compat. Not verified server-side yet: any member
    /// can write it, which is acceptable while the plans are behind the flag
    /// but should move to App Store Server Notifications before relying on it.
    var premium: HouseholdPremium? = nil
}

struct HouseholdPremium: Codable, Hashable {
    var productId: String
    /// nil for the lifetime purchase.
    var expiresAt: Date?
    var purchasedBy: String

    var isLifetime: Bool { expiresAt == nil }
    func isActive(at now: Date = Date()) -> Bool {
        guard let expiresAt else { return true }
        return expiresAt > now
    }
}

struct HouseholdAccount: Codable, Hashable {
    var email: String?
    /// Index into memberNames; nil until that phone picks "I am".
    var memberIndex: Int?
}
