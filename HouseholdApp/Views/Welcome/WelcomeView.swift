// WelcomeView.swift
// HouseholdApp
//
// First-launch setup, shown once per install in place of RootView, before
// any household exists (AuthController has signed in a guest, but nothing is
// written to Firestore yet). The household is created when the names page
// continues (`HouseholdController.startFromWelcome`), or joined; an install
// that's opened and abandoned costs the free plan nothing.
//
//   Intro → Start or Join
//     Start: names (you + everyone else) → [household created] → invite → tabs
//     Join:  code → which one is you → tabs
//
// RootView isn't mounted during setup, so the member-name sync it normally
// does (household ↔ AppSettings) is done here: names from a joined household
// come in below, and the names page pushes its own after creating.
//
// Installs that already had a household when this shipped are marked as
// having seen it (HouseholdAppApp.init), so existing phones never get it.

import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var appSettings: AppSettings
    @EnvironmentObject private var householdCtrl: HouseholdController

    /// A code from an invite link opened before setup finished.
    @Binding var pendingInviteCode: String?
    let onFinish: () -> Void

    enum Step: Hashable { case startOrJoin, names, invite, whoAmI, tabs }
    @State private var path: [Step] = []

    var body: some View {
        NavigationStack(path: $path) {
            IntroPage { path.append(.startOrJoin) }
                .navigationDestination(for: Step.self) { step in
                    switch step {
                    case .startOrJoin:
                        StartOrJoinPage(pendingInviteCode: $pendingInviteCode,
                                        onStart: { path.append(.names) },
                                        onJoined: { path.append(.whoAmI) })
                    case .names:  NamesPage { path.append(.invite) }
                    case .invite: InvitePage { path.append(.tabs) }
                    case .whoAmI: WhoAmIPage { path.append(.tabs) }
                    case .tabs:   TabsPage(onFinish: onFinish)
                    }
                }
        }
        .onAppear {
            // Opened from an invite link: go straight to joining.
            if pendingInviteCode != nil { path = [.startOrJoin] }
        }
        // A joined household's names, for "Which one is you?".
        .onChange(of: householdCtrl.household?.memberNames, initial: true) { _, names in
            if let names, names != appSettings.members { appSettings.setMembersFromRemote(names) }
        }
    }
}

// MARK: - Shared page chrome

/// A page body with one prominent button pinned to the bottom.
private struct WelcomePage<Content: View>: View {
    let buttonTitle: String
    var buttonDisabled = false
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        content
            .safeAreaInset(edge: .bottom) {
                Button(action: action) {
                    Text(buttonTitle).font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(buttonDisabled)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
    }
}

/// Icon on a 12% wash, title and one line of detail.
private struct FeatureRow: View {
    let icon: String
    let color: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Intro

private struct IntroPage: View {
    let onNext: () -> Void

    var body: some View {
        WelcomePage(buttonTitle: "Get Started", action: onNext) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "house.fill")
                            .font(.largeTitle)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 72, height: 72)
                            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityHidden(true)
                        Text("Welcome to MapleHome")
                            .font(.headline).foregroundStyle(Color.accentColor)
                        Text("Run the house together")
                            .font(.largeTitle.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("One shared place for the jobs, lists and plans of everyone you live with.")
                            .font(.body).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 20) {
                        FeatureRow(icon: "checkmark.circle.fill", color: .blue, title: "Chores",
                                   detail: "Repeating jobs come back on their own, with who's on them and reminders.")
                        FeatureRow(icon: "cart.fill", color: .orange, title: "Shopping",
                                   detail: "One list everyone adds to, sorted by store.")
                        FeatureRow(icon: "fork.knife", color: .pink, title: "Meals",
                                   detail: "Plan the week, and missing ingredients go straight onto the list.")
                        FeatureRow(icon: "arrow.triangle.2.circlepath", color: .green, title: "Always in sync",
                                   detail: "Changes show on everyone's phone in seconds, and work offline too.")
                    }
                }
                .padding(24)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }
}

// MARK: - Start or join

private struct StartOrJoinPage: View {
    @EnvironmentObject private var householdCtrl: HouseholdController
    @Binding var pendingInviteCode: String?
    let onStart: () -> Void
    let onJoined: () -> Void

    @State private var joining = false
    @State private var code = ""
    @State private var joinError: String?
    @FocusState private var codeFocused: Bool

    var body: some View {
        Form {
            Section {
                Button(action: onStart) {
                    optionLabel(icon: "house.fill", title: "Start a new household",
                                detail: "Add the people you live with, then invite them.")
                }
                .buttonStyle(.plain)
                Button {
                    withAnimation { joining = true }
                    codeFocused = true
                } label: {
                    optionLabel(icon: "person.2.fill", title: "Join someone's household",
                                detail: "Use the invite code or link they sent you.")
                }
                .buttonStyle(.plain)
            } footer: {
                Text("Someone you live with already uses MapleHome? Join theirs so you share the same lists.")
            }

            if joining {
                Section {
                    TextField("Invite code", text: $code)
                        .font(.system(.title3, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .focused($codeFocused)
                        .submitLabel(.join)
                        .onSubmit(join)
                    Button(action: join) {
                        if householdCtrl.isBusy { ProgressView() } else { Text("Join") }
                    }
                    .disabled(code.trimmingCharacters(in: .whitespaces).isEmpty || householdCtrl.isBusy)
                } header: {
                    Text("Invite code")
                } footer: {
                    if let joinError {
                        Label(joinError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else {
                        Text("It's in their app under Settings → Household Sharing.")
                    }
                }
            }
        }
        .navigationTitle("Your Household")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let pending = pendingInviteCode {
                code = pending
                joining = true
                pendingInviteCode = nil
            }
        }
    }

    private func optionLabel(icon: String, title: String, detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(.primary)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func join() {
        joinError = nil
        Task {
            if await householdCtrl.joinFromWelcome(code: code) {
                onJoined()
            } else {
                joinError = householdCtrl.errorMessage ?? "Couldn't join that household."
                householdCtrl.errorMessage = nil
            }
        }
    }
}

// MARK: - Names (new household)

private struct NamesPage: View {
    @EnvironmentObject private var appSettings: AppSettings
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @EnvironmentObject private var householdCtrl: HouseholdController
    let onNext: () -> Void
    @State private var showingPaywall = false
    @State private var creating = false
    @State private var createError: String?

    @State private var me = ""
    @State private var others: [String] = [""]

    var body: some View {
        WelcomePage(buttonTitle: creating ? "Setting Up…" : "Continue", buttonDisabled: creating, action: save) {
            Form {
                Section {
                    HStack {
                        Circle().fill(appSettings.memberColor(at: 0)).frame(width: 12, height: 12)
                            .accessibilityHidden(true)
                        TextField("Your name", text: $me)
                            .textContentType(.givenName)
                    }
                } header: {
                    Text("You")
                }
                Section {
                    ForEach(others.indices, id: \.self) { i in
                        HStack {
                            Circle().fill(appSettings.memberColor(at: i + 1)).frame(width: 12, height: 12)
                                .accessibilityHidden(true)
                            TextField("Name", text: $others[i])
                        }
                    }
                    .onDelete { others.remove(atOffsets: $0) }
                    Button {
                        // You + everyone listed so far, against the plan's limit.
                        if subscriptions.canAddMember(currentCount: 1 + others.count) {
                            others.append("")
                        } else {
                            showingPaywall = true
                        }
                    } label: {
                        Label("Add Person", systemImage: "person.badge.plus")
                    }
                } header: {
                    Text("Who else lives here?")
                } footer: {
                    Text(namesFooter)
                }
                if let createError {
                    Section {
                        Label(createError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .paywall(isPresented: $showingPaywall, feature: .moreMembers)
        .navigationTitle("Who Lives Here?")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var namesFooter: String {
        var text = "Anyone you'll assign chores or items to. They don't need the app themselves, so kids count too. You can change this later in Settings."
        if !subscriptions.hasPremium {
            text += " The free plan includes \(PremiumFeature.freeMemberLimit) people; Premium adds more."
        }
        return text
    }

    private func save() {
        let mine = me.trimmingCharacters(in: .whitespaces)
        let rest = others.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        appSettings.setMembersFromRemote([mine.isEmpty ? "Me" : mine] + rest)
        appSettings.myMemberIndex = 0
        // The household is created here, not at launch. Offline, this keeps
        // retrying until the server answers (as "Setting up…" did before).
        createError = nil
        creating = true
        Task {
            let ready = await householdCtrl.startFromWelcome()
            creating = false
            if ready {
                householdCtrl.saveMemberNames(appSettings.members)
                onNext()
            } else {
                createError = householdCtrl.errorMessage ?? "Couldn't set up your household. Try again."
                householdCtrl.errorMessage = nil
            }
        }
    }
}

// MARK: - Invite (new household)

private struct InvitePage: View {
    @EnvironmentObject private var householdCtrl: HouseholdController
    let onNext: () -> Void
    @State private var copied = false

    var body: some View {
        WelcomePage(buttonTitle: "Continue", action: onNext) {
            Form {
                if let code = householdCtrl.household?.inviteCode {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Invite Code").font(.subheadline).foregroundStyle(.secondary)
                            Text(code)
                                .font(.system(.title, design: .monospaced).weight(.bold))
                                .foregroundStyle(Color.accentColor)
                                .textSelection(.enabled)
                        }
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                        ShareLink(item: InviteLink.url(for: code), message: Text(InviteLink.message(for: code))) {
                            Label("Send Invite", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            UIPasteboard.general.string = code
                            copied = true
                        } label: {
                            Label(copied ? "Copied" : "Copy Code", systemImage: copied ? "checkmark" : "doc.on.doc")
                        }
                    } footer: {
                        Text("Send the link to the people you live with. Opening it on a phone with MapleHome joins them straight away. Anyone with the code can see and change everything here, so only share it at home.")
                    }
                }
            }
        }
        .navigationTitle("Invite Your Household")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Which one is you (after joining)

private struct WhoAmIPage: View {
    @EnvironmentObject private var appSettings: AppSettings
    let onNext: () -> Void

    var body: some View {
        Form {
            Section {
                ForEach(Array(appSettings.members.enumerated()), id: \.offset) { index, name in
                    Button {
                        appSettings.myMemberIndex = index
                        onNext()
                    } label: {
                        HStack(spacing: 12) {
                            Text(appSettings.memberInitials(at: index))
                                .font(.subheadline.weight(.semibold))
                                .readableText(appSettings.memberColor(at: index), wash: 0.12)
                                .frame(width: 36, height: 36)
                                .background(appSettings.memberColor(at: index).opacity(0.12), in: Circle())
                                .accessibilityHidden(true)
                            Text(name).foregroundStyle(.primary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                }
            } footer: {
                Text("Sets whose reminders you get and who your notes are from. Not listed? Pick any for now, then add yourself in Settings.")
            }
        }
        .navigationTitle("Which One Is You?")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Tabs + tips

private struct TabsPage: View {
    let onFinish: () -> Void

    var body: some View {
        WelcomePage(buttonTitle: "Done", action: onFinish) {
            List {
                Section {
                    ForEach(AppTab.allCases.filter { $0 != .settings }) { tab in
                        TabToggleRow(tab: tab)
                    }
                } header: {
                    Text("What will you use?")
                } footer: {
                    Text("Turn off what you don't need. This is just for your phone, and you can change it any time in Settings → Tabs.")
                }
                Section("Good to know") {
                    tip("hand.draw", "Swipe right on a chore or item to finish it; swipe left to delete. Undo appears at the bottom.")
                    tip("mic.fill", "Tap the mic and just say it: \"we need milk and eggs\" or \"take out the garbage every Tuesday\".")
                    tip("person.crop.circle", "Tap the person button at the top of a list to see one person's things.")
                }
            }
        }
        .navigationTitle("Set Up Your Tabs")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        Label {
            Text(text).font(.subheadline)
        } icon: {
            Image(systemName: icon).foregroundStyle(Color.accentColor)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Invite links

/// Invite links are https pages on the app's site (`docs/join.html`) with the
/// code in the #fragment, which browsers never send to the server. The page
/// shows the code and opens the app via the `householdapp://join/CODE`
/// scheme. (Universal links need a paid developer account's associated
/// domains; this works without one.)
enum InviteLink {
    static let scheme = "householdapp"

    static func url(for code: String) -> URL {
        URL(string: "https://jmadamic.github.io/HouseholdApp/join.html#\(code)")!
    }

    static func message(for code: String) -> String {
        "Join our household on MapleHome so we share chores and lists. Open the link on your iPhone, or enter code \(code) in Settings → Household Sharing → Join a Different Household."
    }

    /// The invite code in `householdapp://join/CODE` or a join.html link.
    static func code(from url: URL) -> String? {
        let raw: String?
        if url.scheme == scheme, url.host == "join" {
            raw = url.pathComponents.dropFirst().first
        } else if url.host == "jmadamic.github.io", url.path.hasSuffix("join.html") {
            raw = url.fragment
        } else {
            raw = nil
        }
        guard let code = raw?.uppercased(), (6...12).contains(code.count),
              code.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        return code
    }
}
