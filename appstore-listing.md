# MapleHome — App Store listing draft

Draft for App Store Connect. Character limits are Apple's; counts are in brackets.
Nothing here claims users, reviews or press the app doesn't have.
Screenshots: `appstore-screenshots/` (iphone-6.3 and ipad-13 are the uploaded sets).

**App Store Connect state (Dec 28 2026):** 2.5 (7) is live (submitted Dec 26, released Dec 27), Free,
147 countries: the EU is left out until the trader status is declared, and China mainland until its
security assessment and AI-content (AIGC) filings are done. Not offered on Mac or Vision Pro (no App Attest there,
and Firestore App Check is enforced). App Privacy published.
The screenshots are still the 2.4 set, so they don't show the Upkeep tab.

---

## App name  (max 30)

**MapleHome: Household Planner**  [28]

Fallback if "MapleHome" is taken: **MapleHome – Chores & Lists** [26]

## Subtitle  (max 30)

**Chores, lists & meals, shared**  [29]

## Promotional text  (max 170, can be changed any time without review)

> One shared place for the chores, shopping and meal plans of everyone you live with. Changes show on every phone in seconds. Free, no ads, no tracking.  [150]

## Keywords  (max 100, comma-separated, no spaces needed; don't repeat words from the name)

```
chores,chore chart,shopping list,grocery,meal planner,family,roommates,to do,garden,packing,shared
```
[98]

## Category

- Primary: **Productivity**
- Secondary: **Lifestyle**

## Description  (max 4,000)

This is the live 2.5 text.

```
Run the house together.

MapleHome is one shared place for the jobs, lists and plans of everyone you live with. Add something on your phone and it's on theirs in seconds, so nobody has to keep the list in their head.

CHORES
• Repeating chores come back on their own: daily, weekly, monthly, "every 6 months" or "the third Tuesday of every month"
• Assign a chore to one person, a few, or everyone
• Colour-coded categories and due dates, with overdue and today at the top
• Swipe to finish, with a history of who did what

SHOPPING
• One list everyone adds to, sorted by store or by type
• Add a "need by" date and a photo of the exact brand
• Items you're already growing in the garden are flagged before you buy them

MEALS
• Plan the week by day and meal, with who's cooking
• Missing ingredients go straight onto the shopping list, linked back to the meal
• Save favourite meals and plan them again in one tap
• Plan a whole week in a spreadsheet and import it

AND MORE
• Garden: what you've planted and when it'll be ready to harvest
• Trips: packing lists by section, with trip meals feeding the food list
• Wants: research big purchases together, with must-haves, nice-to-haves and notes
• Upkeep: service history for cars and appliances, with receipts, warranty reminders and a PDF to hand to a buyer

QUICK TO USE
• Tap the mic and just say it: "we need milk and eggs" or "take out the garbage every Tuesday"
• Reminders for chores, shopping, harvests, trips and meals, set per phone
• Filter any list to one person
• Works offline; changes sync when you're back online
• Undo any delete

EASY TO SHARE
• Invite the people you live with by link or code. Kids count too: anyone can be on the list without having the app
• Start straight away with no account. Sign in with Apple or Google any time to keep your household if you change phones

PRIVATE BY DESIGN
• Free, with no ads and no tracking
• Your household's data is visible only to its members
• Delete your account and data from inside the app at any time

Built to be accessible, with VoiceOver labels, high-contrast colours, Dynamic Type and Reduce Motion support.
```

## For 2.6 (on TestFlight, not submitted)

Built after 2.5; add these when the next version goes in.

- Description, under AND MORE: `• Indoor plants: watering and care reminders, and a photo timeline of each plant`
- What's New: `• Indoor plants: a new side of the Plants tab (was Garden) with reminders you set for watering, feeding, repotting and more, plus monthly photos to see how each plant has grown`
- `docs/support.html`: a short "How do I set up plant reminders?" answer, once it's live.

## For 2.7 (banner ads, Plants tab, guides; build 10 on TestFlight, not submitted)

The text above is what's live (2.5), so it still says "no ads". **Change all of this when 2.7 is submitted, not before** (App Privacy changes show on the live listing as soon as they're published):

- Promotional text, last sentence: `Free, no ads, no tracking.` → `Free to use.`
- Description, under PRIVATE BY DESIGN: `• Free, with no ads and no tracking` → `• Free, with one small banner ad. Your lists are never shared with advertisers`
- What's New: `• MapleHome now shows a small banner ad above the bottom bar, which helps keep it free. You choose whether it can use tracking, and your household's lists are never shared with advertisers`
- Description: `• Garden: what you've planted and when it'll be ready to harvest` → `• Plants: indoor and outdoor, with care reminders and harvest dates`
- What's New: `• Garden is now Plants, with Indoor and Outdoor sides. Every plant gets care reminders, a photo timeline and optional harvests` and `• A how-to guide in every tab: tap the ?`
- App Review notes: `• From this version the app asks for an update when a newer one is on the App Store. It can't appear during review, since the build under review is the newest.`
- App Privacy, add to the table below, and answer **Yes** to tracking:

| Apple category | Linked | Tracking | Purposes |
|---|---|---|---|
| Identifiers → Device ID | Yes | **Yes** | Third-Party Advertising, Developer's Advertising, Analytics |
| Location → Coarse Location | Yes | No | same |
| Usage Data → Product Interaction | Yes | No | same |
| Usage Data → Advertising Data | Yes | No | same |
| Diagnostics → Crash Data | No | No | Analytics |
| Diagnostics → Performance Data, Other Diagnostic Data | No | No | Third-Party Advertising, Developer's Advertising, Analytics |

  (From the privacy manifest inside GoogleMobileAds 13.13.0; check it again after updating the SDK.)
- Age rating: answer **Yes** to advertising. Ads are limited to Google's General rating.
- App Review notes, replace `• No in-app purchases, ads or tracking.` with: `• No in-app purchases. One Google AdMob banner above the bottom bar. The App Tracking Transparency prompt appears on the main screen after first-launch setup, right after the notification prompt; ads show whether or not tracking is allowed.`

## What's New (2.5, live)

```
New: Upkeep. Keep the service history for your cars and appliances in one place, with receipts, warranty reminders and a PDF you can hand to a buyer.

Also in this update:
• Meal ingredients checked off the shopping list are now marked as bought in the meal
• The household owner can remove another account from the household
• Security, accessibility and reliability improvements
```

## URLs

- Support URL: https://jmadamic.github.io/HouseholdApp/support.html
- Privacy Policy URL: https://jmadamic.github.io/HouseholdApp/privacy.html
- Marketing URL (optional): https://jmadamic.github.io/HouseholdApp/

## Price and availability

- Price: Free
- In-app purchases: none (Premium is built but switched off)

---

## App Privacy questionnaire (matches PrivacyInfo.xcprivacy and docs/privacy.html)

Data collected — all **linked to the user**, used only for **App Functionality**, **not used for tracking**:

| Apple category | What it is in MapleHome |
|---|---|
| Contact Info → Email Address | Only if the person signs in with Apple or Google; shown to their household |
| Contact Info → Name | Household member names the household types in |
| Identifiers → User ID | Firebase account ID (anonymous until sign-in) |
| User Content → Photos or Videos | Photos attached to meals, shopping items, plants, Wants, Upkeep items and receipts |
| User Content → Other User Content | Chores, lists, meals, notes, service history (costs, serial numbers or VINs if entered) and everything else in the household |

Not collected: location, contacts, health, financial info, browsing/search history, usage data, diagnostics, advertising data.
"Do you or your third-party partners use data for tracking?" → **No**.

## Age rating answers

All "None" / "No": no violence, mature themes, gambling, contests, unrestricted web access, or medical content.
User-generated content is shared only inside a household the person was invited to, not publicly.
Expected rating: **4+**.

---

## App Review notes  (App Review Information → Notes)

```
Thank you for reviewing MapleHome.

NO LOGIN NEEDED
The app needs no account. On first launch it shows a short setup: tap "Get Started", then "Start a new household", enter any names, then Continue through the invite and tab screens. Behind the scenes the app uses an anonymous Firebase account, so everything works without signing in.

SIGN-IN IS OPTIONAL
Settings → Account offers Sign in with Apple and Sign in with Google. Signing in links the anonymous account so the household is kept if the user changes phones; nothing requires it.

ACCOUNT DELETION (Guideline 5.1.1(v))
Settings → Account → Delete Account. It deletes the account, any household where it is the only member (including photos), removes it from shared households, revokes Sign in with Apple / Google access, and clears the phone. The app then returns to first-time setup.

SHARING
Households are private. Others join with an invite code or link from Settings → Household Sharing. Joining needs a code from another device, so it can't be tried with one device. Creating a household and using every feature works on one device.

PERMISSIONS (each asked only when the feature is used)
• Notifications: local reminders only (no push)
• Camera: taking a photo to attach to an item (choosing from the library uses the system photo picker, which needs no permission)
• Microphone / Speech Recognition: optional voice entry (the mic button on each tab)

OTHER
• No in-app purchases, ads or tracking.
• Data is stored in Google Firebase (Firestore and Auth), visible only to members of the household.
• Uses only standard HTTPS encryption (ITSAppUsesNonExemptEncryption = NO).

Contact: [your name, phone and email go in the App Review contact fields]
```

## Sign-in information (App Review Information)

Leave **"Sign-in required"** unchecked; no demo account is needed.
