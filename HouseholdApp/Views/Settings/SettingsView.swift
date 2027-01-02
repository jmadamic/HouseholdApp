// SettingsView.swift
// HouseholdApp
//
// Settings is a short list of areas, each opening its own page (like the
// Garmin Connect app): a profile row, then Household, Account, App, Data and
// Support groups. Each page owns its own controls AND its own alerts/sheets:
// an alert attached to the root list doesn't reliably present while a page
// is pushed on top of it.
//
//   Profile row        → Account
//   Household Members  → names, "I am", add/remove (MembersSettingsPage)
//   Household Sharing  → invite code/link, join, leave (SharingSettingsPage)
//   Account            → sign in/out, privacy policy, Delete Account
//   MapleHome Premium  → plan, manage, restore (only with SUBSCRIPTIONS_ENABLED)
//   Notifications      → NotificationSettingsView
//   Tabs               → BottomBarOrderView
//   Appearance         → theme
//   Your Data          → counts, Delete All Data
//   Help & Support     → web page
//   About              → version

import SwiftUI
import AuthenticationServices

struct SettingsView: View {
    static let privacyPolicyURL = URL(string: "https://jmadamic.github.io/HouseholdApp/privacy.html")!
    static let supportURL       = URL(string: "https://jmadamic.github.io/HouseholdApp/support.html")!

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var auth:          AuthController
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var shoppingStore: ShoppingStore
    @EnvironmentObject private var mealStore:     MealStore
    @EnvironmentObject private var tripStore:     TripStore
    @EnvironmentObject private var wishStore:     WishStore
    @EnvironmentObject private var upkeepStore:   UpkeepStore

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { AccountSettingsPage() } label: { profileRow }
                }

                Section("Household") {
                    NavigationLink { MembersSettingsPage() } label: {
                        SettingsRow(icon: "person.2.fill", color: .blue, title: "Household Members",
                                    subtitle: appSettings.members.joined(separator: ", "))
                    }
                    if let household = householdCtrl.household {
                        NavigationLink { SharingSettingsPage() } label: {
                            SettingsRow(icon: "link", color: .green, title: "Household Sharing",
                                        subtitle: "Code \(household.inviteCode) · \(joinedText(household.memberIds.count))")
                        }
                    }
                }

                Section("Account") {
                    NavigationLink { AccountSettingsPage() } label: {
                        SettingsRow(icon: "person.crop.circle.fill", color: .indigo, title: "Account",
                                    subtitle: "Sign-in, privacy, delete account")
                    }
                    if SubscriptionStore.isEnabled {
                        NavigationLink { PremiumSettingsPage() } label: {
                            SettingsRow(icon: "star.fill", color: .orange, title: "MapleHome Premium",
                                        value: subscriptions.hasPremium ? "Premium" : "Free")
                        }
                    }
                }

                Section("App") {
                    NavigationLink { NotificationSettingsView() } label: {
                        SettingsRow(icon: "bell.badge.fill", color: .red, title: "Notifications",
                                    subtitle: "Reminders and when they arrive")
                    }
                    NavigationLink { BottomBarOrderView() } label: {
                        SettingsRow(icon: "rectangle.split.3x1.fill", color: .teal, title: "Tabs",
                                    value: "\(appSettings.visibleTabs.count) shown")
                    }
                    NavigationLink { AppearanceSettingsPage() } label: {
                        SettingsRow(icon: appSettings.appearance.icon, color: .purple, title: "Appearance",
                                    value: appSettings.appearance.rawValue)
                    }
                }

                Section("Data") {
                    NavigationLink { DataSettingsPage() } label: {
                        SettingsRow(icon: "tray.full.fill", color: .gray, title: "Your Data",
                                    value: "\(itemCount) items")
                    }
                }

                Section("Support") {
                    NavigationLink { GuideListView() } label: {
                        SettingsRow(icon: "book.fill", color: .teal, title: "How-To Guides",
                                    subtitle: "What each tab does and how to use it")
                    }
                    Link(destination: Self.supportURL) {
                        HStack {
                            SettingsRow(icon: "questionmark.circle.fill", color: .accentColor, title: "Help & Support")
                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .foregroundStyle(.primary)
                    .accessibilityHint("Opens the support website")
                    NavigationLink { AboutSettingsPage() } label: {
                        SettingsRow(icon: "info.circle.fill", color: .gray, title: "About",
                                    value: AboutSettingsPage.version)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Settings")
            .settingsErrorAlert()
        }
    }

    // ── Profile row ───────────────────────────────────────────────────────────

    private var profileRow: some View {
        HStack(spacing: 14) {
            let index = appSettings.hasChosenMember ? appSettings.myMemberIndex : nil
            let color = index.map { appSettings.memberColor(at: $0) } ?? Color.accentColor
            Group {
                if let index {
                    Text(appSettings.memberInitials(at: index)).font(.title3.weight(.semibold))
                } else {
                    Image(systemName: "house.fill").font(.title3)
                }
            }
            .readableText(color, wash: 0.12)   // initials are text: keep 4.5:1
            .frame(width: 52, height: 52)
            .background(color.opacity(0.12), in: Circle())
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(index.map { appSettings.memberName(at: $0) } ?? "Your Household")
                    .font(.title3.weight(.semibold))
                Text(accountLine).font(.subheadline).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var accountLine: String {
        if auth.isAnonymous { return "Guest account · not signed in" }
        let provider = auth.signInProviderName.map { " · \($0)" } ?? ""
        return (auth.email ?? "Signed in") + provider
    }

    private func joinedText(_ count: Int) -> String {
        count == 1 ? "only this phone" : "\(count) accounts"
    }

    private var itemCount: Int {
        choreStore.chores.count + shoppingStore.items.count + mealStore.meals.count
            + tripStore.trips.count + wishStore.wishes.count + upkeepStore.items.count
    }
}

// MARK: - Row

/// One Settings area: an icon tile (12% wash of its color, full-color glyph),
/// a title, and either a one-line subtitle under it or a value on the right.
struct SettingsRow: View {
    let icon: String
    let color: Color
    let title: String
    var subtitle: String? = nil
    var value: String? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(color)
                .frame(width: 32, height: 32)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.tail)
                }
            }
            Spacer(minLength: 8)
            if let value {
                Text(value).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Shared error alert

/// Errors from joining, leaving, changing the code, or signing in. Every
/// page carries it, since the page on screen is the one that can present.
private struct SettingsErrorAlert: ViewModifier {
    @EnvironmentObject private var auth: AuthController
    @EnvironmentObject private var householdCtrl: HouseholdController

    func body(content: Content) -> some View {
        content.alert("Something Went Wrong", isPresented: binding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(householdCtrl.errorMessage ?? auth.errorMessage ?? "")
        }
    }

    private var binding: Binding<Bool> {
        Binding(
            get: { householdCtrl.errorMessage != nil || auth.errorMessage != nil },
            set: { if !$0 { householdCtrl.errorMessage = nil; auth.errorMessage = nil } }
        )
    }
}

private extension View {
    func settingsErrorAlert() -> some View { modifier(SettingsErrorAlert()) }
}

// MARK: - Household Members

private struct MembersSettingsPage: View {
    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @EnvironmentObject private var choreStore:    ChoreStore
    @EnvironmentObject private var shoppingStore: ShoppingStore
    @EnvironmentObject private var mealStore:     MealStore
    @EnvironmentObject private var wishStore:     WishStore

    @State private var showingAddMember = false
    @State private var newMemberName = ""
    @State private var memberToRemove: Int? = nil
    @State private var showingRemoveMemberAlert = false
    @State private var showingPaywall = false

    var body: some View {
        Form {
            Section {
                ForEach(Array(appSettings.members.enumerated()), id: \.offset) { index, name in
                    memberRow(index: index, name: name)
                }
                Button {
                    if subscriptions.canAddMember(currentCount: appSettings.members.count) {
                        newMemberName = ""; showingAddMember = true
                    } else {
                        showingPaywall = true
                    }
                } label: {
                    Label("Add Member", systemImage: "person.badge.plus")
                }
            } footer: {
                Text(membersFooter)
            }

            Section {
                Picker("I am", selection: myMemberBinding) {
                    if !appSettings.hasChosenMember {
                        Text("Not set").tag(Int?.none)
                    }
                    ForEach(Array(appSettings.members.indices), id: \.self) { i in
                        Text(appSettings.memberName(at: i)).tag(Int?.some(i))
                    }
                }
            } footer: {
                Text("Which member is you on this phone. Sets whose reminders you get and who your notes are from.")
            }
        }
        .navigationTitle("Household Members")
        .navigationBarTitleDisplayMode(.inline)
        .paywall(isPresented: $showingPaywall, feature: .moreMembers)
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
        .settingsErrorAlert()
    }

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
}

// MARK: - Household Sharing

private struct SharingSettingsPage: View {
    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var householdCtrl: HouseholdController

    @State private var copiedCode = false
    @State private var showingNewCodeAlert = false
    @State private var showingJoinSheet = false
    @State private var joinCode = ""
    @State private var showingLeaveAlert = false
    @State private var accountToRemove: String? = nil
    @State private var showingRemoveAccountAlert = false

    var body: some View {
        Form {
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
                    Button { showingNewCodeAlert = true } label: {
                        Label("New Invite Code", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .disabled(householdCtrl.isBusy)
                } header: {
                    Text(household.memberIds.count == 1
                         ? "Only this phone has joined so far"
                         : "\(household.memberIds.count) accounts have joined")
                } footer: {
                    Text("Share your invite code or link with the people you live with. Anyone with the code can see and change everything here, so get a new code if it reaches someone it shouldn't.")
                }

                if householdCtrl.canRemoveAccounts, !householdCtrl.otherAccountIds.isEmpty {
                    Section {
                        ForEach(householdCtrl.otherAccountIds, id: \.self) { accountRow($0) }
                    } header: {
                        Text("Other accounts")
                    } footer: {
                        Text("You created this household, so you can remove an account from it. The invite code changes when you do.")
                    }
                }

                Section {
                    Button { joinCode = ""; showingJoinSheet = true } label: {
                        Label("Join a Different Household", systemImage: "person.badge.plus")
                    }
                    Button(role: .destructive) { showingLeaveAlert = true } label: {
                        Label("Leave Household", systemImage: "rectangle.portrait.and.arrow.right")
                            .foregroundStyle(.red)
                    }
                } footer: {
                    Text("Join someone else's household with their code, or leave this one.")
                }
            }
        }
        .navigationTitle("Household Sharing")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Get a New Invite Code?", isPresented: $showingNewCodeAlert) {
            Button("New Code") { Task { await householdCtrl.rotateInviteCode() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current code stops working straight away. Everyone who has already joined stays in the household.")
        }
        .alert("Remove Account?", isPresented: $showingRemoveAccountAlert, presenting: accountToRemove) { uid in
            Button("Remove", role: .destructive) { Task { await householdCtrl.removeAccount(uid) } }
            Button("Cancel", role: .cancel) {}
        } message: { uid in
            Text("\(accountName(uid)) loses access to everything here straight away. What they added stays, and so does their name in Household Members. The invite code changes, so they can't rejoin unless you send them the new one.")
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
            Text("Enter the invite code from the other person's Settings → Household Sharing.")
        }
        .alert("Leave Household?", isPresented: $showingLeaveAlert) {
            Button("Leave", role: .destructive) {
                Task { await householdCtrl.leaveHousehold() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(leaveMessage)
        }
        .settingsErrorAlert()
    }

    private func accountRow(_ uid: String) -> some View {
        let email = householdCtrl.household?.accounts?[uid]?.email
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(accountName(uid))
                if let email, email != accountName(uid) {
                    Text(email).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            Button(role: .destructive) { accountToRemove = uid; showingRemoveAccountAlert = true } label: {
                Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(householdCtrl.isBusy)
            .accessibilityLabel("Remove \(accountName(uid)) from this household")
        }
    }

    /// The member they picked under "I am", else their email. A guest who
    /// picked nothing has neither.
    private func accountName(_ uid: String) -> String {
        let account = householdCtrl.household?.accounts?[uid]
        if let index = account?.memberIndex, index < appSettings.members.count { return appSettings.memberName(at: index) }
        return account?.email ?? "Guest account"
    }

    /// Leaving as the last account deletes the household, so say so.
    private var leaveMessage: String {
        (householdCtrl.household?.memberIds.count ?? 0) <= 1
            ? "You're the only account in this household, so leaving permanently deletes it and everything in it. This can't be undone."
            : "This phone will lose access to everything in this household. The others keep it, and you can rejoin with the invite code."
    }
}

// MARK: - Account

private struct AccountSettingsPage: View {
    @EnvironmentObject private var auth:          AuthController
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var ads:           AdsController
    @Environment(\.colorScheme) private var colorScheme

    @State private var showingSignOutAlert = false
    @State private var showingDeleteAccountAlert = false

    var body: some View {
        Form {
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
                Text("Sign-In")
            } footer: {
                if auth.isAnonymous {
                    Text("You're using a guest account. Sign in to keep this household if you change or reset your phone.")
                }
            }

            Section {
                Link(destination: SettingsView.privacyPolicyURL) {
                    Label("Privacy Policy", systemImage: "hand.raised")
                }
                if ads.needsPrivacyOptions {
                    Button {
                        Task { await ads.showPrivacyOptions() }
                    } label: {
                        Label("Ad Privacy Choices", systemImage: "slider.horizontal.3")
                    }
                }
            } header: {
                Text("Privacy")
            } footer: {
                Text("What MapleHome stores, who can see it, and how to delete it.")
            }

            Section {
                Button(role: .destructive) { showingDeleteAccountAlert = true } label: {
                    Label("Delete Account", systemImage: "person.crop.circle.badge.xmark")
                        .foregroundStyle(.red)
                }
            } footer: {
                Text(deleteAccountFooter)
            }
        }
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Sign Out?", isPresented: $showingSignOutAlert) {
            Button("Sign Out", role: .destructive) { auth.signOut() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This phone will switch to a new, empty household. Nothing is deleted: sign in again with the same \(auth.signInProviderName ?? "") account to come back to this one.")
        }
        .alert("Delete Your Account?", isPresented: $showingDeleteAccountAlert) {
            Button("Delete Account", role: .destructive) {
                Task { _ = await auth.deleteAccount(households: householdCtrl) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(deleteAccountMessage)
        }
        .settingsErrorAlert()
    }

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
        return household + " Settings and photos saved on this phone are cleared too, and the app starts over at first-time setup. This can't be undone."
    }
}

// MARK: - Premium

private struct PremiumSettingsPage: View {
    @EnvironmentObject private var subscriptions: SubscriptionStore

    @State private var showingPaywall = false
    @State private var showingManageSubscriptions = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Plan", value: planSummary)
                if subscriptions.ownEntitlement != nil {
                    if subscriptions.ownEntitlement?.isLifetime == false {
                        Button("Manage Subscription") { showingManageSubscriptions = true }
                    }
                } else if !subscriptions.hasPremium {
                    Button {
                        showingPaywall = true
                    } label: {
                        Label("See Premium Plans", systemImage: "star.fill")
                    }
                }
                Button("Restore Purchases") { Task { await subscriptions.restore() } }
            } footer: {
                Text(planFooter)
            }
        }
        .navigationTitle("MapleHome Premium")
        .navigationBarTitleDisplayMode(.inline)
        .paywall(isPresented: $showingPaywall)
        .manageSubscriptionsSheet(isPresented: $showingManageSubscriptions)
        .alert("Purchase", isPresented: purchaseErrorBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(subscriptions.purchaseError ?? "")
        }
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
        return "Free includes Chores, Shopping, reminders and up to \(PremiumFeature.freeMemberLimit) people. Premium adds Meals, Plants, Trips, Wants, Upkeep, photos, voice and more people, for the whole household."
    }

    private var purchaseErrorBinding: Binding<Bool> {
        Binding(get: { subscriptions.purchaseError != nil && !showingPaywall },
                set: { if !$0 { subscriptions.purchaseError = nil } })
    }
}

// MARK: - Appearance

private struct AppearanceSettingsPage: View {
    @EnvironmentObject private var appSettings: AppSettings

    var body: some View {
        Form {
            Section {
                Picker("Theme", selection: $appSettings.appearance) {
                    ForEach(AppAppearance.allCases) { mode in
                        Label(mode.rawValue, systemImage: mode.icon).tag(mode)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } footer: {
                Text("System follows your iPhone's Light or Dark setting. This is for this phone only.")
            }
        }
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Your Data

private struct DataSettingsPage: View {
    @EnvironmentObject private var householdCtrl:  HouseholdController
    @EnvironmentObject private var choreStore:     ChoreStore
    @EnvironmentObject private var shoppingStore:  ShoppingStore
    @EnvironmentObject private var mealStore:      MealStore
    @EnvironmentObject private var savedMealStore: SavedMealStore
    @EnvironmentObject private var tripStore:      TripStore
    @EnvironmentObject private var packingStore:   PackingStore
    @EnvironmentObject private var gardenStore:    GardenStore
    @EnvironmentObject private var housePlantStore: HousePlantStore
    @EnvironmentObject private var wishStore:      WishStore
    @EnvironmentObject private var upkeepStore:    UpkeepStore

    @State private var showingDeleteAlert = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Chores",      value: "\(choreStore.chores.count)")
                LabeledContent("Shopping",    value: "\(shoppingStore.items.count)")
                LabeledContent("Meals",       value: "\(mealStore.meals.count)")
                LabeledContent("Trips",       value: "\(tripStore.trips.count)")
                LabeledContent("Outdoor plants", value: "\(gardenStore.plants.count)")
                LabeledContent("Indoor plants", value: "\(housePlantStore.plants.count)")
                LabeledContent("Wants",       value: "\(wishStore.wishes.count)")
                LabeledContent("Upkeep",      value: "\(upkeepStore.items.count)")
                LabeledContent("Service records", value: "\(upkeepStore.records.count)")
                LabeledContent("Completed",   value: "\(choreStore.chores.filter(\.isCompleted).count)")
                LabeledContent("Purchased",   value: "\(shoppingStore.items.filter(\.isPurchased).count)")
            } header: {
                Text("In This Household")
            } footer: {
                Text("Completed chores, bought items, past meals and ended trips are cleared automatically after about a week. Service records are kept.")
            }

            Section {
                Button(role: .destructive) { showingDeleteAlert = true } label: {
                    Label("Delete All Data", systemImage: "trash").foregroundStyle(.red)
                }
            } footer: {
                Text("Deletes everything in every tab, for everyone in the household. Categories, members and settings are kept.")
            }
        }
        .navigationTitle("Your Data")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Delete All Data?", isPresented: $showingDeleteAlert) {
            Button("Delete Everything", role: .destructive, action: deleteAll)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes every chore, shopping item, meal, saved meal, trip, packing list, plant, Want, and Upkeep item with its service history, for everyone in the household. It can't be undone.")
        }
    }

    private func deleteAll() {
        guard let hid = householdCtrl.household?.id else { return }
        // First: it also deletes each item's tasks.
        upkeepStore.items.forEach   { upkeepStore.delete($0, chores: choreStore, householdId: hid) }
        choreStore.chores.forEach   { choreStore.delete($0,    householdId: hid) }
        shoppingStore.items.forEach { shoppingStore.delete($0, householdId: hid) }
        mealStore.meals.forEach     { mealStore.delete($0,     householdId: hid) }
        savedMealStore.savedMeals.forEach { savedMealStore.delete($0, householdId: hid) }
        tripStore.trips.forEach     { tripStore.delete($0,     householdId: hid) }
        packingStore.items.forEach  { packingStore.delete($0,  householdId: hid) }
        gardenStore.plants.forEach  {
            housePlantStore.deleteCare(for: $0.id, householdId: hid)
            gardenStore.delete($0, householdId: hid)
        }
        housePlantStore.plants.forEach { housePlantStore.delete($0, householdId: hid) }
        wishStore.wishes.forEach    { wishStore.delete($0,     householdId: hid) }
    }
}

// MARK: - About

private struct AboutSettingsPage: View {
    static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }
    private var build: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("Version", value: Self.version)
                LabeledContent("Build", value: build)
            } footer: {
                Text("MapleHome: chores, shopping and plans, shared with the people you live with.")
            }
            Section {
                Link(destination: SettingsView.supportURL) {
                    Label("Help & Support", systemImage: "questionmark.circle")
                }
                Link(destination: SettingsView.privacyPolicyURL) {
                    Label("Privacy Policy", systemImage: "hand.raised")
                }
            }
            #if DEBUG
            if let token = AppCheckSetup.debugToken() {
                Section {
                    Text(token)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Button {
                        UIPasteboard.general.string = token
                    } label: {
                        Label("Copy Token", systemImage: "doc.on.doc")
                    }
                } header: {
                    Text("App Check debug token")
                } footer: {
                    Text("Debug builds only. Register it in Firebase console → App Check → Apps → Manage debug tokens before turning on enforcement, or this phone stops syncing.")
                }
            }
            #endif
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Tabs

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
