---
name: HouseholdApp
description: A shared household board for chores, shopping, meals, plants, packing, and wishes.
colors:
  household-green: "#2E7A4C"
  household-green-dark: "#45A86D"
  household-green-high-contrast: "#1F5C38"
  household-green-dark-high-contrast: "#6CCB93"
  member-blue: "#007AFF"
  member-pink: "#FF2D55"
  member-green: "#34C759"
  member-orange: "#FF9500"
  member-teal: "#30B0C7"
  member-red: "#FF3B30"
  member-mint: "#00C7BE"
  member-indigo: "#5856D6"
  everyone-purple: "#AF52DE"
  status-overdue: "#FF3B30"
  status-done: "#34C759"
  grouped-background: "#F2F2F7"
  card-background: "#FFFFFF"
  label: "#000000"
  secondary-label: "#3C3C4399"
typography:
  large-title:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "34px"
    fontWeight: 400
  title:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "20px"
    fontWeight: 400
  headline:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "17px"
    fontWeight: 600
  body:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "17px"
    fontWeight: 400
  section-label:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "15px"
    fontWeight: 600
  meta:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "12px"
    fontWeight: 400
  badge:
    fontFamily: "SF Pro, -apple-system, system-ui"
    fontSize: "11px"
    fontWeight: 500
  code:
    fontFamily: "SF Mono, ui-monospace, monospace"
    fontSize: "22px"
    fontWeight: 400
rounded:
  tile: "8px"
  panel: "12px"
  feature: "14px"
  pill: "999px"
spacing:
  hairline: "2px"
  badge-x: "6px"
  sm: "8px"
  md: "16px"
  touch: "44px"
components:
  badge-member:
    backgroundColor: "{colors.member-blue}"
    textColor: "{colors.member-blue}"
    typography: "{typography.badge}"
    rounded: "{rounded.pill}"
    padding: "2px 6px"
  check-button:
    textColor: "{colors.secondary-label}"
    size: "{spacing.touch}"
  check-button-done:
    textColor: "{colors.status-done}"
    size: "{spacing.touch}"
  icon-tile:
    backgroundColor: "{colors.household-green}"
    textColor: "{colors.household-green}"
    rounded: "{rounded.tile}"
    size: "40px"
  icon-tile-selected:
    backgroundColor: "{colors.household-green}"
    textColor: "{colors.card-background}"
    rounded: "{rounded.tile}"
    size: "40px"
  feature-header:
    backgroundColor: "{colors.household-green}"
    rounded: "{rounded.feature}"
  section-header:
    backgroundColor: "{colors.grouped-background}"
    textColor: "{colors.secondary-label}"
    typography: "{typography.section-label}"
    padding: "5px 16px"
---

# Design System: HouseholdApp

## Overview

**Creative North Star: "The Fridge Door"**

MapleHome (repo: HouseholdApp) is the shared surface a family glances at on the way past: everyone's stuff is on it, each person's things are recognisable by color at a glance, and nothing on it is precious. It is a native iOS app first. The structure is stock UIKit-era iOS (bottom bar, navigation stacks, sheets, inset grouped lists), and personality lives only in the layer iOS leaves open: the green tint, per-person color, SF Symbols, and soft tinted badges.

Density is that of a good to-do list: one line of title, one line of quiet metadata, a big round check target on the left. Color carries meaning (who, what kind, how urgent) rather than decoration, which is why it can be plentiful without being loud: every colored fill is a 12% wash of its color, and full-strength color is reserved for the glyph or text on top of it.

**Key Characteristics:**
- Stock iOS structure; system text styles throughout, so Dynamic Type works.
- Color = identity: one color per household member, purple for Everyone, a chosen color per category.
- Soft tinted capsules for metadata (assignee, garden, trip, meal links).
- Large circular check targets (44 pt) with a haptic on toggle.
- Light, Dark, or System appearance, chosen per device in Settings.

## Colors

A bright, playful, many-hued palette held together by one rule: color is always tinted, never flooded.

### Primary
- **Household Green** (#2E7A4C light / #45A86D dark): the app tint (`AccentColor`, which has a dark-appearance variant). Toolbar buttons, links, selected icon tiles, toggles. The one color that belongs to the app rather than to a person. The light value was #45A86D until Dec 2026, which is only 2.97:1 on white; #2E7A4C is 5.24:1 on white and 4.70:1 on the grouped background, so tint-colored text passes WCAG AA.

### Secondary
- **Member colors**, assigned by member index and cycling: Member Blue (#007AFF), Member Pink (#FF2D55), Member Green (#34C759), Member Orange (#FF9500), Member Teal (#30B0C7), Member Red (#FF3B30), Member Mint (#00C7BE), Member Indigo (#5856D6). Used on assignee badges and note authorship in Wants.
- **Everyone Purple** (#AF52DE): items assigned to the whole household.

### Tertiary
- **Category colors** are user-chosen hex values stored on each category (defaults like Kitchen #FF6B6B, Bathroom #4ECDC4, Laundry #45B7D1). They tint the category's icon and badge exactly like member colors.

### Neutral
- **Grouped Background** (#F2F2F7, `systemGroupedBackground`): the canvas behind inset lists and the sticky section headers.
- **Card Background** (#FFFFFF, `secondarySystemGroupedBackground`): list cells.
- **Label / Secondary Label** (`label`, `secondaryLabel`): titles and the quiet metadata line. Secondary is the most-used foreground in the app.

Hex values above are the light-appearance system values; in code they are always the semantic SwiftUI colors (`.blue`, `.secondary`, `Color(.systemGroupedBackground)`), which adapt to Dark Mode and Increase Contrast.

### Named Rules
**The Twelve Percent Rule.** A colored background is the color at 12% opacity (0.1–0.15 for emphasis panels), with the color on the glyph or text above it. Text and small glyphs on a wash go through `.readableText(color, wash:)` (or `.tagPill`, which calls it): it keeps the color but shades it toward black in light mode, or white in dark, until it reaches 4.5:1. Full-strength yellow, orange, green and mint text on a 12% wash is under 2:1 in light mode. Never a solid colored chip with white text, except a selected icon tile.

**The Red Means Late Rule.** Red text is reserved for overdue dates and overdue section headers, and destructive actions. Don't use it for decoration, even though red is also a member color slot.

**The Semantic Color Rule.** Use SwiftUI system colors, never raw hex, for anything except user-chosen category colors.

## Typography

**Display Font:** SF Pro (system)
**Body Font:** SF Pro (system)
**Label/Mono Font:** SF Mono, only for invite codes

**Character:** Entirely the system face at system text styles. The hierarchy is made with weight (semibold section labels, medium badges) and the secondary color, not with size jumps.

### Hierarchy
- **Large Title** (regular, 34 pt): navigation titles on top-level tabs, and the empty-state hero icon.
- **Title 2 / Title 3** (regular, 22/20 pt): the check-button glyph and row icons.
- **Headline** (semibold, 17 pt): emphasized row titles and confirmations.
- **Body** (regular, 17 pt): row titles. Completed items get strikethrough and `secondary` color.
- **Subheadline Semibold** (semibold, 15 pt): section headers in lists ("Overdue", "Today", "This Week"), with a count in caption beside them.
- **Caption** (regular, 12 pt): the metadata line under a title: due date, store, quantity.
- **Caption 2 Medium** (medium, 11 pt): text inside badges.

### Named Rules
**The Text Style Rule.** Always `.font(.caption)` style tokens, never fixed point sizes. The only fixed sizes allowed are decorative empty-state and celebration glyphs.

## Layout

Single-column, full-width iOS lists. Content sits in `.insetGrouped` lists; sticky section headers sit on the grouped background with 16 pt side and 5 pt vertical padding. A row is: 44×44 pt check target, then a VStack of title and caption metadata with badges, then any trailing icon. Lists that support assignment get a person filter in the toolbar, not a bar above the list. Badges space at 2 pt vertical / 6 pt horizontal padding. Forms are stock `Form` sections with headers and explanatory footers.

## Elevation & Depth

Flat. Depth comes from iOS's own layering: grouped background behind white cells, sheets over the current screen, navigation pushes. The app defines no shadows.

**The Platform Depth Rule.** If something needs to feel raised, present it as a sheet or put it in its own list section, never add a shadow.

## Shapes

Three corner sizes and two pure geometric shapes: 8 pt for small icon tiles in pickers, 12 pt for content panels (voice transcript, parsed result, sign-in button), 14 pt for the large icon header at the top of category, store, and item-type forms. Badges are capsules; check buttons and member avatars are circles. A selected emoji tile adds a 2 pt stroke in its accent color.

## Components

### Check Button
The signature interaction. An SF Symbol `circle` in secondary color that becomes `checkmark.circle.fill` in green when done, at Title 2 inside a 44×44 pt hit area. Toggling plays a haptic; the completed row drops to 60% opacity with a struck-through title.

### Badges (chips)
- **Style:** Caption 2 Medium text in the badge's color (contrast-adjusted to 4.5:1 by `.readableText`), on a 12% wash of the same color, capsule shape, 2×6 pt padding. Often led by a small SF Symbol at Caption 2 size, 3 pt from the text. Build them with `.tagPill(color)` (Utilities/IconView.swift), which sets all of that.
- **Always one line:** a badge never wraps inside itself. A row's badges sit in a `TagRow`, which moves a whole badge to the next line when the row runs out of room (an HStack squeezed them until "Basement" split over two lines). A badge wider than the whole row truncates with "…". Plain caption metadata in the same row ("Every 2 Weeks", "3 ingredients") is `lineLimit(1)` too, and the trailing date/store column is fixed-size so it never wraps.
- **Variants:** category, garden "Growing" hint, trip, meal link. Tappable link badges route to the other tab.

### Assignee Avatars
Who an item belongs to, at the trailing edge of every row (`AssigneeBadges`): a 20 pt circle (scales with Dynamic Type) holding the member's initial in bold Caption 2, in the member color (contrast-adjusted by `.readableText`) on a 15% wash of it. Two letters ("Jo", "Je") when two members share an initial. Everyone is the two-person glyph in Everyone purple, same treatment. Up to three avatars, then "+N". Never identify a person by color alone: the letter is the identity, the color is the reinforcement.

### Lists and Rows
- **Container:** `.insetGrouped` list; white cells on the grouped background.
- **Row:** check button, Body title, Caption metadata in secondary (red when overdue), trailing badges.
- **Swipe actions:** leading = positive (Restore green, Archive); trailing = destructive Delete, which keeps the system red (never set an explicit root `.tint`). A single-item delete is immediate and shows the Undo banner; deleting anything with children (a trip and its packing list) goes through a confirmation alert naming the count.
- **Tap to edit:** the whole row is a button (`.rowTap`) that dims while pressed; check circles and link badges inside it keep their own taps.

### Undo Banner
After a delete: a single line ("Deleted \"Milk\"") with an Undo text button, on `.regularMaterial` with 12 pt corners, 16 pt inset, just above the tab bar. Stays 5 seconds (30 while VoiceOver or Switch Control is running, since reaching it takes longer), announced to VoiceOver. It slides in only when Reduce Motion is off. It's the only floating element in the app, and it carries no shadow.

### Person Filter
A toolbar dropdown (`MemberFilterMenu`) at the trailing edge, before Add: the filter glyph plus the current choice in Subheadline medium tint ("All" or the member's name, truncated past 110 pt). The glyph fills while narrowed, so a filtered list is never mistaken for the whole list. The menu lists All, then each member, with a checkmark on the current one. Filtering shows items assigned to Everyone too. Replaced a segmented bar, which cramped past three members and stacked two bars on Shopping.

### Quantity Badge
On shopping rows, after the name: the quantity in Caption 2 semibold blue on a 12% blue capsule, like every other row badge. (It was solid blue with white text until Nov 2026, the one Twelve Percent Rule breach.)

### Photo Strip
A "Photos" form section (meals, shopping items, plants, upkeep items, service records; and live on the Wants detail screen). Empty: one "Add Photo" row with a camera glyph in tint. With photos: a horizontal row of 72 pt square thumbnails, 8 pt corners, 8 pt apart, then a 72 pt add tile (tint `+` on a 12% accent wash, same corners); uploads show as a spinner tile on `secondarySystemFill`. Add opens a menu: Take Photo, Choose from Library. A thumbnail opens a full-screen black pager with Done and a trash button (confirmed). On rows, a Caption 2 secondary `photo` glyph sits after the name when an item has photos. Errors show as one Caption red line under the strip.

### Upkeep Rows
Item rows: a 36 pt `UpkeepIcon` tile (teal glyph on a 12% wash, 8 pt corners, scales with text), the name, then caption lines for what's next and what was last done. Task rows reuse the chore row's check circle with the due line in Caption (red when overdue, "About" before an estimated date) and a trailing cart button for parts, tertiary once they're all on the list. Elsewhere an item is a teal `.tagPill` with its kind's icon that opens it in Upkeep. A label with a trailing value (Odometer) stacks at accessibility text sizes (`dynamicTypeSize.isAccessibilitySize`) instead of splitting the word.

### Icon Picker Tiles
40×40 pt tiles, 8 pt corners, six per row. Unselected: accent glyph on a 12% accent wash. Selected: white glyph on solid accent. The one place solid color with white is allowed. Every tile (symbols, emoji, and the category color circles) is a `Button` with `.buttonStyle(.plain)`, an `.accessibilityLabel` (`symbolSpokenName` for symbols, the color's name for colors; an emoji reads itself) and `.isSelected` when chosen. Never `.onTapGesture`: VoiceOver can't find or activate it.

### Feature Header
At the top of category, store, and item-type forms: a large icon on a 12% wash of the item's color, 14 pt corners, centered.

### Navigation
A scrolling bottom bar in the system `.bar` material, with SF Symbol tab icons and Caption 2 labels: five tabs visible, snapping to whole tabs, swipeable, with a tint-colored chevron at either end when more tabs lie that way (hidden, keeping its space, when not). The selected tab is tint color, the others secondary. Custom because a stock tab bar forces a More screen past five tabs; it is the one deliberate exception to stock chrome, and it should stay visually indistinguishable from a system tab bar apart from the arrows. Which tabs show and their order are user-configurable per device (Settings → Tabs); with five or fewer shown, the arrows never appear. Inline titles on sheets and detail screens; toolbar actions (add, mic) are SF Symbols in the tint color; anything less obvious goes in a "…" menu with text labels (Meals: My Meals, Plan from Spreadsheet).

### Ad Banner
One full-width banner (50 to 90 pt tall, chosen by Google for the width) between the tab content and the bottom bar on the same `.bar` material, with a divider above and 6 pt of space above and below so a tap meant for a tab never lands on it. No space is held before an ad loads, and it collapses while the keyboard is up. It is the only ad placement: never inside a list, on a sheet, full screen or during first-launch setup. Read by VoiceOver as "Advertisement".

### Sync Banner
A full-width strip at the top of RootView, above every tab: SF Symbol plus one footnote sentence, on a 12% wash (secondary for offline, orange for "not synced yet") over the `.bar` material. Shown only while there's something to say; announced to VoiceOver when it appears.

### Welcome (first launch)
A `fullScreenCover` NavigationStack of stock `Form`/`List` pages, each with one `.borderedProminent` button pinned to the bottom in a `.bar` inset. The intro is the only non-Form page: a 72 pt house glyph on a 14 pt-corner accent wash, a Large Title, and feature rows (44 pt icon tiles on 12% washes, headline + secondary subheadline). Choice rows ("Start a new household" / "Join") are plain-style buttons with a chevron, so their secondary text stays secondary.

### Settings Rows
The Settings root is an inset grouped list of areas, like the Garmin Connect app: a profile row first (52 pt circle with the "I am" member's initials on a 12% wash of their color, Title 3 semibold name, secondary account line), then grouped sections. Each row is a `SettingsRow`: a 32 pt icon tile with 8 pt corners (12% wash, full-color glyph; never a solid tile), a body title, and either a caption subtitle under it or a secondary value on the right, then the system chevron. External links swap the chevron for a tertiary `arrow.up.right`. Pages pushed from it are stock `Form`s with inline titles.

### Paywall
A sheet (`PaywallView`) on the grouped background: 64 pt star glyph on a 14 pt-corner accent wash, a Title 2 bold headline naming what was tapped, a secondary "one purchase covers your household" line, a white 12 pt-corner card of Premium features (28 pt-wide accent glyph column), then plan rows as 12 pt-corner cards with a radio glyph, plan name, an accent capsule badge ("Save 16%", "Pay once"), caption terms and the price; the selected row gets a 2 pt accent stroke. One `.borderedProminent` buy button pinned in a `.bar` inset; Restore, the renewal terms and Terms/Privacy links in caption below the plans. "Not Now" closes it. Locked tabs use a `ContentUnavailableView` with a prominent "See Plans" button.

### Empty States
`ContentUnavailableView` with an SF Symbol and one sentence telling the user the gesture or button that fills the screen.

## Accessibility

Target: WCAG 2.1 AA in both appearances. The Dec 2026 audit (12 findings) fixed every item below; keep them fixed.

- **Contrast.** Text is 4.5:1, glyphs and control boundaries 3:1. Tint-colored text uses `AccentColor` (light #2E7A4C). Colored text on a wash goes through `.readableText` / `.tagPill`; never `.foregroundStyle(color)` on top of `color.opacity(…)`. A new color role gets its ratio checked in light and dark before it ships.
- **Every control has a name, a role and a state.** Tappable things are `Button`s (or `.rowTap`), never `.onTapGesture`. Icon-only buttons get `.accessibilityLabel`. Selection grids add `.accessibilityAddTraits(.isSelected)`. Pickers get a real title even when `.labelsHidden()` (`Picker("Requirement type", …)`, not `Picker("", …)`).
- **Text inputs are named.** A `TextEditor` has no label of its own; add `.accessibilityLabel("Notes")` (or what it holds). A section header doesn't count.
- **Rows read as one sentence.** Rows combine into a VoiceOver summary with `.accessibilityLabel` (name, status, due, who), and decorative glyphs are hidden.
- **Nothing is color-only.** People are initials, not dots; selection has a checkmark or stroke as well as color; overdue says "Overdue".
- **Time limits stretch.** Anything that disappears on a timer (the Undo banner) waits 30 s when `UIAccessibility.isVoiceOverRunning` or `isSwitchControlRunning`.
- **Dynamic Type.** System text styles only; sizes that sit beside text, and fixed-size glyphs like the voice mic, use `@ScaledMetric`; tags wrap whole into `TagRow` rather than clipping. The bottom bar stops at xLarge like a system tab bar, so its buttons show the Large Content Viewer on long-press, and its scroll arrows are 44 pt wide.
- **Motion.** Use `withMotion` (Utilities/Motion.swift) instead of `withAnimation`; with Reduce Motion on, banners appear without sliding, the check button doesn't bounce and the recording mic doesn't pulse.
- **Increase Contrast.** `AccentColor` has high-contrast variants (#1F5C38 light, 7.9:1; #6CCB93 dark, 8.6:1), and `.readableText` aims for 7:1 instead of 4.5:1. System secondary text (3.4:1 on white) is left as Apple ships it; it darkens under Increase Contrast.
- **Check it.** For UI changes, run the screen with VoiceOver (or the Accessibility Inspector) in the simulator and look at light and dark mode, and at the largest text size.

## Do's and Don'ts

### Do:
- **Do** use stock SwiftUI containers (`List`, `Form`, `NavigationStack`, `.sheet`, `ContentUnavailableView`) before building anything custom.
- **Do** give every person-related element its member color via `appSettings.memberColor(at:)`, and Everyone purple.
- **Do** tint backgrounds at 12% with the color on the glyph, made readable with `.readableText` / `.tagPill` (The Twelve Percent Rule).
- **Do** keep tap targets at 44×44 pt, add a haptic on toggles, and give rows a VoiceOver summary with `.accessibilityLabel`.
- **Do** check Light and Dark appearance; the user can force either in Settings.
- **Do** follow the Accessibility section: Buttons not tap gestures, named inputs and pickers, 4.5:1 text.

### Don't:
- **Don't** use fixed point sizes for text (`.caption2`, not `.system(size: 11)`).
- **Don't** use raw hex for system roles; only user-chosen category colors are hex.
- **Don't** add shadows, gradients, or custom navigation chrome (the bottom bar is the single exception).
- **Don't** use red for anything except overdue and destructive states.
- **Don't** put full-strength colored text straight on its own wash, or use `.onTapGesture` for anything a person taps.
