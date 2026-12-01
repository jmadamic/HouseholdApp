// SettingsView.swift
// HouseholdApp

import SwiftUI
import AuthenticationServices

struct SettingsView: View {

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var auth:          AuthController
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var shoppingStore: ShoppingStore
    @EnvironmentObject private var mealStore:     MealStore
    @EnvironmentObject private var savedMealStore: SavedMealStore
    @EnvironmentObject private var tripStore:     TripStore
    @EnvironmentObject private var packingStore:  PackingStore
    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var wishStore:     WishStore

    @State private var showingDeleteAlert = false
    @State private var showingAddMember   = false
    @State private var newMemberName      = ""
    @State private var showingLeaveAlert  = false
    @State private var copiedCode         = false
    @State private var showingJoinSheet   = false
    @State private var joinCode           = ""
    @State private var memberToRemove: Int? = nil
    @State private var showingRemoveMemberAlert = false
    @State private var showingSignOutAlert = false
    @State private var showingNewCodeAlert = false
    @State private var showingDeleteAccountAlert = false
    @State private var paywallFeature: PremiumFeature?
    @State private var showingPaywall = false
    @State private var showingManageSubscriptions = false
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack {
            Form {

                // ── Household Members ─────────────────────────────────────────
                Section {
                    ForEach(Array(appSettings.members.enumerated()), id: \.offset) { index, name in
                        memberRow(index: index, name: name)
                    }
                    Button {
                        if subscriptions.canAddMember(currentCount: appSettings.members.count) {
                            newMemberName = ""; showingAddMember = true
                        } else {
                            paywallFeature = .moreMembers; showingPaywall = true
                        }
                    } label: {
                        Label("Add Member", systemImage: "person.badge.plus")
                    }
                    Picker("I am", selection: myMemberBinding) {
                        if !appSettings.hasChosenMember {
                            Text("Not set").tag(Int?.none)
                        }
                        ForEach(Array(appSettings.members.indices), id: \.self) { i in
                            Text(appSettings.memberName(at: i)).tag(Int?.some(i))
                        }
                    }
                } header: {
                    Text("Household Members")
                } footer: {
                    Text(membersFooter)
                }

                // ── Household Sharing ──────────────────────────────────────────
                if let household = householdCtrl.household {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Invite Code")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                Text(household.inviteCode)
                                    .font(.system(.title2, design: .monospaced).weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                            }
                            Spacer()
                            Button {
                                UIPasteboard.general.string = household.inviteCode
                                copiedCode = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedCode = false }
                            } label: {
                                Image(systemName: copiedCode ? "checkmark" : "doc.on.doc")
                                    .foregroundStyle(copiedCode ? Color.green : Color.accentColor)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(copiedCode ? "Invite code copied" : "Copy invite code")
                        }
                        .padding(.vertical, 4)

                        ShareLink(item: InviteLink.url(for: household.inviteCode),
                                  message: Text(InviteLink.message(for: household.inviteCode))) {
                            Label("Send Invite Link", systemImage: "square.and.arrow.up")
                        }

                        Text(household.memberIds.count == 1
                             ? "Only this phone has joined so far"
                             : "\(household.memberIds.count) accounts have joined")
                            .font(.caption).foregroundStyle(.secondary)

                        Button { showingNewCodeAlert = true } label: {
                            Label("New Invite Code", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(householdCtrl.isBusy)
                        Button { joinCode = ""; showingJoinSheet = true } label: {
                            Label("Join a Different Household", systemImage: "person.badge.plus")
                        }
                        Button(role: .destructive) { showingLeaveAlert = true } label: {
                            Label("Leave Household", systemImage: "rectangle.portrait.and.arrow.right")
                                .foregroundStyle(.red)
                        }
                    } header: {
                        Text("Household Sharing")
                    } footer: {
                        Text("Share your invite code with others so they can join. Anyone with the code can see and change everything here, so get a new code if it reaches someone it shouldn't. Or join someone else's household with their code.")
                    }
                }

                // ── Account ────────────────────────────────────────────────────
                Section {
                    if auth.isAnonymous {
                        if AuthController.isAppleSignInAvailable {
                            SignInWithAppleButton(.signIn) { request in
                                auth.prepareAppleRequest(request)
                            } onCompletion: { result in
                                Task { await auth.completeAppleSignIn(result) }
                            }
                            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                            .frame(height: 44)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                        }
                        Button {
                            Task { await auth.signInWithGoogle() }
                        } label: {
                            Label("Sign in with Google", systemImage: "person.crop.circle.badge.checkmark")
                        }
                    } else {
                        if let email = auth.email {
                            LabeledContent("Signed in as", value: email)
                        }
                        if let name = auth.signInProviderName {
                            LabeledContent("Using", value: name)
                        }
                        Button(role: .destructive) { showingSignOutAlert = true } label: {
                            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                    }
                } header: {
                    Text("Account")
                } footer: {
                    if auth.isAnonymous {
                        Text("You're using a guest account. Sign in to keep this household if you change or reset your phone.")
                    }
                }

                // ── Premium ────────────────────────────────────────────────────
                if SubscriptionStore.isEnabled {
                    Section {
                        LabeledContent("Plan", value: planSummary)
                        if subscriptions.ownEntitlement != nil {
                            if subscriptions.ownEntitlement?.isLifetime == false {
                                Button("Manage Subscription") { showingManageSubscriptions = true }
                            }
                        } else if !subscriptions.hasPremium {
                            Button {
                                paywallFeature = nil; showingPaywall = true
                            } label: {
                                Label("See Premium Plans", systemImage: "star.fill")
                            }
                        }
                        Button("Restore Purchases") { Task { await subscriptions.restore() } }
                    } header: {
                        Text("MapleHome Premium")
                    } footer: {
                        Text(planFooter)
                    }
                }

                // ── Privacy ────────────────────────────────────────────────────
                Section {
                    Link(destination: Self.privacyPolicyURL) {
                        Label("Privacy Policy", systemImage: "hand.raised")
                    }
                    Link(destination: Self.supportURL) {
                        Label("Help & Support", systemImage: "questionmark.circle")
                    }
                    Button(role: .destructive) { showingDeleteAccountAlert = true } label: {
                        Label("Delete Account", systemImage: "person.crop.circle.badge.xmark")
                            .foregroundStyle(.red)
                    }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text(deleteAccountFooter)
                }

                // ── Notifications + bottom bar order ───────────────────────────
                Section {
                    NavigationLink {
                        NotificationSettingsView()
                    } label: {
                        Label("Notifications", systemImage: "bell.badge")
                    }
                    NavigationLink {
                        BottomBarOrderView()
                    } label: {
                        Label("Tabs", systemImage: "rectangle.split.3x1")
                    }
                }

                // ── Data summary ───────────────────────────────────────────────
                Section("Data") {
                    LabeledContent("Chores",    value: "\(choreStore.chores.count)")
                    LabeledContent("Shopping",  value: "\(shoppingStore.items.count)")
                    LabeledContent("Meals",     value: "\(mealStore.meals.count)")
                    LabeledContent("Trips",     value: "\(tripStore.trips.count)")
                    LabeledContent("Looking For", value: "\(wishStore.wishes.count)")
                    LabeledContent("Completed", value: "\(choreStore.chores.filter(\.isCompleted).count)")
                    LabeledContent("Purchased", value: "\(shoppingStore.items.filter(\.isPurchased).count)")
                }

                // ── Appearance ─────────────────────────────────────────────────
                Section("Appearance") {
                    Picker(selection: $appSettings.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Label(mode.rawValue, systemImage: mode.icon).tag(mode)
                        }
                    } label: {
                        Label("Theme", systemImage: appSettings.appearance.icon)
                    }
                    .pickerStyle(.menu)
                }

                // ── About ──────────────────────────────────────────────────────
                Section("About") {
                    LabeledContent("Version") {
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundStyle(.secondary)
                    }
                }

                // ── Danger zone ────────────────────────────────────────────────
                Section {
                    Button(role: .destructive) { showingDeleteAlert = true } label: {
                        Label("Delete All Data", systemImage: "trash").foregroundStyle(.red)
                    }
                } header: {
                    Text("Danger Zone")
                } footer: {
                    Text("Deletes everything in every tab, for everyone in the household. Categories, members and settings are kept.")
                }
            }
            .navigationTitle("Settings")
            .alert("Delete All Data?", isPresented: $showingDeleteAlert) {
                Button("Delete Everything", role: .destructive, action: deleteAll)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes every chore, shopping item, meal, saved meal, trip, packing list, garden plant and Looking For item, for everyone in the household. It can't be undone.")
            }
            .alert("Leave Household?", isPresented: $showingLeaveAlert) {
                Button("Leave", role: .destructive) {
                    Task { await householdCtrl.leaveHousehold() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(leaveMessage)
            }
            .alert("Sign Out?", isPresented: $showingSignOutAlert) {
                Button("Sign Out", role: .destructive) { auth.signOut() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This phone will switch to a new, empty household. Nothing is deleted: sign in again with the same \(auth.signInProviderName ?? "") account to come back to this one.")
            }
            .paywall(isPresented: $showingPaywall, feature: paywallFeature)
            .manageSubscriptionsSheet(isPresented: $showingManageSubscriptions)
            .alert("Purchase", isPresented: purchaseErrorBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(subscriptions.purchaseError ?? "")
            }
            .alert("Delete Your Account?", isPresented: $showingDeleteAccountAlert) {
                Button("Delete Account", role: .destructive) {
                    Task { _ = await auth.deleteAccount(households: householdCtrl) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(deleteAccountMessage)
            }
            .alert("Get a New Invite Code?", isPresented: $showingNewCodeAlert) {
                Button("New Code") { Task { await householdCtrl.rotateInviteCode() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The current code stops working straight away. Everyone who has already joined stays in the household.")
            }
            .alert("Something Went Wrong", isPresented: errorBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(householdCtrl.errorMessage ?? auth.errorMessage ?? "")
            }
            .alert("Remove Member?", isPresented: $showingRemoveMemberAlert, presenting: memberToRemove) { index in
                Button("Remove", role: .destructive) { removeMember(at: index) }
                Button("Cancel", role: .cancel) {}
            } message: { index in
                let count = assignedCount(to: index)
                let name = appSettings.memberName(at: index)
                Text(count == 0
                     ? "\(name) has nothing assigned. Everyone else keeps their items."
                     : "\(name) is assigned to \(count) item\(count == 1 ? "" : "s"). Items only for \(name) will be shared with Everyone. Everyone else keeps their items.")
            }
            .alert("Add Member", isPresented: $showingAddMember) {
                TextField("Name", text: $newMemberName)
                Button("Add") {
                    let t = newMemberName.trimmingCharacters(in: .whitespaces)
                    if !t.isEmpty { appSettings.addMember(t) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Enter the name for the new household member.")
            }
            .alert("Join a Household", isPresented: $showingJoinSheet) {
                TextField("Invite code", text: $joinCode)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                Button("Join") {
                    Task { await householdCtrl.joinHousehold(code: joinCode) }
                }
                Button("Cancel", role: .cancel) { joinCode = "" }
            } message: {
                Text("Enter the invite code from the other person's Settings screen.")
            }
        }
    }

    // ── Subviews ───────────────────────────────────────────────────────────────

    @ViewBuilder
    private func memberRow(index: Int, name: String) -> some View {
        HStack(spacing: 12) {
            Circle().fill(appSettings.memberColor(at: index)).frame(width: 28, height: 28)
                .overlay(Image(systemName: "person.fill").font(.caption).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 2) {
                Text("Member \(index + 1)").font(.subheadline).foregroundStyle(.secondary)
                TextField("Name", text: memberBinding(at: index)).font(.body)
                let emails = accountEmails(forMember: index)
                if !emails.isEmpty {
                    Text(emails.joined(separator: ", "))
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            if appSettings.members.count > 1 && index >= 2 {
                Button(role: .destructive) { memberToRemove = index; showingRemoveMemberAlert = true } label: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(name)")
            }
        }
        .padding(.vertical, 2)
    }

    /// Emails of the accounts that picked this member under "I am".
    private func accountEmails(forMember index: Int) -> [String] {
        (householdCtrl.household?.accounts ?? [:]).values
            .filter { $0.memberIndex == index }
            .compactMap(\.email).sorted()
    }

    private var membersFooter: String {
        var text = "Names appear in assignment pickers and sync across all devices in your household. Each person's email shows once they pick themselves under “I am” on their own phone."
        let count = appSettings.members.count
        let unlinked = (householdCtrl.household?.accounts ?? [:]).values
            .filter { ($0.memberIndex ?? count) >= count }
            .compactMap(\.email).sorted()
        if !unlinked.isEmpty {
            text += "\n\nNot linked to a member yet: " + unlinked.joined(separator: ", ")
        }
        return text
    }

    /// Leaving as the last account deletes the household, so say so.
    private var leaveMessage: String {
        (householdCtrl.household?.memberIds.count ?? 0) <= 1
            ? "You're the only account in this household, so leaving permanently deletes it and everything in it. This can't be undone."
            : "This phone will lose access to everything in this household. The others keep it, and you can rejoin with the invite code."
    }

    private var planSummary: String {
        if let own = subscriptions.ownEntitlement {
            let name = SubscriptionStore.planName(own.productId)
            guard let end = own.expiresAt else { return "Premium · \(name)" }
            return "Premium · \(name), renews \(end.formatted(date: .abbreviated, time: .omitted))"
        }
        if subscriptions.isSharedByHousehold { return "Premium · Shared" }
        return "Free"
    }

    private var planFooter: String {
        if subscriptions.isSharedByHousehold {
            return "Someone in your household has Premium, so it's on for everyone here."
        }
        if subscriptions.ownEntitlement != nil {
            return "Your Premium is shared with everyone in this household."
        }
        return "Free includes Chores, Shopping, reminders and up to \(PremiumFeature.freeMemberLimit) people. Premium adds Meals, Garden, Packing, Looking For, photos, voice and more people, for the whole household."
    }

    private var purchaseErrorBinding: Binding<Bool> {
        Binding(get: { subscriptions.purchaseError != nil && !showingPaywall },
                set: { if !$0 { subscriptions.purchaseError = nil } })
    }

    static let privacyPolicyURL = URL(string: "https://jmadamic.github.io/HouseholdApp/privacy.html")!
    static let supportURL       = URL(string: "https://jmadamic.github.io/HouseholdApp/support.html")!

    private var deleteAccountFooter: String {
        auth.isAnonymous
            ? "Deletes this phone's guest account and removes it from the household."
            : "Deletes your account and removes it from the household. You'll confirm with \(auth.signInProviderName ?? "your sign-in") first."
    }

    /// Being the only account means the household goes too, so say so.
    private var deleteAccountMessage: String {
        let alone = (householdCtrl.household?.memberIds.count ?? 0) <= 1
        let household = alone
            ? "You're the only account in this household, so it and everything in it will be permanently deleted."
            : "You'll be removed from this household. Everything in it stays for the others, including what you added."
        return household + " Settings and photos saved on this phone are cleared too, and the app starts over with a new, empty household. This can't be undone."
    }

    /// Shows errors from joining, leaving, changing the code, or signing in,
    /// which were previously set but never displayed here.
    private var errorBinding: Binding<Bool> {
        Binding(
            get: { householdCtrl.errorMessage != nil || auth.errorMessage != nil },
            set: { if !$0 { householdCtrl.errorMessage = nil; auth.errorMessage = nil } }
        )
    }

    private var myMemberBinding: Binding<Int?> {
        Binding(
            get: { appSettings.hasChosenMember ? appSettings.myMemberIndex : nil },
            set: { if let i = $0 { appSettings.myMemberIndex = i } }
        )
    }

    private func memberBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { appSettings.memberName(at: index) },
            set: { appSettings.renameMember(at: index, to: $0) }
        )
    }

    // ── Actions ────────────────────────────────────────────────────────────────

    /// Chores, shopping items, meals, and wishes assigned to the member at `index`.
    private func assignedCount(to index: Int) -> Int {
        choreStore.chores.filter { $0.assignedToMembers.contains(index) }.count
            + shoppingStore.items.filter { $0.assignedToMembers.contains(index) }.count
            + mealStore.meals.filter { $0.assignedToMembers.contains(index) }.count
            + wishStore.wishes.filter { $0.assignedToMembers.contains(index) }.count
    }

    /// Assignments are stored as member indices, so removing a member would
    /// silently hand everyone after them the previous person's items. Remap
    /// every stored index first (drop the removed one, shift later ones down),
    /// then remove the name.
    private func removeMember(at removed: Int) {
        guard let hid = householdCtrl.household?.id else { return }
        func remap(_ indices: [Int]) -> [Int] {
            indices.filter { $0 != removed }.map { $0 > removed ? $0 - 1 : $0 }
        }
        for var chore in choreStore.chores {
            let assigned = remap(chore.assignedToMembers), done = remap(chore.completedByMembers)
            guard assigned != chore.assignedToMembers || done != chore.completedByMembers else { continue }
            chore.assignedToMembers = assigned
            chore.completedByMembers = done
            choreStore.save(chore, householdId: hid)
        }
        for var item in shoppingStore.items {
            let assigned = remap(item.assignedToMembers)
            guard assigned != item.assignedToMembers else { continue }
            item.assignedToMembers = assigned
            shoppingStore.save(item, householdId: hid)
        }
        for var meal in mealStore.meals {
            let assigned = remap(meal.assignedToMembers)
            guard assigned != meal.assignedToMembers else { continue }
            meal.assignedToMembers = assigned
            mealStore.save(meal, householdId: hid)
        }
        for var wish in wishStore.wishes {
            let assigned = remap(wish.assignedToMembers)
            let notes = wish.notes.map { note -> WishNote in
                var n = note
                if n.authorMemberIndex == removed { n.authorMemberIndex = AppSettings.formerMemberIndex }
                else if n.authorMemberIndex > removed && n.authorMemberIndex != AppSettings.formerMemberIndex {
                    n.authorMemberIndex -= 1
                }
                return n
            }
            guard assigned != wish.assignedToMembers || notes != wish.notes else { continue }
            wish.assignedToMembers = assigned
            wish.notes = notes
            wishStore.save(wish, householdId: hid)
        }
        if appSettings.hasChosenMember {
            if appSettings.myMemberIndex == removed { appSettings.clearMyMember() }
            else if appSettings.myMemberIndex > removed { appSettings.myMemberIndex -= 1 }
        }
        householdCtrl.remapAccounts(afterRemovingMember: removed)
        appSettings.removeMember(at: removed)
    }

    private func deleteAll() {
        guard let hid = householdCtrl.household?.id else { return }
        choreStore.chores.forEach   { choreStore.delete($0,    householdId: hid) }
        shoppingStore.items.forEach { shoppingStore.delete($0, householdId: hid) }
        mealStore.meals.forEach     { mealStore.delete($0,     householdId: hid) }
        savedMealStore.savedMeals.forEach { savedMealStore.delete($0, householdId: hid) }
        tripStore.trips.forEach     { tripStore.delete($0,     householdId: hid) }
        packingStore.items.forEach  { packingStore.delete($0,  householdId: hid) }
        gardenStore.plants.forEach  { gardenStore.delete($0,   householdId: hid) }
        wishStore.wishes.forEach    { wishStore.delete($0,     householdId: hid) }
    }
}

/// Which tabs show in the bottom bar, and their left-to-right order. Always in
/// edit mode, because an EditButton in a Form section header left the drag
/// handles hidden.
private struct BottomBarOrderView: View {
    @EnvironmentObject private var appSettings: AppSettings

    var body: some View {
        List {
            Section {
                ForEach(appSettings.tabOrder) { tab in
                    TabToggleRow(tab: tab)
                }
                .onMove { appSettings.moveTab(from: $0, to: $1) }
            } footer: {
                Text("Turn off the tabs you don't use; their lists stay saved and keep syncing for everyone else. Drag to set the order, left to right. The bar shows five at a time; use its arrows or swipe it to reach the rest. These choices are for this phone only.")
            }
        }
        .environment(\.editMode, .constant(.active))
        .navigationTitle("Tabs")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One tab with a show/hide switch. Settings can't be turned off. Shared with
/// the first-launch welcome.
struct TabToggleRow: View {
    @EnvironmentObject private var appSettings: AppSettings
    let tab: AppTab

    var body: some View {
        Toggle(isOn: Binding(
            get: { !appSettings.isTabHidden(tab) },
            set: { appSettings.setTab(tab, hidden: !$0) }
        )) {
            HStack(spacing: 12) {
                Image(systemName: tab.icon)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tab.label)
                    Text(tab.summary).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .tint(.accentColor)
        .disabled(tab == .settings)
    }
}
