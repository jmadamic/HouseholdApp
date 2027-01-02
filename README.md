# HouseholdApp

**MapleHome** on the home screen and App Store (`CFBundleDisplayName`; the repo, bundle ID `com.householdapp.app`, Swift names and the `householdapp://` link scheme keep the old name). A household chore, shopping, and meal-planning app for **any number of people**, built with **SwiftUI + Firebase**.
Data lives in **Cloud Firestore** and syncs in real time between everyone in the household. Sign-in is invisible — the app starts with an anonymous Firebase account and can be upgraded to Google Sign-In for cross-device recovery.

---

## Features

| Feature | Details |
|---|---|
| **Categories** | Group chores into colour-coded, icon-tagged buckets (Kitchen, Bathroom, Outdoor, etc.). Tags on every list row stay on one line; when a row is full a whole tag moves to the next line |
| **Assignments** | Multi-select any combination of household members per chore, item, or meal — "Select All" sets to Everyone |
| **Due dates** | Pick a specific date (optionally with a time), any week, any month, or no due date — supports future weeks and months |
| **Repeating chores** | Daily, weekly, bi-weekly, monthly, or yearly — chore resets automatically after completion |
| **Completion tracking** | Per-person history stored for every completion |
| **Household sharing** | One person creates the household; others join with an invite code from Settings. Changes sync to every device in real time. **New Invite Code** in Settings replaces the code if it reaches someone it shouldn't; people who already joined stay. The person who created the household can also **remove an account** there, which changes the code too |
| **Shared member names** | Member names are stored on the household document, so renaming someone updates every device |
| **Shopping list** | Separate tab for groceries/household items — group by store or by type, with assignee support. Stores and item types are fully editable with custom icons. Items can carry an optional "need by" date/time that reminds whoever they're assigned to |
| **Trips** (was Packing) | Create trips/events with dates and pack per-section (Clothing, Food, Toiletries, custom…). Meals tied to a trip auto-add their ingredients to the Food section; chores can be tied to a trip too (e.g. "turn off water heater before leaving") |
| **Meal planning** | Plan meals by day and type (breakfast, brunch, lunch, dinner, snack, dessert) with an optional dish name and assigned cook(s). Track ingredients you have vs. need — missing ones can be added to the grocery list in one tap, and each grocery item links back to its meal. Checking one off the shopping list marks the ingredient bought on the meal ("Bought", and the "needed" count drops); unchecking puts it back. Meals auto-complete once their day passes (no checkbox). Attach a recipe link and/or typed instructions |
| **My Meals library** | Save any meal for repeated use, then plan it again with one tap (prefills ingredients, recipe, instructions). Share a meal — full details as text — via the standard share sheet |
| **Plants** (was Garden) | An **Indoor / Outdoor** switch over the same list, plant page and form. Every plant can have a room or spot, how many, light, pot, notes and the date you planted or got it, all optional. **Care:** water, mist, fertilize, rotate, trim, repot or your own, every so many days, weeks or months, with a different interval for winter if you like. What's due is at the top: tap to check it off (the next date counts from the day it's done), swipe left for **Not Yet**, or use **Watered All**. Each job can also show in the Chores tab (off by default). **Photos:** up to **12 dated photos** per plant, with an optional monthly reminder and a **Then and Now** comparison |
| **Harvests** | Optional for any plant: dated, each with its own amount ("2 zucchinis", "some raspberries"), or **Ready whenever** for herbs. Shopping-list items matching a crop that's ready (or close) show a "Growing" hint so you can hold off buying, and the add-item form has a "See what's ready soon" browser for the next two weeks. Swipe right on a plant to mark its next harvest picked |
| **Outdoor only** | A plant with every harvest picked, or marked **Done for Season** (swipe right, or its page), moves to Done and is deleted a week later; swipe right again to undo. One without harvests stays until you end its season. Garden chores show here and in the Chores tab. Indoor plants never finish |
| **Wants** (was Wants) | A collaborative wishlist for things you're researching (a new bed, a dishwasher). Track must-haves vs nice-to-haves, dated research notes attributed to whoever wrote them (you can edit your own), and links. When you decide, "Add to Shopping List" prefills a shopping item from what you've gathered |
| **Upkeep** | A service log for cars, the furnace, water heater, softener, washer, dryer and anything else you look after or that's under warranty. Each item keeps its make/model/serial (VIN), purchase, warranty and return deadline, photos, and a **service history**: what was done, when, by whom, at what odometer reading, what it cost, with the receipt photo. **Tasks** repeat by date, by distance, or whichever comes first ("every 8,000 km or 6 months"), start from suggested jobs for that kind of item, and **show in Chores** with the item's badge; checking one off anywhere opens a prefilled log sheet, and Save adds the history entry and sets the next one. Between odometer readings the app estimates from your driving so far, and asks for a new one after 30 days. A task's parts go **on the Shopping list** in one tap, linked to the item. "Due Soon" gathers overdue tasks, ending warranties and return deadlines. Items you no longer own can be archived with their history. A Want marked "Got it" offers to start tracking it here |
| **Service history export** | Upkeep → an item → Export History (or the "…" menu for everything): a **PDF** to hand to a buyer, or a **spreadsheet** (CSV). Choose whether to include job costs, the VIN/serial and receipt photos; what you paid for the item is left out unless you turn it on. Shared or saved with the standard share sheet |
| **Archive meals & trips** | Swipe right on a meal or trip → Archive. Archived items leave the main list and trip pickers and are **exempt from the 1-week auto-cleanup**, so a favourite meal or a trip's packing list keeps for next time. An "Archived" row at the bottom of each tab opens them; swipe to restore or delete for good |
| **Plan from a spreadsheet** | Meals tab → "…" menu → Plan from Spreadsheet. Share the bundled Excel/Google Sheets template, fill in meals (plus optional Trips and Packing sheets), import the .xlsx back. Preview shows exactly what will be created; rows with problems are listed by sheet and row number and simply left out. Creates meals, shopping items for "to buy" ingredients, missing trips, and packing items. Re-importing the same file is safe — existing items are skipped |
| **Voice entry** | Tap the mic on any tab (Chores, Shopping, Meals, Plants, Trips, Wants) and just say it. It stops listening when you pause. *"Take out the garbage every Tuesday night"* opens a chore form already filled in (weekly, Tuesday 7 PM); *"we need 2 dozen eggs, milk and paper towels from Costco"* becomes a checklist of three items with quantities and the store, to untick, edit and add in one go; *"tacos for dinner Friday"* becomes a meal; *"sunscreen and bug spray for the cottage"* becomes packing items for that trip; *"planted 3 tomato plants yesterday, ready in 60 days"* opens the plant form filled in (herbs like basil default to always ready), and garden jobs said in Plants become gardening chores; *"looking for a dishwasher under $800 that's quiet, stainless would be nice"* becomes a Want with its budget, must-haves and nice-to-haves to review. Understands repeats, this weekend / next week / next month / the 15th, morning / evening / tonight, people ("Alex needs to…", "for Sam"), and uses the tab you opened it from when it's unclear. On phones with Apple Intelligence (iOS 26+, e.g. iPhone 15 Pro / 16) it uses Apple's on-device model for looser phrasing; everywhere else, and whenever the model can't answer, the built-in rules. Speech and understanding both stay on the phone |
| **Local notifications** | Reminders for chore due dates, shopping need-by dates, harvests, trips (with how many items are left to pack) and planned meals, plant care (one reminder a day listing everything due), upkeep tasks, warranties (30 and 7 days before they end), return deadlines and odometer readings. Settings → Notifications sets the reminder time, whose items (everyone's / mine and shared / shared only), and for each kind an on/off switch, a reminder on the day and an early reminder 1, 2, 3 or 7 days before. Things with a set time remind at that time. Device-local, so each phone chooses its own. **Trip reminders can be set per trip**: open a trip → Edit (or swipe the trip right → Edit) → Reminders → Custom, then tick any of on the day, 1/2/3 days, 1 week, 2 weeks or 30 days before, and pick a time. Custom reminders are saved on the trip, so every phone gets them (each phone's Trips switch in Settings still turns trip reminders off on that phone); the trip row shows a bell with the schedule. Use default goes back to each phone's own setting |
| **Auto-cleanup** | Completed chores, purchased items, past meals, ended trips, and harvested or done-for-the-season plants are deleted automatically after 1 week |
| **Easy UI** | Swipe to complete or delete; tap a row to edit; colour-coded urgency sections; VoiceOver labels and 44 pt tap targets throughout |
| **How-to guides** | Every tab has a **?** in its top bar with a short guide to what it does. Settings → How-To Guides lists all eight, including hidden tabs |
| **Required updates** (from 2.7) | When the App Store has a newer version, MapleHome asks for the update, and from a day after the release it can't be used until it's updated. The first day offers Not Now, because the App Store can take hours to show an update. Offline phones, and phones whose iOS is too old for the new version, are never blocked. The check asks Apple's public lookup service and sends nothing about the person |
| **Accessibility** | Built to WCAG 2.1 AA: text and tags meet 4.5:1 contrast in light and dark mode (tag colors are shaded automatically), every button, picker tile and text box has a VoiceOver name and selected state, and the Undo banner stays 30 seconds instead of 5 while VoiceOver or Switch Control is on. Increase Contrast darkens the green and tags further, Reduce Motion stops the bounces and slides, and at the largest text sizes a long-press on a bottom-bar tab shows it enlarged |
| **Scrolling bottom bar** | All eight tabs live in one bar with no More screen: five show at a time; swipe the bar or tap its arrows for the rest. Settings → Tabs turns tabs off and sets their order by dragging (per device). A hidden tab's data stays and keeps syncing; Settings can't be hidden |
| **First-launch setup** | A new install opens a short welcome: what the app does, then Start a new household (your name, everyone else's, then the invite) or Join someone's (code, then "which one is you"), then which tabs to show and a few tips. Nothing is written to Firebase until setup creates the household (after the names on Start) or joins one, so an install that's opened and abandoned costs the free plan nothing; joining never creates a household of its own. Phones that already had a household skip it. The notification permission prompt waits until setup is done |
| **Invite links** | Settings → Household Sharing → Send Invite Link (and the setup's invite step) shares `https://jmadamic.github.io/HouseholdApp/join.html#CODE`. That page shows the code and an Open in MapleHome button (`householdapp://join/CODE`), which asks before switching households. The code travels in the `#` part, which browsers never send to a server |
| **Sync status** | A strip under the status bar says when you're offline, or when changes have waited over 20 s to sync (e.g. the server refusing writes). Edits are always kept on the phone and sent later |
| **Banner ad** (from 2.7) | One full-width Google AdMob banner (50–90 pt tall) between the lists and the bottom bar. It takes no space until an ad loads and hides while the keyboard is up. The app asks for consent where the law requires it, then shows Apple's tracking prompt once; ads are limited to the General rating. Planned: Premium removes ads and tracking (not built) |
| **Undo deletes** | Deleting a chore, item, meal, plant, packing item, or wish happens straight away with a "Deleted · Undo" banner for 5 seconds (30 with VoiceOver or Switch Control) — no confirmation pop-ups. Trips (which take their packing list with them) and bulk clears still ask first |
| **Filter by person** | Chores, Shopping and Meals have a filter button in the top bar ("All" or a member's name). Pick a person to see their items plus Everyone's; the button shows who you're filtered to |
| **Who's on it, at a glance** | Every row shows the assigned person's initial in their colour ("J", "S", or "Jo"/"Je" if two names share a letter), or a two-person icon for Everyone — readable without telling colours apart |
| **Photos** | Add up to 6 photos (12 for an indoor plant) to a meal (the dish or a recipe card), a shopping item (the exact brand), a plant, a Want, an Upkeep item or a service record (receipts): take one or pick from your library, tap to view full screen, delete from there. A small photo icon on the row shows which items have them. Photos are shrunk to about 1600 px and 300 KB and their location data is removed. Deleting an item deletes its photos once Undo is no longer offered. Adding needs a connection. A household can store up to 200 photos (and the whole project 2,000), so one household can't use up everyone's space |
| **Free / Premium plans** | **Behind `SUBSCRIPTIONS_ENABLED` in project.yml, off for now** (everything unlocked, nothing shown). When on, Free keeps Chores, Shopping, reminders, sharing and up to 2 people. Premium (Monthly $2, Yearly $20, Lifetime $40; StoreKit 2, Family Sharing) adds Meals, Plants, Trips, Wants, Upkeep, photos, voice entry and more people. One purchase covers the whole household: the buyer's phone records the plan on the household document. Locked tabs show a "See Plans" screen; Settings has a Premium section with plan status, Manage Subscription and Restore Purchases |
| **Sign in with Apple** | Settings → Account offers Sign in with Apple above Google (App Store guideline 4.8). Like Google, it links the guest account in place, so the household stays. Deleting an Apple account confirms with Apple and revokes the app's access. On since the paid developer team (Dec 2026), with the Apple provider enabled in Firebase console (Services ID `com.householdapp.app.signin`, key `CB8JV89TL4`; see *Sign in with Apple switch* below). Tested end to end Dec 7 2026: sign-in, then Delete Account. Apple shares the email only the first time an Apple ID approves the app, so a later sign-in can show no email; that's expected |
| **Settings layout** | Garmin-style: a profile row (you, and your sign-in), then groups of areas you tap into: **Household** (Household Members, Household Sharing), **Account** (Account, MapleHome Premium when plans are on), **App** (Notifications, Tabs, Appearance), **Data** (Your Data: counts and Delete All Data), **Support** (Help & Support, About). Each row shows an icon and a one-line summary or value |
| **Delete account** | Settings → Account → Delete Account (required by the App Store). Removes the account from every household it belongs to, deletes any household where it was the only member (everything in it, photos included), deletes the Firebase sign-in and revokes Google access, then clears this phone's settings, cached photos and reminders and starts over as a new guest. A Google account confirms with Google first, so cancelling leaves everything untouched. Privacy Policy and Help & Support links sit in the same section |
| **Safe member removal** | Removing a household member asks first and re-maps everyone's assignments, so items never slide onto the wrong person; anything only assigned to the removed member becomes Everyone's |

---

## Requirements

- **Xcode 16+** (free from the Mac App Store)
- **iOS 17+** on the target device(s)
- A **Firebase project** (free Spark plan is enough — this app uses only Firestore + Auth; photos are stored in Firestore, not Cloud Storage)
- The **paid Apple Developer team** (`9J27AKG53J`, since Dec 2026), set in `project.yml`. Its development profiles last a year and it can provision Sign in with Apple and App Attest. A free personal team can still build (see *Sign in with Apple switch*), but its installs expire after 7 days.

---

## Project Structure

```
HouseholdApp/
├── project.yml                         ← xcodegen config — re-run to regenerate .xcodeproj
├── firestore.rules                     ← Firestore security rules (deploy with firebase CLI)
├── firebase.json / .firebaserc         ← Firebase CLI config (project: jordan-code)
├── scripts/refresh-sideload.sh         ← Rebuild + reinstall any phone whose install is 90+ days old (schedule off since Dec 28 2026)
├── scripts/com.householdapp.refresh-sideload.plist  ← launchd schedule
├── scripts/install-refresh-agent.sh  ← Installs/reloads that schedule correctly and verifies it
├── scripts/test-firestore-rules.py   ← Checks the deployed security rules with throwaway accounts and its own household
├── scripts/usage-dashboard.py       ← Local usage dashboard (quota meters, 30-day charts) + macOS alerts
├── scripts/backfill-photo-counts.py  ← Sets each household's photo counter to its real photo count (report-only unless --write)
├── scripts/com.householdapp.usage-dashboard.plist  ← launchd: regenerates the dashboard hourly
├── docs/                               ← Public website on GitHub Pages: privacy.html, support.html, join.html (invite links)
├── appstore-listing.md               ← App Store Connect draft: name, subtitle, keywords, description, privacy + age-rating answers, App Review notes
├── appstore-screenshots/             ← App Store screenshots from the demo household: iphone-6.9 (originals), iphone-6.3 + ipad-13 (uploaded)
├── PRODUCT.md / DESIGN.md             ← Impeccable design context: who it's for + the visual system
├── .impeccable/design.json             ← DESIGN.md sidecar (component snippets, tonal ramps)
├── .claude/skills/impeccable/          ← Impeccable design skill for Claude Code (/impeccable …)
├── HouseholdApp.xcodeproj/             ← generated by xcodegen — do not edit by hand
└── HouseholdApp/
    ├── App/
    │   ├── HouseholdAppApp.swift       ← @main entry point; wires stores + starts listeners
    │   └── AppSettings.swift           ← Observable wrapper for UserDefaults (names, stores, item types, icons, notification prefs)
    │
    ├── Firebase/
    │   ├── AppCheckSetup.swift         ← Firebase App Check: App Attest in release, debug provider (token in Settings → About) in debug
    │   ├── AuthController.swift        ← Anonymous sign-in on first launch; optional Google upgrade
    │   ├── HouseholdController.swift   ← Find-or-create/join/leave household; invite codes; member names
    │   ├── HouseholdDoc.swift          ← /households/{id}: memberIds, ownerId, inviteCode, memberNames, accounts, joinCodes
    │   ├── ChoreDoc.swift + ChoreStore.swift
    │   ├── CategoryDoc.swift + CategoryStore.swift
    │   ├── CompletionLogDoc.swift
    │   ├── ShoppingItemDoc.swift + ShoppingStore.swift
    │   ├── MealDoc.swift + MealStore.swift              ← activeMeals / archivedMeals
    │   ├── SavedMealDoc.swift + SavedMealStore.swift    ← "My Meals" reusable library
    │   ├── TripDoc.swift + TripStore.swift              ← Trips/events for packing; activeTrips / archivedTrips; optional per-trip `reminders` (TripReminders)
    │   ├── PackingItemDoc.swift + PackingStore.swift
    │   ├── GardenPlantDoc.swift + GardenStore.swift     ← Outdoor plants: done-for-season, and the single-harvest fields older builds read
    │   ├── PlantDoc.swift + PlantStores.swift           ← What indoor and outdoor plants share, and one set of actions for both
    │   ├── HousePlantDoc.swift + HousePlantStore.swift ← Indoor plants; the store also holds plant care
    │   ├── PlantCareDoc.swift          ← Water/repot/… schedules (indoor and garden plants), next-due and winter rules
    │   ├── WishDoc.swift + WishStore.swift              ← "Wants" research items
    │   ├── UpkeepItemDoc.swift         ← Things you look after; `UpkeepSchedule` = all due-date and odometer math
    │   ├── ServiceRecordDoc.swift + UpkeepStore.swift   ← Service history; logging work also advances its task
    │   └── PhotoStore.swift            ← Photos stored in Firestore: compress, upload, delete, disk cache, free-plan cap
    │
    ├── Models/
    │   ├── Enums.swift                 ← DueDateType, RepeatInterval, ChoreSection
    │   ├── UpkeepTemplates.swift       ← Suggested jobs and intervals per kind of item
    │   └── MemberAssignment.swift      ← Member colour palette
    │
    ├── Utilities/
    │   ├── XLSXReader.swift            ← Dependency-free .xlsx reader (zip + Compression + XMLParser)
    │   ├── MealPlanImporter.swift      ← Spreadsheet rows → meals/shopping/trips/packing plan with row-level issues
    │   ├── ServiceHistoryExport.swift  ← Service history as PDF or CSV
    │   ├── AdsController.swift         ← AdMob: consent, tracking prompt, SDK start, the on/off switch for ads
    │   ├── SpeechCapture.swift         ← On-device speech-to-text (SFSpeechRecognizer)
    │   ├── VoiceIntentParser.swift     ← Turns a transcript into a draft chore / shopping item
    │   ├── Color+Hex.swift             ← Color ↔ "#RRGGBB" hex string conversion
    │   ├── Motion.swift                ← `withMotion`: animations that respect Reduce Motion
    │   ├── IconView.swift              ← Shared icon + label components, row tags (`tagPill`, `TagRow`), contrast-safe tinted text (`readableText`), assignee avatars, person filter menu
    │   ├── PhotoViews.swift            ← Photo section for forms, thumbnails, full-screen viewer, camera, row badge
    │   └── NotificationManager.swift   ← Local reminders for every dated thing, rebuilt in one pass (UNUserNotificationCenter)
    │
    └── Views/
        ├── UpdateRequiredView.swift    ← Covers the app when the App Store has a newer version (Utilities/AppUpdateChecker.swift)
        ├── Guides/                     ← How-to guide per tab, the "?" button, and the list in Settings
        ├── RootView.swift              ← Scrolling bottom bar: Chores | Shopping | Meals | Plants | Trips | Wants | Upkeep | Settings (order configurable) (+ TabRouter for cross-tab links)
        ├── Ads/AdBanner.swift          ← The banner above the bottom bar
        ├── ChoreList/ + ChoreForm/     ← Chore list, rows, add/edit sheet
        ├── Categories/                 ← Category grid and add/edit form
        ├── Shopping/                   ← Shopping list, rows, item/store/type forms
        ├── Garden/                     ← The Plants tab. Indoor/Outdoor switch, one add form for both, harvests, garden chores, care jobs, photo timeline
        ├── Wishes/                     ← "Wants" list: criteria, dated notes, links
        ├── Upkeep/                     ← Upkeep list, item screen and form, log sheet, odometer, export
        ├── Voice/                      ← Mic capture + confirm screen for spoken entry
    ├── Resources/
    │   ├── MealPlanTemplate.xlsx       ← Spreadsheet template (regenerate with scripts/make-meal-template.py)
    │   └── PrivacyInfo.xcprivacy       ← App Store privacy manifest (data collected + UserDefaults reason)
        ├── Packing/                    ← Trip list, trip form, trip detail (sections, linked meals/chores)
        ├── Meals/                      ← Meal list, rows, add/edit sheet, My Meals library (saved meals)
        └── Settings/                   ← Members (with account emails + "I am"), invite code, Notifications screen, data summary
```

---

## Getting Started

### 1. Open the project

```bash
open ~/Coding/HouseholdApp/HouseholdApp.xcodeproj
```

### 2. Firebase setup (already done for this repo)

The app is connected to the Firebase project **`jordan-code`** via `HouseholdApp/GoogleService-Info.plist`. To point at a different Firebase project:

1. Create a project at [console.firebase.google.com](https://console.firebase.google.com) and add an iOS app with bundle ID `com.householdapp.app`.
2. Download its `GoogleService-Info.plist` into `HouseholdApp/`.
3. Enable **Anonymous** and **Google** sign-in providers under Authentication.
4. Create a **Cloud Firestore** database and deploy the rules:

```bash
npm install -g firebase-tools   # once
firebase login                  # once
firebase deploy --only firestore:rules
```

### 3. Run on the Simulator

1. Select an iPhone simulator in Xcode's toolbar and press **Cmd+R**, or:

```bash
xcodebuild -project HouseholdApp.xcodeproj -scheme HouseholdApp -sdk iphonesimulator \
  -destination 'id=4236ECB3-DF1D-4F48-9A8B-EB1A5848D1FF' build
xcrun simctl install 4236ECB3-DF1D-4F48-9A8B-EB1A5848D1FF <path-to-built-.app>
xcrun simctl launch 4236ECB3-DF1D-4F48-9A8B-EB1A5848D1FF com.householdapp.app
```

The app signs in anonymously, auto-creates a household, and is immediately usable — no setup screen.

### 4. Run on a real device

1. Connect the iPhone via USB (unlocked).
2. In Xcode: **Signing & Capabilities** → select your Team.
3. Select the device and press **Cmd+R**.
4. On the phone, trust the developer under **Settings → General → VPN & Device Management**.

**The automatic refresh is off since Dec 28 2026.** Both household phones run the App Store version and update from there. Don't sideload over it without checking App Check first: a sideloaded Debug build needs a registered debug token, or the phone stops syncing. To turn the refresh back on, run `launchctl enable gui/$(id -u)/com.householdapp.refresh-sideload`, then `scripts/install-refresh-agent.sh`.

How it works when it's on: with the paid team an install lasts **a year**. `scripts/refresh-sideload.sh` rebuilds and reinstalls on all household phones: launchd runs it **every 30 minutes, every day, 7 AM–11 PM**, and it refreshes a phone only once that phone's last install is **90+ days old**, so nearly every run is a one-line no-op. The phones are listed in `~/Library/Application Support/HouseholdApp/phones.conf` (`name:ECID:UDID` per line), not in the script, because this repo is public. Phones must be unlocked and reachable. (It was built for the free team's 7-day installs, refreshing every 3 days.) Both phones moved to the paid team on Dec 7 2026 by installing over the old app: no delete, settings kept, still signed in.

Checking daily instead of on fixed weekdays means a day with the Mac closed or a phone away is just caught up at the next opportunity. With a 7-day profile and a 3-day refresh point, it takes 4+ days without a single chance for the app to expire. Per-device success stamps in `~/Library/Application Support/HouseholdApp/` track install age; when nothing is due, a run logs one line and exits without touching provisioning profiles. The schedule lives in `scripts/com.householdapp.refresh-sideload.plist`. After editing it, run:

```bash
scripts/install-refresh-agent.sh
```

Don't use `launchctl load`/`unload` — on current macOS that can register the job in a state where its triggers never fire (see CLAUDE.md). Logs are in `~/Library/Logs/HouseholdApp/` (`refresh-sideload.log`, `build.log`, `install.log`).

The Mac still has to be awake (lid open) for a refresh to happen — but any day works, not a specific one.

---

## Household Sharing

Each person uses their own device and their own (anonymous or Google) Firebase account.

1. **Person A** installs the app — a household is auto-created for them.
2. Person A opens **Settings → Household Sharing** and shares the **invite code**.
3. **Person B** taps **Join a Different Household** in their Settings and enters the code.
4. Both phones now read and write the same household — chores, shopping, meals, and member names all sync in real time.

### How it works under the hood

- All data lives under a single Firestore document tree: `/households/{householdId}` with subcollections `chores`, `categories`, `completions`, `shoppingItems`, `meals`, `savedMeals`, `trips`, `packingItems`, `gardenPlants`, `housePlants`, `plantCare`, `wishes`, `upkeepItems`, `serviceRecords`, and `photos`.
- The household doc holds `memberIds` (Firebase Auth UIDs). Security rules only allow reads/writes when `request.auth.uid` is in that array.
- Invite codes live at `/invites/{code} → householdId`. Only household members can create or rotate codes. Joining adds your UID to `memberIds` and records the code you presented under `joinCodes.<uid>`, which the rules check against the household's current code.
- The Firebase project is on the free plan (20,000 writes a day). If that runs out, the server refuses writes until midnight Pacific; phones keep new edits locally and send them once writes are accepted again.
- Photos are stored in Firestore too (`/households/{id}/photos`), because Cloud Storage needs the paid plan. The security rules cap them at 400 KB each, 200 per household (counter at `/households/{id}/photoUsage/count`) and 2,000 across the whole project (800 MB, under the free plan's 1 GiB, counter at `/meta/photoUsage`), enforced on the server, so photos can't use up the free plan and one household can't take everyone's share.
- On launch the app looks up the household your account already belongs to before creating one, so signing out and back in, or reinstalling, returns you to the same household.
- Each store (`ChoreStore`, `ShoppingStore`, `MealStore`, `CategoryStore`) keeps a snapshot listener open, so remote edits appear immediately; Firestore's local cache keeps the app working offline.
- Signing in with Google links the anonymous account, preserving the same UID (and therefore household membership) across reinstalls.
- **Delete Account** finds every household listing the account's UID. If it's the only member, the whole household is deleted the same way as leaving last; otherwise it removes itself from `memberIds` and deletes its own `accounts.<uid>` and `joinCodes.<uid>` entries. What it added to a shared household stays with the others. Then the Firebase user is deleted. No rules change was needed: members may already remove themselves and edit other fields.

### App Check

Every request to Firestore and Auth carries a Firebase App Check token proving it comes from the app on a real device, so the API key in the app can't be used from a script to create accounts or use up the free plan's daily quota. App Store builds use App Attest (paid team); the sideloaded Debug builds use a debug token that each install creates and shows in **Settings → About**. **Cloud Firestore is enforced (Dec 11 2026); Authentication is not yet.** A phone or simulator whose debug token isn't registered in Firebase console → App Check → Apps → Manage debug tokens can't read or write anything. The rules test now needs a registered token: `APPCHECK_DEBUG_TOKEN=<registered token> python3 scripts/test-firestore-rules.py`. Admin tools (usage dashboard, backfill, `--usage-only`) use the Firebase CLI's login and aren't affected.

**Setup status (Dec 8 2026):**

| Step | State |
|---|---|
| App Attest provider (Firebase console → App Check → Apps → iOS app) | Registered: Team ID `9J27AKG53J`, token TTL 1 hour |
| Debug tokens | Both phones and "Simulator" registered (simulator added Dec 14 2026). The rules test uses the simulator's token: `APPCHECK_DEBUG_TOKEN=<token> python3 scripts/test-firestore-rules.py`; it's the `GACAppCheckDebugToken` key in the simulator app's preferences, and Delete Account in the simulator replaces it (the new one must be registered again) |
| Verified traffic | Both phones confirmed (Dec 11): 830 requests over 72 h, all ALLOW/VALID, none unverified |
| Enforcement | **Cloud Firestore: enforced** (Dec 11 2026; the 22% unverified at the time was all test traffic: the simulator's unregistered token and token-less scripts, confirmed by time and API). **Authentication: monitoring only.** In 7 days it saw just 24 requests, all from testing (the phones rarely call it; the simulator's carried a token, so the app does send one). Enforce it once a real sign-in from a phone shows as verified. Google Identity for iOS stays unenforced |

**Checking verification:** Cloud Monitoring metric `firebaseappcheck.googleapis.com/services/verdict_count`, grouped by `metric.label.result` (the dashboard's App Check chart reads it). Anything other than `ALLOW` with security `VALID` is a device that would be refused under enforcement. The metric can't tell devices apart, so confirm one phone at a time. (`resources/verdict_count` is a 404; it's `services/`.)

**Finding a phone's token without the phone:** the prefs backups in `~/Library/Application Support/HouseholdApp/prefs-backup/<name>-<date>/com.householdapp.app.plist` hold it under `GACAppCheckDebugToken`. A token is a secret: paste it into the console, don't share it. Reinstalling the app over the top keeps the token; deleting the app makes a new one, which must be registered before it can sync under enforcement.

### Privacy, App Store

- **Premium plans.** Product IDs `maplehome.premium.monthly`, `.yearly` (one subscription group, "MapleHome Premium") and `maplehome.premium.lifetime` (non-consumable). `StoreKit/MapleHome.storekit` defines them for local testing: it's attached to the Run scheme, so ⌘R in Xcode with `SUBSCRIPTIONS_ENABLED: "YES"` shows real-looking plans and test purchases. `xcodebuild test … -only-testing:HouseholdAppTests` runs `StoreKitTests` (prices, purchase, lifetime-over-subscription, refund) with no App Store. To launch: create the same IDs and prices in App Store Connect (Family Sharing on), add the paid team, then set `SUBSCRIPTIONS_ENABLED: "YES"`. Turning it on also locks those features for existing households, including ours, until someone buys. The household's `premium` field is written by the client, so any member could fake it; verify purchases server-side (App Store Server Notifications or RevenueCat) before relying on it for revenue.

- **Banner ads (AdMob).** IDs are `ADMOB_APP_ID` and `ADMOB_BANNER_UNIT_ID` in `project.yml`. Debug always uses Google's sample IDs (test ads); Release uses MapleHome's own (app and "MapleHome bottom banner" unit, created Jan 1 2027, automatic refresh on). Empty the Release banner ID to turn ads and the tracking prompt off. AdMob reviews a new app before serving ads fully (2–3 days). The European and US states consent messages are in AdMob → Privacy & messaging (both published Jan 1 2027); skip the IDFA message, because the app shows Apple's tracking prompt itself. `https://jmadamic.github.io/app-ads.txt` (the `jmadamic.github.io` repo, shared with Maple Math) already lists the publisher ID. Follow "For 2.7" in `appstore-listing.md` when submitting. Never tap our own live ads. A VPN or network ad blocker stops ads and the consent check, so nothing shows; for layout work, launch a Debug build with `-AdPlaceholder YES`.

- **Sign in with Apple switch.** On (Dec 2026): `project.yml` has the paid team, `SIGN_IN_WITH_APPLE: "YES"` and `APP_ENTITLEMENTS: HouseholdApp-Paid.entitlements` (Sign in with Apple + App Attest). The free personal team can't provision either; to build with it, set `DEVELOPMENT_TEAM: JBZQM9YC55`, `SIGN_IN_WITH_APPLE: "NO"` and `APP_ENTITLEMENTS: HouseholdApp.entitlements`. In Firebase console → Authentication → Sign-in method, enable **Apple**. Add the Services ID, Team ID, Key ID and private key there too, which `revokeToken` needs on Delete Account.
- `ITSAppUsesNonExemptEncryption = false` in Info.plist: only iOS's built-in HTTPS is used, so uploads skip the export compliance question.

- New installs start with generic stores (Grocery Store, Pharmacy, Hardware Store, Online). Phones that had the app before v2.4 keep the old defaults (Costco, Zehrs, Home Depot, Walmart, Amazon) as their own stores, once, via `AppSettings.migrateStoreDefaults`.

- `HouseholdApp/Resources/PrivacyInfo.xcprivacy` declares the data collected (email, name, user ID, photos, other user content; all linked, app functionality only; GoogleMobileAds ships its own manifest for ad data and tracking) and the UserDefaults API reason `CA92.1`. Keep it, `docs/privacy.html` and the App Privacy answers in App Store Connect in step whenever the app starts storing something new.
- `docs/` is served by GitHub Pages from `main` → `/docs` at `https://jmadamic.github.io/HouseholdApp/`. `SettingsView.privacyPolicyURL` / `supportURL` point there.

---

## Data Model (Firestore)

All documents are Codable Swift structs in `HouseholdApp/Firebase/`.

### HouseholdDoc — `/households/{id}`

| Field | Type | Description |
|---|---|---|
| `name` | String? | Optional display name |
| `inviteCode` | String | Join code, 8 characters (6 on households created before Nov 2026 until changed); also indexed at `/invites/{code}` |
| `memberIds` | [String] | Firebase Auth UIDs with access — enforced by security rules |
| `ownerId` | String | UID of the creator |
| `memberNames` | [String]? | Shared display names, synced to every device |
| `joinCodes` | {uid: String}? | The invite code each account presented when joining. Written only by the joiner; read only by the security rules |
| `accounts` | {uid: {email, memberIndex}}? | Each phone writes only its own entry: its sign-in email and which member it is ("I am"). Settings shows each email beside its member |

### ChoreDoc — `…/chores/{id}`

| Field | Type | Description |
|---|---|---|
| `title` / `notes` | String / String? | Description |
| `assignedToMembers` | [Int] | Member indices; empty = Everyone |
| `dueDateType` | Int16 | 0=Specific date, 1=Week, 2=Month, 3=None |
| `dueDate` | Date? | A date within the selected day/week/month |
| `repeatInterval` | Int16 | 0=None, 1=Daily, 2=Weekly, 3=Biweekly, 4=Monthly, 5=Yearly |
| `isCompleted` / `completedAt` | Bool / Date? | Completion state (auto-cleaned after 1 month) |
| `completedByMembers` | [Int] | Who completed it |
| `categoryId` | String? | Links to a CategoryDoc |
| `upkeepItemId` | String? | Set on an Upkeep task: the item it's for |
| `everyDistance` / `dueDistance` | Int? | Repeats every N km (or mi) / the odometer reading it's next due at |
| `distanceDueDate` | Date? | When `dueDistance` is expected, estimated from the item's readings. The task is due on this or `dueDate`, whichever is first |
| `supplies` | [String]? | Parts to buy for it |
| `hiddenFromChores` | Bool? | Show only in Upkeep |

### ShoppingItemDoc — `…/shoppingItems/{id}`

| Field | Type | Description |
|---|---|---|
| `name` / `quantity` / `notes` | String / String? / String? | Item details |
| `store` / `itemType` | String? | Grouping keys (user-editable lists in Settings) |
| `assignedToMembers` | [Int] | Member indices; empty = Everyone |
| `isPurchased` / `purchasedAt` | Bool / Date? | Purchase state (auto-cleaned after 1 month) |
| `mealId` / `mealName` | String? | Set when the item was added from a meal's ingredient list — powers the badge that links back to the meal |
| `upkeepItemId` | String? | The Upkeep item it's for; powers the badge |
| `photoIds` | [String]? | Photo document IDs (also on meals, plants, wishes, upkeep items and service records) |

### MealDoc — `…/meals/{id}`

| Field | Type | Description |
|---|---|---|
| `name` | String? | Optional dish name (falls back to the meal type) |
| `day` | Date | Planned day (meals >1 month past are auto-cleaned) |
| `mealType` | String | breakfast / brunch / lunch / dinner / snack / dessert |
| `assignedToMembers` | [Int] | Who's cooking; empty = Everyone |
| `ingredients` | [MealIngredient] | Each has `name`, `have` (on hand? also set when its shopping item is checked off), `addedToList` |
| `isCompleted` / `completedAt` | Bool / Date? | Whether the meal was made |

### UpkeepItemDoc — `…/upkeepItems/{id}`

| Field | Type | Description |
|---|---|---|
| `name` / `kind` | String | "RAV4" / vehicle, furnace, washer… (unknown kinds show as Other) |
| `make` / `model` / `year` / `serial` | optional | Details; `serial` is the VIN on a vehicle |
| `purchaseDate` / `price` / `store` | optional | Purchase |
| `warrantyEnds` / `returnBy` | Date? | Deadlines, with reminders |
| `odometer` / `distanceUnit` | [{date, value}]? / String? | Readings, km or mi |
| `archivedAt` | Date? | Set = no longer owned; history kept |

### ServiceRecordDoc — `…/serviceRecords/{id}`

| Field | Type | Description |
|---|---|---|
| `itemId` / `choreId` | String / String? | The item, and the task it completed |
| `title` / `date` / `notes` | String / Date / String? | What was done |
| `odometer` / `cost` / `doneBy` / `photoIds` | optional | Reading, cost, a person or shop (stored as a name), receipts |

Neither collection is ever cleaned up automatically.

### HousePlantDoc and GardenPlantDoc — `…/housePlants/{id}` (indoor), `…/gardenPlants/{id}` (outdoor)

The same fields; where the stored name differs, outdoor is second.

| Field | Type | Description |
|---|---|---|
| `name` / `quantity` / `room` / `light` / `pot` / `notes` | String / optional | Plant details |
| `acquiredAt` or `plantedAt` / `createdAt` | Date? / Date | When you got it, when it was added |
| `photos`, or `photoIds` + `photoDates` | [{id, takenAt}]?, or [String]? + {id: Date}? | Dated photo IDs, up to 12 (`PlantPhoto.limit`) |
| `harvests` / `isAlwaysReady` | [{expectedDate, amount, isHarvested, harvestedAt}]? / Bool? | Dated harvests (empty = none), or ready whenever |
| `seasonEndedAt` | Date? | Outdoor only: done for the season |
| `photoReminder` | Bool? | Monthly reminder to take a photo |

### PlantCareDoc — `…/plantCare/{id}`

| Field | Type | Description |
|---|---|---|
| `plantId` | String | An indoor plant or a garden plant |
| `kind` / `title` | String / String? | water, mist, fertilize, rotate, trim, repot, custom (with a title) |
| `every` / `unit` / `winterEvery` | Int / String / Int? | Interval in days, weeks or months; a different one for winter |
| `nextDue` / `lastDoneAt` / `doneDates` | Date / Date? / [Date]? | Next date (counted from the day it's done) and recent history |
| `showInChores` | Bool? | Also list it in the Chores tab during the week before it's due |

Indoor plants are never cleaned up automatically; care jobs go when their plant does.

### Photos — `…/photos/{id}`, `…/photoUsage/count` and `/meta/photoUsage`

| Field | Type | Description |
|---|---|---|
| `jpeg` | Bytes | The photo, at most 400 KB (enforced by the rules). Never changed after upload |
| `createdAt` | Timestamp | Server time of upload |

`/meta/photoUsage` holds `count` (photos across the whole project), `lastHousehold` and `lastPhoto`. Every photo add or delete must change `count` by exactly one in the same batch and name that photo; the rules refuse a `count` over 2,000.

`/households/{id}/photoUsage/count` holds `count` (photos in that household) and `lastPhoto`, and moves the same way in the same batch, up to 200. It can only be deleted in the same batch as its household (`deleteHousehold` does), so it can't be reset to make room. **Required since Dec 14 2026** (`householdPhotoCountRequired()` returns `true`): every photo add or delete must move it, so builds older than 2.4 (4) can no longer add or delete photos. Until then it was checked only when sent; the switch was made once both phones ran 2.4 (4), after `python3 scripts/backfill-photo-counts.py` found no photos to count.

### CategoryDoc / CompletionLogDoc

Categories: `name`, `colorHex`, `iconName`, `sortOrder`. Completion logs: `choreId`, `completedAt`, `completedByMemberIndex` — powers per-person history.

---

## Security Rules

`firestore.rules` is the source of truth; deploy with `firebase deploy --only firestore:rules`.

- Household reads and updates require your UID in `memberIds`. Only the last remaining member can delete a household; its creator can't while others are in it, or after leaving.
- Household creation requires you to be the sole member and owner.
- Joining requires presenting the household's **current** invite code (`joinCodes.<your uid>`), adding only yourself and removing nobody. Knowing a household's document ID isn't enough, and an old code stops working once it's changed.
- Members can't change the owner, add other accounts, or remove anyone but themselves. The owner, while still a member, can remove one other account at a time, and only if the invite code changes in the same write.
- Photos: members only, at most 400 KB, never edited, and each add or delete must move the project-wide counter at `/meta/photoUsage` by exactly one in the same batch. The counter can't go above 2,000 or move without a matching photo. The household's own counter (`photoUsage/count`, max 200) works the same way; it's required once the rollout above is finished.
- **Size limits** on every document: at most 40 top-level fields, and caps per field (text length, list length, map size), e.g. titles 500 characters, notes 20,000, meal instructions 50,000, at most 10 photos (100 for an indoor plant) and 50 assignees per item. Households: name 100, invite code 20, at most 20 members and 25 linked accounts. Unknown fields are still allowed, so a newer app version's fields don't break older rules. The limits are generous (roughly 10× the largest real data) and only stop scripted junk. `scripts/test-firestore-rules.py` keeps a copy in `LIMITS`; `--scan-existing` checks every stored document against them, read-only.
- **Households per account:** creating a household must also add 1 to that account's counter at `/accountUsage/{uid}` in the same batch, and the rules refuse the 11th. The counter can't go down or be deleted, so deleting households doesn't reset it. Joining a household doesn't count.
- `python3 scripts/test-firestore-rules.py` checks all of this against the deployed rules (90 checks, including photo limits, the 200-per-household and 2,000 caps, size limits and the household cap; it creates and deletes its own household and guest accounts). Run it after every rules deploy. It also stops with a clear message if the daily write quota is used up, and fails if the last 24 hours of writes are far above normal (`--usage-only` runs just that check).
- Invite codes can only be created by someone who is in the household once the write lands (its creator, or a member changing the code), and only for the household's own current code — prevents invite forgery and spare codes.
- Invites allow `get` by exact code only — `list` is denied, so codes can't be enumerated by querying the collection.
- Every subcollection (`chores`, `categories`, `completions`, `shoppingItems`, `meals`, `savedMeals`, `trips`, `packingItems`, `gardenPlants`, `housePlants`, `plantCare`, `wishes`, `upkeepItems`, `serviceRecords`, `photos`) is member-only.

## Usage dashboard and alerts

`scripts/usage-dashboard.py` shows how much of the free plan is being used and warns before it runs out. It reads Cloud Monitoring and a few Firestore counts with the Firebase CLI's login (nothing extra to set up) and writes a self-contained page to `~/Library/Application Support/HouseholdApp/dashboard/index.html`, outside the repo because it holds project data.

```bash
python3 scripts/usage-dashboard.py --open
```

- **Today vs. the free plan:** writes (20,000), reads (50,000), deletes (20,000), stored data (1 GiB) and photos (the 2,000 cap), counted since midnight Pacific, when the quota resets.
- **Right now:** households, households created in the last 24 h, live listeners, active accounts.
- **Last 30 days:** writes per hour (48 h) and per day, reads, deletes, requests refused by the rules, active guest vs. signed-in accounts, and App Check verdicts once there are any. Hover for values; every chart has a table view.
- **Alerts** are macOS notifications when a check reaches Warning or Critical (thresholds in `THRESHOLDS`: e.g. writes 2,000 / 10,000 a day, photos 1,600 / 1,900, 30 active guest accounts a day, 10 new households in 24 h). Each check notifies once per level per day, and the dashboard notifies once a day if it can't read the metrics for 3 runs in a row (one failed run is usually the Mac waking briefly without network; if it says the CLI isn't logged in, run `firebase login`). `--test-notify` sends a sample.

**Abandoned households.** Every install starts a guest household in the cloud, and a guest who deletes the app can never get back to it. Firestore has no "last opened", but each member's sign-in account records when it was last used (it refreshes about hourly while the app is open), so:

```bash
python3 scripts/usage-dashboard.py --stale            # list households and a verdict for each; changes nothing
python3 scripts/usage-dashboard.py --stale --delete   # delete the "delete" ones, after typing a confirmation
```

- **delete:** no member account left; or only guests and nobody active for 180 days; or only guests, nothing but the default categories, and nobody active for 90 days.
- **review:** has a signed-in member and nobody active for 180 days. Never deleted by the script: they can come back on a new phone.
- Deleting removes everything in the household (photos one at a time, stepping the photo counter down), its invites, then the household. Guest sign-in accounts are left alone. The dashboard's "Abandoned households" tile runs the check once a day.

launchd regenerates it every hour (`scripts/com.householdapp.usage-dashboard.plist`); install or reload with `scripts/install-refresh-agent.sh com.householdapp.usage-dashboard`. Log: `~/Library/Logs/HouseholdApp/usage-dashboard.log`. The page reloads itself every 15 minutes. Each run costs a few Firestore reads.

For alerts by email even when the Mac is off, add alerting policies in Google Cloud Console → Monitoring → Alerting on `firestore.googleapis.com/document/write_count` (free).

---

## Repeat Logic

HouseholdApp uses a **rolling repeat** model:

- When you mark a repeating chore complete, it is **not archived** — its due date advances by the interval and a `CompletionLog` records the completion.
- Non-repeating chores are archived in place (`isCompleted = true`) and shown in the **Completed** section until auto-cleanup removes them a week later.

---

## Regenerating the Xcode Project

If you add new Swift files, regenerate the `.xcodeproj`:

```bash
cd ~/Coding/HouseholdApp
xcodegen generate
```

The source of truth is `project.yml` — never edit `project.pbxproj` by hand.

---

## Known Limitations / Future Ideas

- **No cross-device push notifications** (e.g. "your wife added an item") — would require Cloud Functions on Firebase's paid Blaze plan. Local due-date reminders work today.
- **No widget** — a home screen widget showing today's chores/meals via `WidgetKit`.
- **No drag-to-reorder** — `sortOrder` fields are in place; a `List` with `.onMove` would enable it.
- **No dashboard/scoreboard** — `CompletionLog` tracks per-person history; a stats view could show streaks and completion counts.

---

## Tech Stack

| Layer | Technology |
|---|---|
| UI | SwiftUI — every swipe-to-delete list stays mounted when empty, with its empty state as an overlay (swapping the `List` out mid-delete crashes UIKit) |
| Backend | Firebase — Cloud Firestore (real-time sync + offline cache), Firebase Auth (anonymous + Google) |
| Notifications | Local only (`UNUserNotificationCenter`) |
| Version | 2.3 — `MARKETING_VERSION` in `project.yml` (shown in Settings → About) |
| Settings storage | UserDefaults via `@AppStorage` (device-local prefs) |
| Minimum OS | iOS 17 |
| Language | Swift 5.9 |
| Project generation | xcodegen |

## Planning meals from a spreadsheet

Some people would rather plan a week (or a trip) in a spreadsheet than tap through a phone form. The Meals tab has a table icon that:

1. **Shares the template** (`MealPlanTemplate.xlsx`, also in this repo under `HouseholdApp/Resources/`). Open it in Excel, Google Sheets, or Numbers.
2. **Imports the filled-in file** — save as `.xlsx` (Google Sheets: *File › Download › Microsoft Excel*), pick it in the app.

**Sheets:** `Meals` (required — one row per meal), `Trips` and `Packing` (optional). Orange headers are required, blue are optional; hover a header for details, and the `Instructions` sheet has examples.

| Sheet | Required | Optional |
|---|---|---|
| Meals | Date, Meal (dropdown) — on the first row of each meal | Meal Name, Cook, Ingredient (one per row), Need to buy? (Yes/No dropdown), Trip Name, Recipe Link, Instructions, Notes |
| Trips | Trip Name, Start Date, End Date | Notes |
| Packing | Trip Name, Item | Section (dropdown) |

**Layout:** one ingredient per row. Put the Date and Meal on a meal's first row; list more ingredients on the rows underneath with Date/Meal left blank — they belong to the meal above. "Need to buy?" is a Yes/No dropdown that highlights orange on Yes (the portable stand-in for a checkbox — real Excel checkboxes don't survive Google Sheets or Numbers). Grey example rows ship in every sheet; type over them or leave them, the importer skips anything named "Example…".

**What gets created:** each row → a meal; each "Ingredients to Buy" entry → a shopping item linked to the meal; a Trip Name that doesn't exist → a new trip (dated from the Trips sheet, or spanning its meals' dates); meals on a trip put all their ingredients on the packing list under Food; Packing rows → packing items.

**Error-proofing:** headers, sheet names, and the Instructions sheet are locked in the template; dropdowns (Meal, Need to buy?, Section) and date validation guard the cells. On import, headers are matched case-insensitively with aliases, dates are accepted in most typed forms, blank rows are ignored, and every problem row is reported with its sheet and row number while the rest still import. Meals, items, and trips that already exist are skipped.

Regenerate the template after changing columns with `python3 scripts/make-meal-template.py` (needs `openpyxl`), and keep `MealPlanImporter.swift`'s aliases in sync.

## Design system (Impeccable)

The app's visual system is written down in [`DESIGN.md`](DESIGN.md) ("The Fridge Door": stock iOS structure, green tint, one color per household member, 12%-tinted capsule badges) and the product context in [`PRODUCT.md`](PRODUCT.md). Both were extracted from the existing code, not a redesign.

The [Impeccable](https://impeccable.style) skill is installed project-level in `.claude/skills/impeccable/`, so Claude Code sessions in this repo get `/impeccable critique|audit|polish|layout|… <screen>` and read those two files before UI work. Its engine binary (`scripts/bin/`) and the design-check hooks (`.claude/settings.local.json`) are gitignored; on a fresh clone run `npx impeccable install --providers=claude --scope=project` to restore them. Update with `npx impeccable update`. The automatic detector hook only scans web files (HTML/CSS/JSX), so it stays silent on SwiftUI edits; the commands and the iOS guidance still apply.

