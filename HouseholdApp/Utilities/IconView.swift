// IconView.swift
// HouseholdApp
//
// Shared icon rendering + picker that supports both SF Symbols and emoji.
// Use AppIcon / AppIconLabel anywhere you'd use Image(systemName:) / Label(_, systemImage:).
// Use IconPickerSection inside a Form to let users choose an icon.

import SwiftUI

// ── Detection ─────────────────────────────────────────────────────────────────

extension String {
    /// True when this string is an emoji/unicode character rather than an SF Symbol name.
    /// SF Symbol names are pure ASCII (letters, digits, dots, hyphens), so any
    /// non-ASCII scalar means it's an emoji.
    var isEmojiIcon: Bool {
        unicodeScalars.contains { $0.value > 127 }
    }
}

// ── AppIcon ───────────────────────────────────────────────────────────────────

/// Renders either an emoji (Text) or an SF Symbol (Image), depending on the name.
struct AppIcon: View {
    let name: String
    /// nil = inherit the surrounding foreground style (inside a `.tagPill`,
    /// its contrast-adjusted color).
    var color: Color? = .primary
    var font: Font = .body

    var body: some View {
        if name.isEmojiIcon {
            Text(name).font(font)
        } else if let color {
            Image(systemName: name).font(font).foregroundStyle(color)
        } else {
            Image(systemName: name).font(font)
        }
    }
}

// ── AssigneeBadges ────────────────────────────────────────────────────────────

/// Who an item is assigned to, shown on list rows: a small initial avatar per
/// member ("J", "S") in that member's color, so it reads without relying on
/// color alone. Everyone gets the two-person glyph in Everyone purple. Shows up
/// to three avatars, then "+N".
struct AssigneeBadges: View {
    @EnvironmentObject private var appSettings: AppSettings
    let indices: [Int]
    @ScaledMetric(relativeTo: .caption2) private var size: CGFloat = 20

    var body: some View {
        let sorted = indices.sorted()
        HStack(spacing: 3) {
            if sorted.isEmpty {
                avatar(color: .purple) {
                    Image(systemName: "person.2.fill").font(.caption2)
                }
            } else {
                ForEach(sorted.prefix(3), id: \.self) { idx in
                    avatar(color: appSettings.memberColor(at: idx)) {
                        Text(appSettings.memberInitials(at: idx))
                            .font(.caption2.weight(.bold))
                            .minimumScaleFactor(0.7)
                            .lineLimit(1)
                    }
                }
                if sorted.count > 3 {
                    Text("+\(sorted.count - 3)").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sorted.isEmpty
            ? "Everyone"
            : sorted.map { appSettings.memberName(at: $0) }.joined(separator: " and "))
    }

    /// Twelve Percent Rule: a soft wash of the member's color, with the letter
    /// in that color shaded just enough to read (4.5:1).
    private func avatar<Content: View>(color: Color, @ViewBuilder content: () -> Content) -> some View {
        content()
            .readableText(color, wash: 0.15)
            .frame(width: size, height: size)
            .background(color.opacity(0.15), in: Circle())
    }
}

// ── MemberFilterMenu ──────────────────────────────────────────────────────────

/// Toolbar dropdown that filters a list to one member's items (plus
/// Everyone's). Replaces the old segmented "All / Me / Partner" bar, which
/// cramped with more than three members or long names. `selection` is -2 for
/// All, otherwise a member index. The label names the current choice, and the
/// icon fills while the list is narrowed so a filtered list is obvious.
struct MemberFilterMenu: View {
    @EnvironmentObject private var appSettings: AppSettings
    @Binding var selection: Int

    static let all = -2
    private var isFiltered: Bool { selection >= 0 }

    var body: some View {
        Menu {
            Picker("Show items for", selection: $selection) {
                Text("All").tag(Self.all)
                ForEach(Array(appSettings.members.indices), id: \.self) { idx in
                    Text(appSettings.memberName(at: idx)).tag(idx)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: isFiltered
                      ? "line.3.horizontal.decrease.circle.fill"
                      : "line.3.horizontal.decrease.circle")
                Text(isFiltered ? appSettings.memberName(at: selection) : "All")
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 110)
            }
            .font(.subheadline.weight(.medium))
        }
        .accessibilityLabel("Filter by person")
        .accessibilityValue(isFiltered ? appSettings.memberName(at: selection) : "All")
        // Reset if the selected member was removed in Settings.
        .onChange(of: appSettings.members.count) { _, count in
            if selection >= count { selection = Self.all }
        }
    }
}

// ── AppIconLabel ──────────────────────────────────────────────────────────────

/// Drop-in replacement for Label(title, systemImage:) that supports emoji icons.
struct AppIconLabel: View {
    let title: String
    let icon: String
    /// nil = inherit (use nil inside `.tagPill` so the icon gets its
    /// readable color too).
    var color: Color? = .primary
    /// Icon size; row tags pass `.caption2` to match their text.
    var iconFont: Font = .body

    var body: some View {
        Label {
            Text(title)
        } icon: {
            AppIcon(name: icon, color: color, font: iconFont)
        }
    }
}

// ── IconPickerSection ─────────────────────────────────────────────────────────

/// A Form Section containing a Symbols / Emoji segmented picker + grid.
/// Bind `iconName` — it holds either an SF Symbol name or an emoji string.
struct IconPickerSection: View {
    @Binding var iconName: String
    var accentColor: Color = .blue

    @State private var tab: IconTab = .symbols

    enum IconTab: Hashable { case symbols, emoji }

    // ── SF Symbol list ────────────────────────────────────────────────────────
    static let sfSymbolOptions: [String] = [
        "fork.knife",   "cup.and.saucer.fill", "trash.fill",       "washer.fill",
        "shower",       "bed.double.fill",      "sofa.fill",        "chair.fill",
        "cart.fill",    "leaf.fill",            "figure.walk",      "car.fill",
        "house.fill",   "envelope.fill",        "phone.fill",       "pawprint.fill",
        "wrench.fill",  "lightbulb.fill",       "paintbrush.fill",  "scissors",
        "hammer.fill",  "archivebox.fill",      "bag.fill",         "star.fill",
    ]

    // ── Emoji list ────────────────────────────────────────────────────────────
    static let emojiOptions: [String] = [
        // Household & cleaning
        "🏠", "🛁", "🚿", "🪥", "🧹", "🧺", "🧻", "🧼", "🪣", "🧯",
        // Kitchen
        "🍽️", "🥘", "☕", "🍳", "🧊", "🫖",
        // Home items
        "🛏️", "🛋️", "🪑", "🚪", "🪟", "🔑",
        // Food & grocery
        "🍎", "🥦", "🥛", "🧀", "🥩", "🍞", "🥚", "🧈", "🥕", "🍋",
        // Shopping
        "🛍️", "🏪", "🏬", "📦", "🎁",
        // Tools & maintenance
        "🔧", "🔨", "🪛", "🔩", "⚙️", "🪜", "🔦", "💡", "🔋", "🪝",
        // Nature & outdoor
        "🌿", "🌱", "🌻", "🌳", "☀️", "🌙", "⭐", "🍂", "🌸",
        // Transport
        "🚗", "🚲", "✈️", "⛽",
        // Health & personal
        "💊", "💪", "🧴", "🩺",
        // Misc
        "❤️", "🎉", "📋", "🗑️", "📝", "💰", "🎯", "🏆",
    ]

    var body: some View {
        Section("Icon") {
            Picker("Icon type", selection: $tab) {
                Text("Symbols").tag(IconTab.symbols)
                Text("Emoji").tag(IconTab.emoji)
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if tab == .symbols {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible()), count: 6),
                    spacing: 14
                ) {
                    ForEach(Self.sfSymbolOptions, id: \.self) { icon in
                        // A Button per tile, not onTapGesture: VoiceOver
                        // needs the button trait, a name and the selection.
                        Button { iconName = icon } label: {
                        Image(systemName: icon)
                            .font(.title3)
                            .foregroundStyle(iconName == icon ? .white : accentColor)
                            .frame(width: 40, height: 40)
                            .background(
                                iconName == icon ? accentColor : accentColor.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .frame(minWidth: 44, minHeight: 44)   // tap target, not the tile
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(icon.symbolSpokenName)
                        .accessibilityAddTraits(iconName == icon ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            } else {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible()), count: 7),
                    spacing: 10
                ) {
                    ForEach(Self.emojiOptions, id: \.self) { emoji in
                        Button { iconName = emoji } label: {
                        Text(emoji)
                            .font(.title3)
                            .frame(width: 38, height: 38)
                            .background(
                                iconName == emoji
                                    ? accentColor.opacity(0.25)
                                    : accentColor.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 8)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(iconName == emoji ? accentColor : .clear, lineWidth: 2)
                            )
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(iconName == emoji ? .isSelected : [])
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .onAppear {
            tab = iconName.isEmojiIcon ? .emoji : .symbols
        }
        .onChange(of: iconName) { _, new in
            // Keep tab in sync if icon is changed from outside (e.g. onAppear populate)
            let expected: IconTab = new.isEmojiIcon ? .emoji : .symbols
            if tab != expected { tab = expected }
        }
    }
}

// ── Row tags ──────────────────────────────────────────────────────────────────

extension View {
    /// The tinted capsule used for tags on list rows (category, type, status…).
    /// Always one line: a tag never breaks between words.
    func tagPill(_ color: Color) -> some View {
        self
            .labelStyle(.tag)
            .font(.caption2.weight(.medium))
            .readableText(color, wash: 0.12)
            .lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

/// Icon and text tight together. Inside a List the default Label style pads
/// the icon to a fixed column width, leaving a wide gap inside small tags.
struct TagLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

extension LabelStyle where Self == TagLabelStyle {
    static var tag: TagLabelStyle { TagLabelStyle() }
}

/// Lays row tags out left to right, moving a whole tag to the next line when
/// the row runs out of room instead of squeezing tags until their text wraps
/// (an HStack splits "Basement" over two lines on a narrow row). A tag wider
/// than the whole row is truncated with "…".
struct TagRow: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, maxWidth: proposal.width ?? .infinity)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, maxWidth: bounds.width) {
            var x = bounds.minX
            for item in row.items {
                subviews[item.index].place(
                    at: CGPoint(x: x, y: y + (row.height - item.size.height) / 2),
                    proposal: ProposedViewSize(item.size))
                x += item.size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [(index: Int, size: CGSize)] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, maxWidth: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            if size.width > maxWidth {
                size = subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            if size.width == 0 && size.height == 0 { continue }   // empty conditional content
            let needed = current.items.isEmpty ? size.width : current.width + spacing + size.width
            if !current.items.isEmpty && needed > maxWidth {
                rows.append(current)
                current = Row()
            }
            current.width = current.items.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.items.append((index, size))
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}

// ── Readable tinted text ──────────────────────────────────────────────────────

extension View {
    /// Text in `color` on a `wash` of the same color, shaded toward black
    /// (light mode) or white (dark mode) until it reaches 4.5:1 (WCAG AA),
    /// or 7:1 when Increase Contrast is on.
    /// Full-strength yellow, orange, green or mint on a 12% wash is under
    /// 2:1 in light mode; most colors need no change in dark mode.
    func readableText(_ color: Color, wash: Double) -> some View {
        modifier(ReadableTextModifier(color: color, wash: wash))
    }
}

private struct ReadableTextModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    let color: Color
    let wash: Double

    func body(content: Content) -> some View {
        // Increase Contrast (Settings → Accessibility → Display) asks for 7:1.
        let target = contrast == .increased ? 7.0 : 4.5
        content.foregroundStyle(ReadableColor.text(color, wash: wash, dark: scheme == .dark, target: target))
    }
}

enum ReadableColor {
    /// Rows sit on white (light) or secondarySystemGroupedBackground (dark).
    private static let lightRow: RGB = (1, 1, 1)
    private static let darkRow: RGB = (28 / 255, 28 / 255, 30 / 255)

    typealias RGB = (r: Double, g: Double, b: Double)

    static func text(_ color: Color, wash: Double, dark: Bool, target minimum: Double = 4.5) -> Color {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
        else { return color }
        let fg: RGB = (Double(r), Double(g), Double(b))
        let row = dark ? darkRow : lightRow
        let bg = mix(row, fg, wash * Double(a))
        let target: RGB = dark ? (1, 1, 1) : (0, 0, 0)

        var text = fg
        var step = 0
        while contrast(text, bg) < minimum && step < 20 {
            step += 1
            text = mix(fg, target, Double(step) * 0.05)
        }
        if step == 0 { return color }
        return Color(.sRGB, red: text.r, green: text.g, blue: text.b, opacity: 1)
    }

    private static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB {
        (a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t)
    }

    private static func luminance(_ c: RGB) -> Double {
        func ch(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b)
    }

    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}

// ── Spoken names for picker tiles ─────────────────────────────────────────────

extension String {
    /// "fork.knife" → "fork knife", "cart.fill" → "cart". For VoiceOver
    /// labels on SF Symbol tiles.
    var symbolSpokenName: String {
        let drop: Set<String> = ["fill", "circle", "square", "rectangle", "and"]
        let words = split(separator: ".").map(String.init).filter { !drop.contains($0) }
        return (words.isEmpty ? [self] : words).joined(separator: " ")
    }
}
