// HouseholdAppApp.swift
import SwiftUI
import FirebaseCore
import GoogleSignIn

@main
struct HouseholdAppApp: App {

    @StateObject private var appSettings       = AppSettings()
    @StateObject private var auth              = AuthController()
    @StateObject private var householdCtrl     = HouseholdController()
    @StateObject private var choreStore        = ChoreStore()
    @StateObject private var categoryStore     = CategoryStore()
    @StateObject private var shoppingStore     = ShoppingStore()
    @StateObject private var mealStore         = MealStore()
    @StateObject private var savedMealStore    = SavedMealStore()
    @StateObject private var tripStore         = TripStore()
    @StateObject private var packingStore      = PackingStore()
    @StateObject private var gardenStore       = GardenStore()
    @StateObject private var housePlantStore   = HousePlantStore()
    @StateObject private var wishStore         = WishStore()
    @StateObject private var upkeepStore       = UpkeepStore()
    @StateObject private var router            = TabRouter()
    @StateObject private var undoCenter        = UndoCenter()
    @StateObject private var syncMonitor       = SyncMonitor()
    @StateObject private var subscriptions     = SubscriptionStore()
    @StateObject private var ads               = AdsController()
    @StateObject private var updates           = AppUpdateChecker()
    @Environment(\.scenePhase) private var scenePhase

    /// First-launch setup (WelcomeView) still to show on this install.
    @AppStorage("hasSeenWelcome") private var hasSeenWelcome = false
    /// An invite link's code waiting for the person to confirm joining.
    @State private var pendingInviteCode: String?

    init() {
        AppCheckSetup.install()   // must come before configure()
        FirebaseApp.configure()
        NotifCategory.registerDefaults()
        // A phone that already had a household before setup and the generic
        // store defaults shipped (v2.4) is an existing install: skip the
        // welcome and keep its old default stores. Decided once, here, before
        // a new install's first household gets created and cached (during
        // setup, so a cached household means a phone set up before).
        let defaults = UserDefaults.standard
        let isExistingInstall = defaults.string(forKey: "currentHouseholdId") != nil
        if defaults.object(forKey: "hasSeenWelcome") == nil {
            defaults.set(isExistingInstall, forKey: "hasSeenWelcome")
        }
        AppSettings().migrateStoreDefaults(isExistingInstall: isExistingInstall)
    }

    var body: some Scene {
        WindowGroup {
            rootContent
                // Over the app, not instead of it: a form that's open stays
                // open to finish, and edits keep syncing underneath.
                .accessibilityHidden(updates.update != nil)
                .overlay {
                    if let update = updates.update {
                        UpdateRequiredView(update: update) { updates.notNow() }
                    }
                }
                .onChange(of: scenePhase, initial: true) { _, phase in
                    if phase == .active { Task { await updates.check() } }
                }
                .preferredColorScheme(appSettings.appearance.colorScheme)
                .onOpenURL { url in
                    if GIDSignIn.sharedInstance.handle(url) { return }
                    guard let code = InviteLink.code(from: url) else { return }
                    // Already in that household: nothing to do.
                    if code == householdCtrl.household?.inviteCode { return }
                    pendingInviteCode = code
                }
        }
    }

    @ViewBuilder
    private var rootContent: some View {
        if householdCtrl.isDeletingAccount {
            ProgressView("Deleting account…")
        } else if !auth.isSignedIn {
            ProgressView()
        } else if !hasSeenWelcome {
            // First-launch setup comes before any household exists: it creates
            // one only on "Start a new household" (or joins one), so an
            // install that's opened and abandoned writes nothing.
            WelcomeView(pendingInviteCode: $pendingInviteCode) { hasSeenWelcome = true }
                .environmentObject(appSettings)
                .environmentObject(householdCtrl)
                .environmentObject(subscriptions)
        } else if householdCtrl.household == nil {
            ProgressView("Setting up…")
                .task { await householdCtrl.autoCreateIfNeeded() }
        } else {
            RootView()
                .environmentObject(appSettings)
                .environmentObject(auth)
                .environmentObject(householdCtrl)
                .environmentObject(choreStore)
                .environmentObject(categoryStore)
                .environmentObject(shoppingStore)
                .environmentObject(mealStore)
                .environmentObject(savedMealStore)
                .environmentObject(tripStore)
                .environmentObject(packingStore)
                .environmentObject(gardenStore)
                .environmentObject(housePlantStore)
                .environmentObject(wishStore)
                .environmentObject(upkeepStore)
                .environmentObject(router)
                .environmentObject(undoCenter)
                .environmentObject(syncMonitor)
                .environmentObject(subscriptions)
                .environmentObject(ads)
                .environmentObject(updates)
                .alert("Join This Household?", isPresented: joinAlertBinding) {
                    Button("Join") {
                        if let code = pendingInviteCode {
                            Task { await householdCtrl.joinHousehold(code: code) }
                        }
                        pendingInviteCode = nil
                    }
                    Button("Cancel", role: .cancel) { pendingInviteCode = nil }
                } message: {
                    Text("You were invited with code \(pendingInviteCode ?? ""). This phone will switch to that household and see everything in it. The household it's in now stays as it is, and you can go back with its invite code.")
                }
                .onAppear(perform: onRootAppear)
                // Not until first-launch setup is done, so the system prompt
                // doesn't land on top of the welcome screen.
                .task(id: hasSeenWelcome) {
                    guard hasSeenWelcome else { return }
                    await NotificationManager.shared.requestPermissionIfNeeded()
                    await ads.start()   // after it, so the prompts come one at a time
                }
                .onChange(of: householdCtrl.household?.id) { _, newId in
                    if let hid = newId { startStores(householdId: hid) }
                }
                .onChange(of: householdCtrl.household?.memberNames) { _, remoteNames in
                    if let remoteNames, remoteNames != appSettings.members {
                        appSettings.setMembersFromRemote(remoteNames)
                    }
                }
                .onChange(of: appSettings.memberNamesRaw) { _, _ in
                    householdCtrl.saveMemberNames(appSettings.members)
                }
                .onChange(of: householdCtrl.household) { _, _ in syncMyAccount() }
                // Premium: the household's shared copy in, this Apple ID's own out.
                .onChange(of: householdCtrl.household?.premium, initial: true) { _, premium in
                    subscriptions.householdPremium = premium
                }
                .onChange(of: subscriptions.ownEntitlement, initial: true) { _, _ in publishPremium() }
                .onChange(of: householdCtrl.household?.id) { _, _ in publishPremium() }
                .onChange(of: auth.uid, initial: true) { _, uid in subscriptions.currentUID = uid }
                .onChange(of: appSettings.myMemberIndex) { _, _ in publishMyAccount() }
        }
    }

    /// An invite link opened after setup; during setup WelcomeView takes it.
    private var joinAlertBinding: Binding<Bool> {
        Binding(get: { hasSeenWelcome && pendingInviteCode != nil },
                set: { if !$0 { pendingInviteCode = nil } })
    }

    /// Keeps this phone's "I am" and the household's record of it in step.
    /// The household's copy wins when it holds a link, since another phone
    /// may have shifted it by removing a member; a link cleared there (that
    /// member was removed) clears it here too. Then this phone's entry
    /// (email + link) is written if it changed.
    private func syncMyAccount() {
        guard let household = householdCtrl.household, let uid = auth.uid else { return }
        if let remote = household.accounts?[uid] {
            if let index = remote.memberIndex, index < appSettings.members.count {
                if !appSettings.hasChosenMember || index != appSettings.myMemberIndex {
                    appSettings.myMemberIndex = index
                }
            } else if remote.memberIndex == nil, appSettings.hasChosenMember {
                appSettings.clearMyMember()
            }
        }
        publishMyAccount()
    }

    private func publishPremium() {
        guard SubscriptionStore.isEnabled, var mine = subscriptions.ownEntitlement,
              let uid = auth.uid else { return }
        mine.purchasedBy = uid
        householdCtrl.publishPremium(mine)
    }

    private func publishMyAccount() {
        let chosen = appSettings.hasChosenMember && appSettings.myMemberIndex < appSettings.members.count
        householdCtrl.publishMyAccount(memberIndex: chosen ? appSettings.myMemberIndex : nil)
    }

    private func onRootAppear() {
        appSettings.migrateFromOldFormat()
        syncMyAccount()
        if let hid = householdCtrl.household?.id {
            startStores(householdId: hid)
        }
        if let remoteNames = householdCtrl.household?.memberNames,
           remoteNames != appSettings.members {
            appSettings.setMembersFromRemote(remoteNames)
        }
    }

    private func startStores(householdId hid: String) {
        choreStore.startListening(householdId: hid)
        categoryStore.startListening(householdId: hid)
        categoryStore.seedDefaults(householdId: hid)
        shoppingStore.mealStore = mealStore
        shoppingStore.startListening(householdId: hid)
        mealStore.startListening(householdId: hid)
        savedMealStore.startListening(householdId: hid)
        tripStore.startListening(householdId: hid)
        packingStore.startListening(householdId: hid)
        gardenStore.startListening(householdId: hid)
        housePlantStore.startListening(householdId: hid)
        wishStore.startListening(householdId: hid)
        upkeepStore.startListening(householdId: hid)
    }
}
