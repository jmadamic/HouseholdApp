// VoiceIntentParser.swift
// Turns a spoken sentence into a draft chore, shopping list, meal or packing
// list.
//
//   "take out the garbage every Tuesday"        → chore, weekly, next Tuesday
//   "we need 2 dozen eggs, milk and bread from Costco"
//                                               → 3 shopping items at Costco
//   "tacos for dinner Friday"                   → meal: Tacos, dinner, Friday
//   "pack sunscreen and towels for the cottage" → 2 packing items, Cottage trip
//
// Two implementations behind `VoiceIntentParsing`:
//  - RuleBasedVoiceIntentParser (here): on-device rules, works on every phone,
//    offline, instantly. Its date, repeat, member, store and trip resolvers are
//    also used by the AI parser, so dates are always computed by tested code.
//  - AppleIntelligenceVoiceParser (VoiceAIParser.swift): Apple's on-device
//    Foundation Models, on iOS 26+ phones with Apple Intelligence. It reads
//    looser phrasing; anything it can't do falls back to the rules.
//
// Nothing here creates a document: the result prefills a form or a review
// list the person confirms, so a misparse is a visible edit, never bad data.
// HouseholdAppTests/VoiceIntentParserTests.swift pins the behaviour.

import Foundation

// MARK: - Result

/// Which list the utterance is about.
enum VoiceIntentKind: String, Equatable, CaseIterable {
    case chore, shopping, meal, packing

    var label: String {
        switch self {
        case .chore:    return "Chore"
        case .shopping: return "Shopping"
        case .meal:     return "Meal"
        case .packing:  return "Packing"
        }
    }
}

/// One shopping or packing item.
struct VoiceItem: Equatable, Identifiable {
    var id = UUID()
    var name: String
    var quantity: String? = nil

    static func == (a: VoiceItem, b: VoiceItem) -> Bool {
        a.name == b.name && a.quantity == b.quantity
    }
}

struct VoiceTrip: Equatable {
    let id: String
    let name: String
    let startDate: Date
}

/// What the parser may use: the household's names, stores and trips, the tab
/// voice was opened from (the default kind when nothing says otherwise), and
/// "now" (injected so tests are stable).
struct VoiceContext {
    var members: [String]
    var stores: [String] = []
    var trips: [VoiceTrip] = []
    var defaultKind: VoiceIntentKind = .chore
    var now: Date = Date()
}

/// What we managed to extract. Everything is a best guess the person confirms.
struct VoiceIntent: Equatable {
    var kind: VoiceIntentKind = .chore
    /// Chore title or meal name ("" for a meal means just the meal type).
    var title: String = ""
    /// Shopping or packing items (kind .shopping / .packing).
    var items: [VoiceItem] = []
    /// Due / need-by / meal day.
    var date: Date? = nil
    /// True when a time of day was given, not just a day.
    var hasTime: Bool = false
    var repeatInterval: RepeatInterval = .none
    var customRepeat: CustomRepeatRule? = nil
    /// Member indices. Empty = everyone.
    var assignedMembers: [Int] = []
    /// A known store, matched case-insensitively.
    var store: String? = nil
    var mealType: MealType? = nil
    /// A known trip (packing items and meals).
    var tripId: String? = nil
    /// The original transcript, always kept so nothing is silently lost.
    var transcript: String = ""
    /// Set when Apple Intelligence produced this (shown on the review screen).
    var usedAppleIntelligence = false
}

// MARK: - Protocol

/// Seam for the model-backed parser; the UI only sees this.
protocol VoiceIntentParsing {
    /// Called when voice entry opens, before anything is said (warm-up).
    func prepare(context: VoiceContext)
    func parse(_ transcript: String, context: VoiceContext) async -> VoiceIntent
}

extension VoiceIntentParsing {
    func prepare(context: VoiceContext) {}
}

// MARK: - Rules-based implementation

struct RuleBasedVoiceIntentParser: VoiceIntentParsing {

    func parse(_ transcript: String, context: VoiceContext) async -> VoiceIntent {
        parseNow(transcript, context: context)
    }

    /// Synchronous entry point (tests, and the AI parser's fallback).
    func parseNow(_ transcript: String, context: VoiceContext) -> VoiceIntent {
        var intent = VoiceIntent()
        intent.transcript = transcript
        // Dictation uses curly apostrophes ("I’m") and ends with a period.
        var text = transcript
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .trimmingCharacters(in: CharacterSet(charactersIn: " \n.!?"))
        guard !text.isEmpty else { intent.kind = context.defaultKind; return intent }

        text = stripFillers(text)
        intent.kind = detectKind(text, context: context)

        // Order matters: people, repeats, trip, store and dates come out
        // first; whatever is left becomes the title or the items.
        let (afterMembers, members) = extractMembers(text, members: context.members)
        intent.assignedMembers = members
        text = afterMembers

        let (afterRepeat, rep) = extractRepeat(text)
        text = afterRepeat
        intent.repeatInterval = rep.interval
        intent.customRepeat = rep.custom

        if intent.kind == .packing || intent.kind == .meal {
            let (afterTrip, trip) = extractTrip(text, trips: context.trips)
            text = afterTrip
            intent.tripId = trip?.id
            if intent.kind == .packing, intent.tripId == nil {
                intent.tripId = Self.soleUpcomingTrip(context.trips, now: context.now)?.id
            }
        }

        if intent.kind == .shopping {
            let (afterStore, store) = extractStore(text, stores: context.stores)
            text = afterStore
            intent.store = store
        }

        if intent.kind == .meal {
            let (afterType, type) = extractMealType(text)
            text = afterType
            intent.mealType = type ?? .dinner
        }

        let when = extractDateDetailed(text, now: context.now)
        text = when.text
        intent.date = when.date
        intent.hasTime = when.hasTime

        // A repeat on a weekday ("every Tuesday", "every Tuesday night") is
        // due on the next one, at any time said; any other repeat with no day
        // said starts today.
        if let weekday = rep.weekday, !when.dayGiven,
           let day = Self.nextOccurrence(ofWeekday: weekday, onOrAfter: context.now) {
            if when.hasTime, let t = when.date {
                let c = Calendar.current.dateComponents([.hour, .minute], from: t)
                intent.date = Calendar.current.date(bySettingHour: c.hour ?? 9, minute: c.minute ?? 0, second: 0, of: day)
            } else {
                intent.date = day
            }
        }
        if intent.repeatInterval != .none, intent.date == nil {
            if let weekday = rep.weekday {
                intent.date = Self.nextOccurrence(ofWeekday: weekday, onOrAfter: context.now)
            } else {
                intent.date = Calendar.current.startOfDay(for: context.now)
            }
        }
        if intent.kind == .meal, intent.date == nil {
            intent.date = Calendar.current.startOfDay(for: context.now)
        }

        text = stripKindPhrases(text, kind: intent.kind)

        switch intent.kind {
        case .shopping, .packing:
            intent.items = splitItems(text)
            if intent.items.isEmpty {
                intent.items = [VoiceItem(name: tidy(transcript, fallback: transcript))]
            }
        case .chore:
            intent.title = tidy(text, fallback: transcript)
        case .meal:
            // One meal per sentence: "chili on Sunday, and pancakes…" keeps chili.
            intent.title = tidy(splitRaw(text).first ?? text, fallback: "")
        }
        return intent
    }

    // MARK: Fillers

    /// Conversational scaffolding at the start: "please", "remind me to",
    /// "Alex needs to" (after the name is taken), "add a task to".
    static let leadingFillers = [
        "hey", "okay", "ok", "so", "um", "uh", "ugh", "hmm", "actually", "i think", "maybe",
        "please", "can you", "could you", "would you",
        "we should probably", "should probably", "we should", "i should", "probably",
        "don't forget to", "dont forget to", "remember to", "make sure to", "make sure",
        "don't forget", "dont forget", "remember",
        "remind me to", "remind me", "go ahead and", "let's", "lets",
        "add a task to", "add a task", "add task to", "add task", "new task",
        "add a chore to", "add a chore", "add chore to", "add chore", "new chore",
        "i need to", "we need to", "need to", "needs to", "i have to", "we have to",
        "have to", "has to", "gotta", "should", "will", "to",
    ]

    private func stripFillers(_ text: String) -> String {
        var out = text
        var changed = true
        while changed {
            changed = false
            for phrase in Self.leadingFillers {
                if let stripped = Self.removePrefix(phrase, from: out) {
                    out = stripped
                    changed = true
                }
            }
        }
        return out
    }

    // MARK: Kind

    /// Explicit words win, earliest first; then weak signals (a known store,
    /// a leading quantity, a bare list of things); then the tab's default.
    func detectKind(_ text: String, context: VoiceContext) -> VoiceIntentKind {
        let lower = text.lowercased()
        let cues: [(VoiceIntentKind, String)] = [
            (.shopping, #"\b(shopping|grocery) list\b"#),
            (.shopping, #"\bgroceries\b"#),
            (.shopping, #"^(buy|purchase|order)\b"#),
            (.shopping, #"\b(we|i)('re| are|'m| am)? (all |totally |completely )?out of\b"#),
            (.shopping, #"\b(running |we're |we are )?low on\b"#),
            (.shopping, #"\b(we|i) need (?!to\b)"#),
            (.shopping, #"^need (?!to\b)"#),
            (.shopping, #"^(get|grab) (some|more)\b"#),
            (.shopping, #"\bpick up some\b"#),
            (.packing,  #"\bpacking list\b"#),
            (.packing,  #"^(pack|bring)\b"#),
            (.packing,  #"\bto pack\b"#),
            (.meal,     #"\bmeal plan\b"#),
            (.meal,     #"\b(for|at) (breakfast|brunch|lunch|dinner|supper|dessert)\b"#),
            (.meal,     #"^(breakfast|brunch|lunch|dinner|supper)\b"#),
            (.meal,     #"\b(we're|we are) having\b"#),
            (.chore,    #"\b(task|chore|to ?do)\b"#),
        ]
        var best: (VoiceIntentKind, Int)?
        for (kind, pattern) in cues {
            if let m = Self.firstMatch(in: lower, pattern: pattern) {
                let at = m.location
                if best == nil || at < best!.1 { best = (kind, at) }
            }
        }
        if let best { return best.0 }

        // "…for the cottage" (a known trip) means packing for it; "clean
        // the cottage" doesn't.
        if mentionsTripAsDestination(lower, trips: context.trips) { return .packing }

        // "pick up" is shopping only when that's where voice was opened.
        if context.defaultKind == .shopping, Self.firstMatch(in: lower, pattern: #"^pick up\b"#) != nil {
            return .shopping
        }
        // A known store mentioned with from/at.
        for store in context.stores where !store.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: store.lowercased())
            if Self.firstMatch(in: lower, pattern: #"\b(from|at) "# + escaped + #"\b"#) != nil {
                return context.defaultKind == .packing ? .packing : .shopping
            }
        }
        // "get 2 dozen eggs", "grab three onions".
        if Self.firstMatch(in: lower, pattern: "^(get|grab) " + Self.quantityPattern + "\\S") != nil,
           Self.firstMatch(in: lower, pattern: "^(get|grab) (a|an|the) ") == nil {
            return .shopping
        }
        // Starts with a quantity: "2 dozen eggs", "two litres of milk".
        if Self.firstMatch(in: lower, pattern: "^" + Self.quantityPattern + "\\S") != nil,
           Self.firstMatch(in: lower, pattern: "^(a|an) ") == nil,
           context.defaultKind != .packing {
            return .shopping
        }
        // A bare list of short things with no action verb: "milk eggs and bread".
        if context.defaultKind == .chore || context.defaultKind == .meal, looksLikeList(lower) {
            return .shopping
        }
        return context.defaultKind
    }

    private static let choreVerbs: Set<String> = [
        "clean", "wash", "take", "mow", "vacuum", "call", "pay", "fix", "change", "water",
        "fold", "empty", "sweep", "mop", "schedule", "book", "cook", "make", "plan", "pick",
        "put", "move", "tidy", "dust", "organize", "organise", "replace", "check", "feed",
        "walk", "iron", "scrub", "wipe", "rake", "shovel", "trim", "paint", "return", "drop",
        "send", "email", "text", "renew", "cancel", "clear", "sort", "unload", "load", "do",
        "get", "go", "bring", "help", "set", "start", "finish", "write", "read", "visit",
    ]

    private func looksLikeList(_ lower: String) -> Bool {
        let first = lower.split(separator: " ").first.map(String.init) ?? ""
        if Self.choreVerbs.contains(first) { return false }
        let parts = splitRaw(lower)
        if parts.count >= 2 { return parts.allSatisfy { $0.split(separator: " ").count <= 3 } }
        // "milk eggs bread" with no separators at all.
        let words = lower.split(separator: " ").map(String.init)
        return words.count >= 2 && words.allSatisfy { Self.groceryWords.contains($0) }
    }

    /// Words that only mean "which list" once the kind is known.
    private func stripKindPhrases(_ text: String, kind: VoiceIntentKind) -> String {
        var out = text
        let anywhere = [
            "to the shopping list", "on the shopping list", "to my shopping list", "to shopping list",
            "to the grocery list", "on the grocery list", "to the list", "on the list",
            "to the packing list", "on the packing list", "packing list",
            "shopping list", "grocery list", "for groceries", "groceries", "to the meal plan", "meal plan",
            "on the way home", "on your way home", "on my way home", "after work", "when you're out",
            "while you're out", "if you can", "if you get a chance", "when you get a chance",
        ]
        for phrase in anywhere { out = Self.removeWords(phrase, from: out) }
        let leading: [String]
        switch kind {
        case .shopping:
            leading = ["we're all out of", "we are all out of", "we're out of", "we are out of",
                       "we're totally out of", "we are totally out of", "i'm totally out of",
                       "we're completely out of", "i'm completely out of",
                       "i'm out of", "i am out of", "all out of", "totally out of", "out of",
                       "we're running low on", "we are running low on", "i'm running low on", "running low on",
                       "we're low on", "we are low on", "low on", "we need", "i need", "need",
                       "buy", "purchase", "order", "pick up", "get", "grab", "add", "put", "some", "more"]
        case .packing:
            leading = ["pack", "bring", "add", "put", "don't forget", "remember"]
        case .meal:
            leading = ["we're having", "we are having", "let's have", "lets have", "let's do", "lets do",
                       "we'll have", "we will have", "how about", "do", "have",
                       "plan", "make", "cook", "add", "put"]
        case .chore:
            leading = ["add", "create", "new", "put"]
        }
        var changed = true
        while changed {
            changed = false
            for phrase in leading {
                if let stripped = Self.removePrefix(phrase, from: out) { out = stripped; changed = true }
            }
        }
        return out
    }

    // MARK: Members

    /// "for Alex", "by Sam", or names leading the sentence ("Sam and Alex
    /// clean the garage"). A name mid-sentence ("call mom") is left alone.
    func extractMembers(_ text: String, members: [String]) -> (String, [Int]) {
        var out = text
        var found = Set<Int>()
        let named = members.enumerated()
            .map { ($0.offset, $0.element.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.1.isEmpty }
            .sorted { $0.1.count > $1.1.count }   // longest first: "Jo Ann" before "Jo"

        // "remind Alex to…", "ask Sam to…", "have Alex…".
        for (index, name) in named {
            let escaped = NSRegularExpression.escapedPattern(for: name)
            if let rest = Self.replaceFirst(in: out, pattern: "^(?:remind|ask|tell|get|have)\\s+" + escaped + "\\b(?:\\s+to\\b)?", with: "") {
                out = rest.trimmingCharacters(in: .whitespaces)
                found.insert(index)
            }
        }
        // Leading names, possibly several joined by "and" / ",".
        var changed = true
        while changed {
            changed = false
            for (index, name) in named {
                let escaped = NSRegularExpression.escapedPattern(for: name)
                if let rest = Self.replaceFirst(in: out, pattern: "^(and\\s+|,\\s*)?" + escaped + "\\b('s)?[,]?", with: "") {
                    out = rest.trimmingCharacters(in: .whitespaces)
                    found.insert(index)
                    changed = true
                }
            }
        }
        // "for <name>" / "by <name>" anywhere.
        for (index, name) in named {
            let escaped = NSRegularExpression.escapedPattern(for: name)
            if let rest = Self.replaceFirst(in: out, pattern: "\\b(for|by)\\s+" + escaped + "\\b", with: " ") {
                out = rest
                found.insert(index)
            }
        }
        // "Sam and Alex clean…" leaves "clean…"; "Alex needs to mow" leaves
        // "needs to mow", stripped by the fillers.
        return (stripFillers(Self.squash(out)), found.sorted())
    }

    /// Exact names as an AI parser returned them → member indices.
    static func memberIndices(for names: [String], members: [String]) -> [Int] {
        var out = Set<Int>()
        for name in names {
            let n = name.trimmingCharacters(in: .whitespaces).lowercased()
            if let i = members.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == n }) {
                out.insert(i)
            }
        }
        return out.sorted()
    }

    // MARK: Repeats

    struct RepeatResult: Equatable {
        var interval: RepeatInterval = .none
        var custom: CustomRepeatRule? = nil
        /// 1 = Sunday … 7 = Saturday, for "every Tuesday".
        var weekday: Int? = nil
    }

    /// Finds and removes a repeat phrase. Time-of-day words stay behind for the
    /// date parser ("every morning" → daily, and "morning" sets the time).
    func extractRepeat(_ text: String) -> (String, RepeatResult) {
        var out = text
        var result = RepeatResult()
        let weekdays = Calendar.current.weekdaySymbols.map { $0.lowercased() }
        let weekdayAlt = weekdays.joined(separator: "|")

        func take(_ pattern: String, replaceWith: String = " ") -> Match? {
            guard let m = Self.firstMatchGroups(in: out, pattern: pattern) else { return nil }
            out = Self.squash(out.replacingOccurrences(of: m.matched, with: replaceWith))
            return m
        }

        if let m = take(#"\bevery other ("# + weekdayAlt + #")\b"#) {
            result.interval = .biweekly
            result.weekday = weekdays.firstIndex(of: (m.group(1) ?? "").lowercased()).map { $0 + 1 }
        } else if let m = take(#"\b(?:every|each) ("# + weekdayAlt + #")(?: (morning|afternoon|evening|night))?\b"#) ?? take(#"\bon ("# + weekdayAlt + #")s(?: (morning|afternoon|evening|night))?\b"#) {
            result.interval = .weekly
            result.weekday = weekdays.firstIndex(of: (m.group(1) ?? "").lowercased()).map { $0 + 1 }
            if let part = m.group(2)?.lowercased() {
                out = Self.squash(out + " " + (part == "night" ? "at night" : part))
            }
        } else if take(#"\bevery weekend\b"#) != nil {
            result.interval = .weekly
            result.weekday = 7
        } else if let m = take(#"\bevery other (day|week|month|year)\b"#) {
            set(&result, n: 2, unitWord: m.group(1) ?? "week")
        } else if let m = take(#"\bevery (\d+|"# + Self.numberWordAlt + #") (days?|weeks?|months?|years?)\b"#) {
            set(&result, n: Self.number(m.group(1) ?? "1") ?? 1, unitWord: m.group(2) ?? "week")
        } else if let m = take(#"\b(?:every|each) (morning|afternoon|evening|night)\b"#, replaceWith: " ") {
            result.interval = .daily
            let word = (m.group(1) ?? "").lowercased()
            out = Self.squash(out + " " + (word == "night" ? "at night" : word))
        } else if take(#"\b(?:every|each) (?:single )?day\b|\bdaily\b|\bnightly\b"#) != nil {
            result.interval = .daily
        } else if take(#"\b(?:every|each|once a) (?:single )?week\b|\bweekly\b"#) != nil {
            result.interval = .weekly
        } else if take(#"\bevery (?:two|2) weeks\b|\bbiweekly\b|\bbi-weekly\b|\bfortnightly\b|\bevery fortnight\b"#) != nil {
            result.interval = .biweekly
        } else if take(#"\b(?:every|each|once a) month\b|\bmonthly\b"#) != nil {
            result.interval = .monthly
        } else if take(#"\b(?:every|each|once a) year\b|\byearly\b|\bannually\b"#) != nil {
            result.interval = .yearly
        }
        return (out, result)
    }

    private func set(_ result: inout RepeatResult, n: Int, unitWord: String) {
        let unit: RepeatUnit
        switch unitWord.lowercased().prefix(3) {
        case "day": unit = .days
        case "mon": unit = .months
        case "yea": unit = .years
        default:    unit = .weeks
        }
        switch (unit, n) {
        case (.days, 1):   result.interval = .daily
        case (.weeks, 1):  result.interval = .weekly
        case (.weeks, 2):  result.interval = .biweekly
        case (.months, 1): result.interval = .monthly
        case (.years, 1):  result.interval = .yearly
        default:
            result.interval = .customEvery
            var rule = CustomRepeatRule()
            rule.interval = max(1, n)
            rule.unit = unit
            result.custom = rule
        }
    }

    // MARK: Trips

    /// A known trip named in the sentence ("for the cottage", "cottage trip").
    func extractTrip(_ text: String, trips: [VoiceTrip]) -> (String, VoiceTrip?) {
        let lower = text.lowercased()
        let ignore: Set<String> = ["trip", "weekend", "the", "to", "a", "our", "vacation", "holiday", "of", "and"]
        var best: (VoiceTrip, [String])?
        for trip in trips {
            let tokens = trip.name.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count > 2 && !ignore.contains($0) }
            let hits = tokens.filter { Self.firstMatch(in: lower, pattern: "\\b" + NSRegularExpression.escapedPattern(for: $0) + "\\b") != nil }
            guard !hits.isEmpty else { continue }
            if best == nil || hits.count > best!.1.count
                || (hits.count == best!.1.count && trip.startDate < best!.0.startDate) {
                best = (trip, hits)
            }
        }
        guard let (trip, hits) = best else { return (text, nil) }
        var out = text
        let tokenAlt = hits.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        let phrase = #"\b(?:for|to|on|at)?\s*(?:the|our)?\s*(?:(?:"# + tokenAlt + #")\s*)+(?:trip|weekend|vacation|holiday)?\b"#
        out = Self.replaceFirst(in: out, pattern: phrase, with: " ") ?? out
        return (Self.squash(out), trip)
    }

    func mentionsTripAsDestination(_ lower: String, trips: [VoiceTrip]) -> Bool {
        let ignore: Set<String> = ["trip", "weekend", "the", "our", "vacation", "holiday", "and"]
        for trip in trips {
            for token in trip.name.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
            where token.count > 2 && !ignore.contains(token) {
                let pattern = #"\b(?:for|to|on|at) (?:the |our )?"# + NSRegularExpression.escapedPattern(for: token) + #"\b"#
                if Self.firstMatch(in: lower, pattern: pattern) != nil { return true }
            }
        }
        return false
    }

    /// With one trip coming up (or underway), packing items go there.
    static func soleUpcomingTrip(_ trips: [VoiceTrip], now: Date) -> VoiceTrip? {
        let today = Calendar.current.startOfDay(for: now)
        let upcoming = trips.filter { $0.startDate >= today.addingTimeInterval(-14 * 86_400) }
        return upcoming.count == 1 ? upcoming[0] : nil
    }

    static func tripId(named name: String, in trips: [VoiceTrip]) -> String? {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        let parser = RuleBasedVoiceIntentParser()
        return parser.extractTrip(name, trips: trips).1?.id
    }

    // MARK: Stores

    /// "from Costco" / "at the Walmart", known stores only.
    func extractStore(_ text: String, stores: [String]) -> (String, String?) {
        for store in stores.sorted(by: { $0.count > $1.count }) where !store.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: store)
            if let out = Self.replaceFirst(in: text, pattern: #"\b(?:from|at)\s+(?:the\s+)?"# + escaped + #"\b"#, with: " ") {
                return (Self.squash(out), store)
            }
        }
        // A store that isn't in the list yet, said at the end: "…from Costco".
        if let m = Self.firstMatchGroups(in: text, pattern: #"\b(?:from|at)\s+(?:the\s+)?([A-Za-z][\w'&.-]*(?:\s+[A-Za-z][\w'&.-]*){0,2})\s*$"#),
           let name = m.group(1) {
            let words = Set(name.lowercased().split(separator: " ").map(String.init))
            let notStores: Set<String> = ["store", "home", "work", "night", "noon", "school", "office",
                                          "morning", "evening", "afternoon", "weekend", "once", "least", "all"]
            if words.isDisjoint(with: notStores) {
                let display = name.split(separator: " ").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
                return (Self.squash(text.replacingOccurrences(of: m.matched, with: " ")), display)
            }
        }
        return (text, nil)
    }

    static func knownStore(_ name: String, stores: [String]) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !n.isEmpty else { return nil }
        return stores.first { $0.lowercased() == n }
    }

    // MARK: Meals

    func extractMealType(_ text: String) -> (String, MealType?) {
        guard let m = Self.firstMatchGroups(in: text, pattern: #"\b(?:for|at)?\s*(breakfast|brunch|lunch|dinner|supper|snack|dessert)\b"#)
        else { return (text, nil) }
        let word = (m.group(1) ?? "").lowercased()
        let type: MealType = word == "supper" ? .dinner : (MealType(rawValue: word) ?? .dinner)
        return (Self.squash(text.replacingOccurrences(of: m.matched, with: " ")), type)
    }

    // MARK: Dates and times

    /// Extracts a when-phrase and removes it. Times: "at 5", "at 5:30pm",
    /// "noon", morning / afternoon / evening / tonight. Days: today,
    /// tomorrow, weekdays (this/next), this/next weekend, next week/month,
    /// end of the month, "in two weeks", "the 15th", then NSDataDetector for
    /// explicit dates like "December 12th".
    func extractDate(_ text: String, now: Date) -> (String, Date?, Bool) {
        let r = extractDateDetailed(text, now: now)
        return (r.text, r.date, r.hasTime)
    }

    /// As `extractDate`, plus whether a day was actually said (a bare "at 7"
    /// or "tonight-less" time leaves `dayGiven` false, so a repeat's weekday
    /// can supply the day).
    func extractDateDetailed(_ text: String, now: Date) -> (text: String, date: Date?, hasTime: Bool, dayGiven: Bool) {
        var dayGiven = true
        let r = extractDateCore(text, now: now, dayGiven: &dayGiven)
        return (r.0, r.1, r.2, dayGiven && r.1 != nil)
    }

    private func extractDateCore(_ text: String, now: Date, dayGiven: inout Bool) -> (String, Date?, Bool) {
        let cal = Calendar.current
        var time: (hour: Int, minute: Int)?
        // "Friday night", "tomorrow night" → the day plus "at night".
        let dayNames = cal.weekdaySymbols.joined(separator: "|")
        var out = Self.replaceAll(in: text, pattern: #"\b(tomorrow|"# + dayNames + #") night\b"#, with: "$1 at night")

        // ── Explicit time ──
        if let m = Self.firstMatchGroups(in: out, pattern: #"\b(?:at|by|around)\s+(\d{1,2})(?::(\d{2}))?\s*(a\.?m\.?|p\.?m\.?|o'?clock)?(?=\W|$)"#) {
            var hour = Int(m.group(1) ?? "") ?? 0
            let minute = Int(m.group(2) ?? "0") ?? 0
            let marker = (m.group(3) ?? "").lowercased().replacingOccurrences(of: ".", with: "")
            if marker == "pm", hour < 12 { hour += 12 }
            if marker == "am", hour == 12 { hour = 0 }
            if !marker.hasPrefix("a"), !marker.hasPrefix("p"), hour < 8 { hour += 12 }
            if (0...23).contains(hour), (0...59).contains(minute) {
                time = (hour, minute)
                out = out.replacingOccurrences(of: m.matched, with: " ")
            }
        } else if let m = Self.firstMatchGroups(in: out, pattern: #"\b(?:at\s+)?(noon|midday)\b"#) {
            time = (12, 0)
            out = out.replacingOccurrences(of: m.matched, with: " ")
        }

        // ── Parts of the day (only when no explicit time) ──
        var dayFromPart: Int? = nil   // "tonight" also means today
        // Bare "night" only as "at night" ("every night" leaves that behind),
        // so "date night" stays a title.
        if let m = Self.firstMatchGroups(in: out, pattern: #"\b(?:this |in the |tomorrow )?(morning|afternoon|evening|tonight)\b|\bat (night)\b"#) {
            let word = (m.group(1) ?? m.group(2) ?? "").lowercased()
            if time == nil {
                switch word {
                case "morning":   time = (9, 0)
                case "afternoon": time = (14, 0)
                case "evening":   time = (18, 0)
                default:          time = (19, 0)
                }
            }
            if m.matched.lowercased().hasPrefix("tomorrow") { dayFromPart = 1 }
            else if word == "tonight" || m.matched.lowercased().hasPrefix("this") { dayFromPart = 0 }
            out = out.replacingOccurrences(of: m.matched, with: " ")
        }

        func finish(_ day: Date?) -> (String, Date?, Bool) {
            out = Self.squash(out)
            guard let day else {
                dayGiven = false
                if let time {
                    // A time with no day: today, or tomorrow if that time has passed.
                    var d = cal.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: now) ?? now
                    if d < now { d = cal.date(byAdding: .day, value: 1, to: d) ?? d }
                    return (out, d, true)
                }
                return (out, nil, false)
            }
            guard let time else { return (out, cal.startOfDay(for: day), false) }
            return (out, cal.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day), true)
        }

        func takeDay(_ pattern: String, _ day: () -> Date?) -> (String, Date?, Bool)? {
            guard let m = Self.firstMatchGroups(in: out, pattern: pattern) else { return nil }
            out = out.replacingOccurrences(of: m.matched, with: " ")
            return finish(day())
        }
        let today = cal.startOfDay(for: now)
        func addDays(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: today) ?? today }

        if let r = takeDay(#"\b(?:on |by )?(?:the )?day after tomorrow\b"#, { addDays(2) }) { return r }
        if let r = takeDay(#"\b(?:on |by )?tomorrow\b"#, { addDays(1) }) { return r }
        if let r = takeDay(#"\b(?:by |for )?today\b"#, { today }) { return r }
        if let part = dayFromPart { return finish(addDays(part)) }

        if let r = takeDay(#"\b(?:on |by |for )?this weekend\b"#, { Self.weekendStart(from: now, skip: false) }) { return r }
        if let r = takeDay(#"\b(?:on |by |for )?next weekend\b"#, { Self.weekendStart(from: now, skip: true) }) { return r }
        if let r = takeDay(#"\b(?:by |for )?(?:the )?end of (?:the |this )?month\b"#, {
            cal.dateInterval(of: .month, for: now).map { cal.date(byAdding: .day, value: -1, to: $0.end) ?? today }
        }) { return r }
        if let r = takeDay(#"\b(?:by |for )?(?:the )?end of (?:the |this )?week\b"#, {
            Self.nextOccurrence(ofWeekday: 6, onOrAfter: now)   // Friday
        }) { return r }
        if let r = takeDay(#"\b(?:by |for |sometime )?next week\b"#, {
            Self.nextOccurrence(ofWeekday: 2, onOrAfter: addDays(1))   // next Monday
        }) { return r }
        if let r = takeDay(#"\b(?:by |for |sometime )?next month\b"#, {
            cal.dateInterval(of: .month, for: now).map { $0.end }
        }) { return r }

        // ── "in N days/weeks/months" ──
        if let m = Self.firstMatchGroups(in: out, pattern: #"\bin (\d+|"# + Self.numberWordAlt + #"|a|an) (days?|weeks?|months?)\b"#) {
            let raw = (m.group(1) ?? "1").lowercased()
            let n = (raw == "a" || raw == "an") ? 1 : (Self.number(raw) ?? 1)
            let unitWord = (m.group(2) ?? "day").lowercased()
            let unit: Calendar.Component = unitWord.hasPrefix("week") ? .weekOfYear : unitWord.hasPrefix("month") ? .month : .day
            out = out.replacingOccurrences(of: m.matched, with: " ")
            return finish(cal.date(byAdding: unit, value: n, to: today))
        }

        // ── Weekdays: "Friday", "on Friday", "this Friday", "next Friday" ──
        let weekdays = cal.weekdaySymbols
        for (idx, symbol) in weekdays.enumerated() {
            let escaped = NSRegularExpression.escapedPattern(for: symbol)
            guard let m = Self.firstMatchGroups(in: out, pattern: #"\b(?:on |by |for |before )?(this |next |coming |this coming )?"# + escaped + #"\b"#)
            else { continue }
            let next = (m.group(1) ?? "").lowercased().hasPrefix("next")
            var day = Self.nextOccurrence(ofWeekday: idx + 1, onOrAfter: addDays(1))
            if next, let d = day, cal.dateComponents([.day], from: today, to: d).day ?? 0 < 7 {
                day = cal.date(byAdding: .day, value: 7, to: d)
            }
            out = out.replacingOccurrences(of: m.matched, with: " ")
            return finish(day)
        }

        // ── "the 15th", "by the 3rd" ──
        if let m = Self.firstMatchGroups(in: out, pattern: #"\b(?:on |by |before )?the (\d{1,2})(?:st|nd|rd|th)\b(?! of)"#),
           let dom = Int(m.group(1) ?? ""), (1...31).contains(dom) {
            out = out.replacingOccurrences(of: m.matched, with: " ")
            return finish(Self.nextDayOfMonth(dom, onOrAfter: today))
        }

        // ── Explicit dates: "December 12th", "Dec 3", "12/24" ──
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) {
            let range = NSRange(out.startIndex..., in: out)
            if let match = detector.firstMatch(in: out, range: range), let detected = match.date,
               let r = Range(match.range, in: out) {
                let phrase = String(out[r])
                out.removeSubrange(r)
                out = Self.removeWords("on", from: Self.removeWords("by", from: out), onlyAtEdges: true)
                // The detector fills in noon when no time was said; only keep a
                // time the person actually spoke.
                let spokeTime = Self.firstMatch(in: phrase.lowercased(), pattern: #"\d:\d|\b(am|pm|a\.m|p\.m|noon|o'clock)\b"#) != nil
                if spokeTime, time == nil {
                    let c = cal.dateComponents([.hour, .minute], from: detected)
                    time = (c.hour ?? 9, c.minute ?? 0)
                }
                return finish(detected)
            }
        }

        return finish(nil)
    }

    // MARK: Items

    /// "2 dozen eggs, milk and bread" → [eggs ×2 dozen, milk, bread].
    func splitItems(_ text: String) -> [VoiceItem] {
        var items: [VoiceItem] = []
        for part in splitRaw(text) {
            let words = part.split(separator: " ").map(String.init)
            // "milk eggs bread": every word a known one-word grocery → separate.
            let pieces = words.count >= 2 && words.allSatisfy({ Self.groceryWords.contains($0.lowercased()) })
                ? words : [part]
            for piece in pieces {
                let (rest, quantity) = Self.extractQuantity(piece)
                let name = tidy(rest, fallback: "")
                if !name.isEmpty { items.append(VoiceItem(name: name, quantity: quantity)) }
            }
        }
        return items
    }

    /// Splits on commas, "and", "&", "plus", protecting dishes like
    /// "mac and cheese".
    private func splitRaw(_ text: String) -> [String] {
        var t = text
        var protected: [String: String] = [:]
        for (i, phrase) in Self.compoundItems.enumerated() {
            let pattern = "\\b" + NSRegularExpression.escapedPattern(for: phrase) + "\\b"
            guard let m = Self.firstMatchGroups(in: t, pattern: pattern) else { continue }
            let token = "#\(i)#"
            protected[token] = m.matched          // keeps the spoken casing
            t = Self.replaceAll(in: t, pattern: pattern, with: token)
        }
        let marked = Self.replaceAll(in: t, pattern: #"\s*(,|;|&|\bplus\b|\band also\b|\band\b|\bas well as\b)\s*"#, with: "|")
        return marked.split(separator: "|")
            .map { part -> String in
                var p = part.trimmingCharacters(in: .whitespaces)
                for (token, original) in protected { p = p.replacingOccurrences(of: token, with: original) }
                return p
            }
            .filter { !$0.isEmpty }
    }

    static let compoundItems = [
        "mac and cheese", "macaroni and cheese", "salt and pepper", "peanut butter and jelly",
        "fish and chips", "sweet and sour", "half and half", "ham and cheese", "bread and butter",
        "salt and vinegar", "spaghetti and meatballs", "chips and salsa", "chips and dip",
        "pb and j", "rice and beans", "shampoo and conditioner", "milk and cookies",
        "chicken and rice", "beans and rice", "steak and potatoes", "burgers and fries",
        "soup and salad", "soup and sandwiches", "rice and peas", "bangers and mash",
    ]

    static let groceryWords: Set<String> = [
        "milk", "eggs", "egg", "bread", "butter", "cheese", "yogurt", "yoghurt", "apples", "bananas",
        "oranges", "grapes", "lemons", "limes", "avocados", "tomatoes", "potatoes", "onions", "garlic",
        "carrots", "celery", "lettuce", "spinach", "broccoli", "cucumbers", "peppers", "mushrooms",
        "rice", "pasta", "flour", "sugar", "salt", "pepper", "coffee", "tea", "juice", "cereal",
        "oatmeal", "oats", "chicken", "beef", "pork", "bacon", "ham", "sausages", "sausage", "turkey",
        "fish", "salmon", "tuna", "shrimp", "tofu", "beans", "lentils", "chips", "crackers",
        "cookies", "ketchup", "mustard", "mayo", "mayonnaise", "honey", "jam", "water", "soda",
        "pop", "beer", "wine", "diapers", "wipes", "shampoo", "conditioner", "soap", "toothpaste",
        "deodorant", "batteries", "napkins", "foil", "vinegar", "oil", "cream", "berries",
        "strawberries", "blueberries", "raspberries", "pears", "peaches", "corn", "peas", "nuts",
        "almonds", "granola", "bagels", "muffins", "tortillas", "salsa", "hummus", "ice",
    ]

    // MARK: Quantities

    static let numberWords: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8,
        "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "fifteen": 15, "twenty": 20,
        "thirty": 30, "a couple of": 2, "a couple": 2, "couple of": 2, "a few": 3, "few": 3,
        "half a dozen": 6,
    ]
    static var numberWordAlt: String {
        numberWords.keys.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
    }
    static func number(_ s: String) -> Int? { Int(s) ?? numberWords[s.lowercased()] }

    static let units = [
        "dozen", "litres", "litre", "liters", "liter", "l", "ml", "kg", "kilos", "kilo", "kilograms",
        "kilogram", "g", "grams", "gram", "lbs", "lb", "pounds", "pound", "oz", "ounces", "ounce",
        "bags", "bag", "boxes", "box", "cans", "can", "bottles", "bottle", "packs", "pack",
        "packages", "package", "jars", "jar", "loaves", "loaf", "bunches", "bunch", "cartons",
        "carton", "rolls", "roll", "cases", "case", "heads", "head", "blocks", "block", "tubs", "tub",
        "containers", "container", "gallons", "gallon", "pieces", "piece", "dozens",
    ]
    static var quantityPattern: String {
        let unitAlt = units.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return #"(?:(\d+(?:\.\d+)?|"# + numberWordAlt + #"|a|an)\s+)(?:("# + unitAlt + #")\b\s*(?:of\s+)?)?"#
    }

    /// Leading quantity → ("eggs", "2 dozen"). "a"/"an" alone is dropped.
    static func extractQuantity(_ text: String) -> (String, String?) {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard let m = firstMatchGroups(in: t, pattern: "^" + quantityPattern) else { return (t, nil) }
        let rawNumber = (m.group(1) ?? "").lowercased()
        let unit = m.group(2)?.lowercased()
        let rest = String(t.dropFirst(m.matched.count)).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return (t, nil) }   // "a dozen" alone: keep as the name
        let count: String
        if rawNumber == "a" || rawNumber == "an" {
            guard let unit else { return (rest, nil) }
            if unit == "dozen" { return (rest, "1 dozen") }
            count = "1"
        } else {
            count = number(rawNumber).map(String.init) ?? rawNumber
        }
        if rawNumber == "half a dozen" { return (rest, "6") }
        if let unit { return (rest, "\(count) \(unit)") }
        return (rest, count == "1" ? nil : count)
    }

    // MARK: Title

    /// Trims stranded connectives from both ends and capitalizes.
    func tidy(_ text: String, fallback: String) -> String {
        let edgeWords = ["due", "by", "on", "at", "to the", "on the", "for the", "to", "for", "and",
                         "the", "a", "an", "some", "more", "every", "please", "also", "too", "of"]
        // Dates, times and stores take their own "at" with them, so a
        // trailing one belongs to the task ("get the furnace looked at").
        let keepAtEnd: Set<String> = ["at"]
        let punctuation = CharacterSet(charactersIn: " ,.:;-!?")
        var out = Self.squash(text).trimmingCharacters(in: punctuation)
        var changed = true
        while changed {
            changed = false
            for word in edgeWords {
                if out.lowercased().hasPrefix(word + " ") {
                    out = String(out.dropFirst(word.count + 1)).trimmingCharacters(in: punctuation); changed = true
                }
                if !keepAtEnd.contains(word), out.lowercased().hasSuffix(" " + word) {
                    out = String(out.dropLast(word.count + 1)).trimmingCharacters(in: punctuation); changed = true
                }
                if out.lowercased() == word { out = ""; changed = true }
            }
        }
        out = Self.squash(out).trimmingCharacters(in: punctuation)
        guard !out.isEmpty else { return fallback.trimmingCharacters(in: .whitespacesAndNewlines) }
        return out.prefix(1).uppercased() + out.dropFirst()
    }

    // MARK: Calendar helpers

    /// Next date on `weekday` (1 = Sunday), counting `date` itself.
    static func nextOccurrence(ofWeekday weekday: Int, onOrAfter date: Date) -> Date? {
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        if cal.component(.weekday, from: start) == weekday { return start }
        var comps = DateComponents(); comps.weekday = weekday
        return cal.nextDate(after: start, matching: comps, matchingPolicy: .nextTime)
    }

    /// Saturday of this weekend (today if it's the weekend), or of the next one.
    static func weekendStart(from now: Date, skip: Bool) -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let weekday = cal.component(.weekday, from: today)
        var saturday: Date?
        if weekday == 7 || weekday == 1 { saturday = today }
        else { saturday = nextOccurrence(ofWeekday: 7, onOrAfter: today) }
        if skip, let s = saturday {
            let base = weekday == 1 ? cal.date(byAdding: .day, value: -1, to: s) ?? s : s
            return cal.date(byAdding: .day, value: 7, to: base)
        }
        return saturday
    }

    /// The next date whose day-of-month is `dom` (this month if still ahead).
    static func nextDayOfMonth(_ dom: Int, onOrAfter today: Date) -> Date? {
        let cal = Calendar.current
        for monthOffset in 0..<13 {
            guard let month = cal.date(byAdding: .month, value: monthOffset, to: today) else { continue }
            var c = cal.dateComponents([.year, .month], from: month)
            c.day = dom
            if let d = cal.date(from: c), cal.component(.day, from: d) == dom, d >= today { return d }
        }
        return nil
    }

    // MARK: Regex helpers

    struct Match {
        let matched: String
        let location: Int
        private let groups: [String?]
        init(matched: String, location: Int, groups: [String?]) {
            self.matched = matched; self.location = location; self.groups = groups
        }
        func group(_ i: Int) -> String? { groups.indices.contains(i - 1) ? groups[i - 1] : nil }
    }

    static func firstMatchGroups(in text: String, pattern: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let full = Range(m.range, in: text) else { return nil }
        var groups: [String?] = []
        for i in 1..<max(1, m.numberOfRanges) {
            if let r = Range(m.range(at: i), in: text) { groups.append(String(text[r])) } else { groups.append(nil) }
        }
        return Match(matched: String(text[full]), location: m.range.location, groups: groups)
    }

    static func firstMatch(in text: String, pattern: String) -> Match? {
        firstMatchGroups(in: text, pattern: pattern)
    }

    static func replaceFirst(in text: String, pattern: String, with template: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range, in: text) else { return nil }
        var out = text
        out.replaceSubrange(r, with: template)
        return out
    }

    static func replaceAll(in text: String, pattern: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    /// Removes `phrase` when the text starts with it (whole words).
    static func removePrefix(_ phrase: String, from text: String) -> String? {
        let pattern = "^\\s*" + NSRegularExpression.escapedPattern(for: phrase) + "\\b[,]?\\s*"
        guard let out = replaceFirst(in: text, pattern: pattern, with: "") else { return nil }
        return out == text ? nil : out
    }

    static func removeWords(_ phrase: String, from text: String, onlyAtEdges: Bool = false) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: phrase)
        let pattern = onlyAtEdges ? "^\\s*\(escaped)\\b|\\b\(escaped)\\s*$" : "\\b\(escaped)\\b"
        return squash(replaceAll(in: text, pattern: pattern, with: " "))
    }

    static func squash(_ text: String) -> String {
        replaceAll(in: text, pattern: #"\s{2,}"#, with: " ").trimmingCharacters(in: .whitespaces)
    }
}
