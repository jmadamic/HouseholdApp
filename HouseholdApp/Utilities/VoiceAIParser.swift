// VoiceAIParser.swift
// Voice entry with Apple Intelligence: Apple's on-device Foundation Models
// (iOS 26+, Apple Intelligence on and its model downloaded, e.g. iPhone 15
// Pro / 16 and newer). Nothing leaves the phone.
//
// The model only does the language part: which list, the names of the items
// or the chore, quantities, and *quoting* the words that say when, how often,
// who, which store and which trip. Turning those words into real dates,
// repeats, member indices and known stores/trips is done by the same tested
// rules code as RuleBasedVoiceIntentParser, so the model can't invent a date
// or a person. Any failure (unavailable, slow, error, empty answer) falls
// back to the rules parser, so voice always works.

import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Picks the best parser for this phone.
enum VoiceParsers {
    /// Apple Intelligence when this phone can run it, else the rules.
    /// (The voice screen keeps one for its lifetime.)
    static func best() -> any VoiceIntentParsing {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), AppleIntelligenceVoiceParser.isAvailable {
            return AppleIntelligenceVoiceParser()
        }
        #endif
        return RuleBasedVoiceIntentParser()
    }

    /// For the voice screen's label.
    static var usesAppleIntelligence: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) { return AppleIntelligenceVoiceParser.isAvailable }
        #endif
        return false
    }
}

#if canImport(FoundationModels)

@available(iOS 26.0, *)
@Generable
enum AIListKind {
    case chore, shopping, meal, packing, plant, want
}

@available(iOS 26.0, *)
@Generable
struct AIVoiceItem {
    @Guide(description: "The item's name only, e.g. 'eggs', 'paper towels', 'sunscreen'. No quantity, store, person or date.")
    var name: String
    @Guide(description: "Amount if spoken, e.g. '2 dozen', '3 cans', '2'. Empty string if none.")
    var quantity: String
}

@available(iOS 26.0, *)
@Generable
struct AIVoiceResult {
    @Guide(description: "chore = a household task; shopping = everyday things to buy; meal = a dish to eat on a day; packing = things to pack for a trip; plant = something growing in the garden; want = a bigger thing someone is researching or wants to get, like a new couch or dishwasher.")
    var kind: AIListKind
    @Guide(description: "For a chore: a short task in the imperative, e.g. 'Take out the garbage'. For a meal: the dish, e.g. 'Tacos', or empty. For a plant: the crop, e.g. 'Tomatoes'. For a want: the thing, e.g. 'Dishwasher'. Never include dates, times, repeats, budgets or people. Empty for shopping and packing.")
    var title: String
    @Guide(description: "For shopping or packing: every separate item mentioned. Empty for chores and meals.")
    var items: [AIVoiceItem]
    @Guide(description: "The exact words that say WHEN, copied from the request, e.g. 'tomorrow morning', 'next Friday at 5pm', 'by the 15th', 'this weekend'. Empty if none.")
    var whenWords: String
    @Guide(description: "The exact words that say HOW OFTEN, copied from the request, e.g. 'every Tuesday', 'every other week', 'every 3 months', 'daily'. Empty if it doesn't repeat.")
    var repeatWords: String
    @Guide(description: "Household members (only from the given list) who should do it or who it is for. Empty if nobody was named.")
    var people: [String]
    @Guide(description: "Store name from the given list if one was named, else empty.")
    var store: String
    @Guide(description: "For a meal: breakfast, brunch, lunch, dinner, snack or dessert. Empty if not a meal or not said.")
    var mealType: String
    @Guide(description: "Trip name from the given list if one was named, else empty.")
    var trip: String
    @Guide(description: "For a plant: the exact words saying when it will be ready to harvest, e.g. 'in 60 days', 'mid August'. Empty if not said.")
    var readyWords: String
    @Guide(description: "For a plant: the exact words saying when it was planted, e.g. 'yesterday', 'last Saturday'. Empty if not said.")
    var plantedWords: String
    @Guide(description: "For a want: the budget exactly as spoken, e.g. 'under $800'. Empty if none.")
    var budget: String
    @Guide(description: "For a want: qualities it must have, short, e.g. 'Quiet', 'Third rack'. Empty if none.")
    var mustHaves: [String]
    @Guide(description: "For a want: qualities that would be nice (said with ideally, preferably, nice to have). Empty if none.")
    var niceToHaves: [String]
}

@available(iOS 26.0, *)
final class AppleIntelligenceVoiceParser: VoiceIntentParsing {
    static var isAvailable: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    /// Longer than this and the rules answer instead. Usually ~2–3 s; the
    /// first use after a while can be slower, which `prepare` hides.
    let timeout: Duration
    private let rules = RuleBasedVoiceIntentParser()
    private var prepared: (session: LanguageModelSession, key: String)?

    init(timeout: Duration = .seconds(10)) {
        self.timeout = timeout
    }

    /// Builds the session and loads the model while the person is still
    /// talking, so the answer comes faster once they stop.
    func prepare(context: VoiceContext) {
        let session = LanguageModelSession(instructions: Self.instructions(for: context))
        session.prewarm()
        prepared = (session, Self.key(context))
    }

    func parse(_ transcript: String, context: VoiceContext) async -> VoiceIntent {
        let fallback = rules.parseNow(transcript, context: context)
        guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return fallback }

        // A session answers once; a prepared one is used up here.
        let session: LanguageModelSession
        if let prepared, prepared.key == Self.key(context) {
            session = prepared.session
        } else {
            session = LanguageModelSession(instructions: Self.instructions(for: context))
        }
        prepared = nil

        let limit = timeout
        let ai: AIVoiceResult? = await withTaskGroup(of: AIVoiceResult?.self) { group in
            group.addTask {
                let response = try? await session.respond(
                    to: transcript,
                    generating: AIVoiceResult.self,
                    options: GenerationOptions(samplingMode: .greedy))
                return response?.content
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let ai else { return fallback }
        return merge(ai, transcript: transcript, context: context, fallback: fallback) ?? fallback
    }

    private static func key(_ c: VoiceContext) -> String {
        [c.members.joined(separator: ","), c.stores.joined(separator: ","),
         c.trips.map(\.name).joined(separator: ","), c.defaultKind.rawValue].joined(separator: "|")
    }

    static func instructions(for context: VoiceContext) -> String {
        let members = context.members.joined(separator: ", ")
        let stores = context.stores.joined(separator: ", ")
        let trips = context.trips.map(\.name).joined(separator: ", ")
        let defaultKind = context.defaultKind.rawValue
        return """
        You read one sentence someone said into a family household app and fill in the fields.
        Use only what was actually said. Never invent items, people, stores, trips, dates or repeats.
        People: list a member only if their name is spoken; otherwise leave people empty.
        Store and trip: only if spoken; otherwise empty.
        Keep what the task is about in the title ("the bathroom needs a scrub" → "Scrub the bathroom").
        Put amounts in quantity, not in the item name.
        Copy the when and repeat words exactly as spoken.

        Household members: \(members.isEmpty ? "none" : members).
        Stores: \(stores.isEmpty ? "none" : stores).
        Trips: \(trips.isEmpty ? "none" : trips).
        The person opened this from the \(defaultKind) list, so if the kind is unclear, use \(defaultKind).

        Examples:
        "we need milk and 2 dozen eggs" → shopping; items: milk, eggs (quantity "2 dozen"); people: none.
        "the bathroom needs a scrub this weekend" → chore "Scrub the bathroom"; when "this weekend".
        "don't forget sunscreen and towels for the lake" → packing; items: sunscreen, towels; trip "the lake" only if it is in the trip list.
        "Jo has to take the garbage out every Tuesday night" → chore "Take out the garbage"; repeat "every Tuesday"; when "Tuesday night"; people: Jo.
        "let's do tacos for dinner Friday" → meal "Tacos"; mealType dinner; when "Friday".
        "planted 3 tomato plants yesterday, ready in 60 days" → plant "Tomatoes"; plantedWords "yesterday"; readyWords "in 60 days".
        "looking for a couch under $1500 that's comfy, ideally grey" → want "Couch"; budget "under $1500"; mustHaves: Comfy; niceToHaves: Grey.
        """
    }

    /// Model answer → app values. Everything that must be exact goes through
    /// the rules code, and anything the model says that isn't in the
    /// sentence is dropped. Returns nil when the answer can't be trusted
    /// (the caller then uses the rules parser's reading).
    func merge(_ ai: AIVoiceResult, transcript: String, context: VoiceContext, fallback: VoiceIntent) -> VoiceIntent? {
        let heard = Self.words(transcript)
        var intent = VoiceIntent()
        intent.transcript = transcript
        intent.usedAppleIntelligence = true
        switch ai.kind {
        case .chore:    intent.kind = .chore
        case .shopping: intent.kind = .shopping
        case .meal:     intent.kind = .meal
        case .packing:  intent.kind = .packing
        case .plant:    intent.kind = .plant
        case .want:     intent.kind = .want
        }
        // Plants and wants have their own fields; the rest is for the others.
        if intent.kind == .plant { return mergePlant(ai, into: intent, transcript: transcript, context: context, fallback: fallback, heard: heard) }
        if intent.kind == .want  { return mergeWant(ai, into: intent, transcript: transcript, context: context, fallback: fallback, heard: heard) }

        // Repeats and dates from the quoted words, via the rules resolvers;
        // the rules' own reading of the whole sentence fills any gap.
        let (_, rep) = rules.extractRepeat(ai.repeatWords)
        intent.repeatInterval = rep.interval
        intent.customRepeat = rep.custom
        let when = rules.extractDateDetailed(ai.whenWords, now: context.now)
        intent.date = when.date
        intent.hasTime = when.hasTime
        if let weekday = rep.weekday, !when.dayGiven,
           let day = RuleBasedVoiceIntentParser.nextOccurrence(ofWeekday: weekday, onOrAfter: context.now) {
            // "every Tuesday" + "night": Tuesday at night, not tonight.
            if when.hasTime, let t = when.date {
                let c = Calendar.current.dateComponents([.hour, .minute], from: t)
                intent.date = Calendar.current.date(bySettingHour: c.hour ?? 9, minute: c.minute ?? 0, second: 0, of: day)
            } else {
                intent.date = day
            }
        }
        if intent.repeatInterval == .none, fallback.repeatInterval != .none {
            intent.repeatInterval = fallback.repeatInterval
            intent.customRepeat = fallback.customRepeat
        }
        if intent.date == nil, fallback.date != nil {
            intent.date = fallback.date
            intent.hasTime = fallback.hasTime
        } else if !intent.hasTime, fallback.hasTime, let d = intent.date, let f = fallback.date,
                  Calendar.current.isDate(d, inSameDayAs: f) {
            intent.date = f          // same day, but the rules also caught the time
            intent.hasTime = true
        }
        if intent.repeatInterval != .none, intent.date == nil {
            intent.date = rep.weekday.flatMap { RuleBasedVoiceIntentParser.nextOccurrence(ofWeekday: $0, onOrAfter: context.now) }
                ?? Calendar.current.startOfDay(for: context.now)
        }

        // People, store and trip: must exist AND be in what was said.
        let spokenPeople = ai.people.filter { Self.spoken($0, in: transcript) }
        intent.assignedMembers = RuleBasedVoiceIntentParser.memberIndices(for: spokenPeople, members: context.members)
        if intent.assignedMembers.isEmpty { intent.assignedMembers = fallback.assignedMembers }
        if Self.spoken(ai.store, in: transcript) {
            intent.store = RuleBasedVoiceIntentParser.knownStore(ai.store, stores: context.stores)
        }
        if intent.store == nil { intent.store = fallback.store }
        intent.tripId = rules.extractTrip(transcript, trips: context.trips).1?.id ?? fallback.tripId
        if intent.kind == .packing, intent.tripId == nil {
            intent.tripId = RuleBasedVoiceIntentParser.soleUpcomingTrip(context.trips, now: context.now)?.id
        }

        switch intent.kind {
        case .shopping, .packing:
            // Quantities: the rules' exact reading of the same item wins;
            // otherwise keep the model's only if it's a real amount.
            let rulesQuantity = Dictionary(fallback.items.map { ($0.name.lowercased(), $0.quantity) },
                                           uniquingKeysWith: { a, _ in a })
            intent.items = ai.items.compactMap { item in
                var name = item.name
                var quantity = item.quantity.trimmingCharacters(in: .whitespaces)
                let (rest, q) = RuleBasedVoiceIntentParser.extractQuantity(name)
                if q != nil || rest != name { name = rest; if quantity.isEmpty { quantity = q ?? "" } }
                name = rules.tidy(name, fallback: "")
                guard !name.isEmpty, Self.mostlySpoken(name, heard: heard) else { return nil }
                if let exact = rulesQuantity[name.lowercased()] {
                    quantity = exact ?? ""
                } else if Self.junkQuantities.contains(quantity.lowercased()) {
                    quantity = ""
                }
                return VoiceItem(name: name, quantity: quantity.isEmpty ? nil : quantity)
            }
            if intent.items.isEmpty { return nil }
        case .chore:
            intent.isGardening = fallback.isGardening || context.defaultKind == .plant
                || Self.spoken("garden", in: transcript)
            intent.title = rules.tidy(ai.title, fallback: "")
            if intent.title.isEmpty || !Self.mostlySpoken(intent.title, heard: heard) { return nil }
        case .meal:
            intent.title = rules.tidy(ai.title, fallback: "")
            if !intent.title.isEmpty, !Self.mostlySpoken(intent.title, heard: heard) { return nil }
            if intent.title.isEmpty, fallback.kind == .meal { intent.title = fallback.title }
            let type = ai.mealType.trimmingCharacters(in: .whitespaces).lowercased()
            let spokenType = Self.spoken(type, in: transcript) || (type == "dinner" && Self.spoken("supper", in: transcript))
            intent.mealType = spokenType ? (MealType(rawValue: type) ?? .dinner) : (fallback.mealType ?? .dinner)
            if intent.date == nil { intent.date = Calendar.current.startOfDay(for: context.now) }
        case .plant, .want:
            break   // handled above
        }
        return intent
    }

    private func mergePlant(_ ai: AIVoiceResult, into base: VoiceIntent, transcript: String,
                            context: VoiceContext, fallback: VoiceIntent, heard: Set<String>) -> VoiceIntent? {
        var intent = base
        intent.title = rules.tidy(ai.title, fallback: "")
        guard !intent.title.isEmpty, Self.mostlySpoken(intent.title, heard: heard) else { return nil }
        // "Plants" / "Seedlings" isn't a crop; the rules' name is better then.
        let generic: Set<String> = ["plant", "plants", "seedling", "seedlings", "veggies", "vegetables", "seeds", "crop", "crops"]
        if generic.contains(intent.title.lowercased()), fallback.kind == .plant, !fallback.title.isEmpty {
            intent.title = fallback.title
        }
        let cal = Calendar.current
        let ready = rules.extractDateDetailed(ai.readyWords, now: context.now)
        intent.date = ready.date.map { cal.startOfDay(for: $0) } ?? (fallback.kind == .plant ? fallback.date : nil)
        let planted = rules.extractDateDetailed(ai.plantedWords, now: context.now)
        intent.plantedAt = planted.date.map { cal.startOfDay(for: $0) } ?? (fallback.kind == .plant ? fallback.plantedAt : nil)
        // Quantity and "always ready" come from the rules' exact reading.
        if fallback.kind == .plant {
            intent.quantity = fallback.quantity
            intent.alwaysReady = fallback.alwaysReady && intent.date == nil
        }
        if !intent.alwaysReady, intent.date == nil,
           RuleBasedVoiceIntentParser.alwaysReadyPlants.contains(intent.title.lowercased()) {
            intent.alwaysReady = true
        }
        intent.assignedMembers = []
        return intent
    }

    private func mergeWant(_ ai: AIVoiceResult, into base: VoiceIntent, transcript: String,
                           context: VoiceContext, fallback: VoiceIntent, heard: Set<String>) -> VoiceIntent? {
        var intent = base
        intent.title = rules.tidy(ai.title, fallback: "")
        guard !intent.title.isEmpty, Self.mostlySpoken(intent.title, heard: heard) else { return nil }
        // A budget only if its number was actually said.
        let digits = ai.budget.filter(\.isNumber)
        let spokenDigits = transcript.filter(\.isNumber)
        if fallback.kind == .want, let exact = fallback.budget {
            intent.budget = exact                       // rules normalise "$" and words
        } else if !digits.isEmpty, spokenDigits.contains(digits) {
            var b = ai.budget.trimmingCharacters(in: .whitespaces)
            if !b.contains("$"), let r = b.range(of: #"\d"#, options: .regularExpression) {
                b.insert("$", at: r.lowerBound)
            }
            intent.budget = b
        }
        func grounded(_ list: [String], must: Bool) -> [VoiceCriterion] {
            list.compactMap { raw in
                let text = rules.tidy(raw, fallback: "")
                return !text.isEmpty && Self.mostlySpoken(text, heard: heard) ? VoiceCriterion(text: text, isMustHave: must) : nil
            }
        }
        // The rules read must/nice from the exact words ("has to be",
        // "would be nice"); the model sometimes mixes them up. Use the rules'
        // list when they found one, the model's otherwise.
        if fallback.kind == .want, !fallback.criteria.isEmpty {
            intent.criteria = fallback.criteria
        } else {
            intent.criteria = grounded(ai.mustHaves, must: true) + grounded(ai.niceToHaves, must: false)
        }
        let spokenPeople = ai.people.filter { Self.spoken($0, in: transcript) }
        intent.assignedMembers = RuleBasedVoiceIntentParser.memberIndices(for: spokenPeople, members: context.members)
        if intent.assignedMembers.isEmpty { intent.assignedMembers = fallback.assignedMembers }
        return intent
    }

    // MARK: Grounding checks

    /// Quantities the model sometimes fills in when none was said.
    static let junkQuantities: Set<String> = ["none", "some", "n/a", "na", "-", "0", "1", "one", "a", "an", "any"]

    private static let ignorable: Set<String> = [
        "the", "a", "an", "to", "of", "and", "for", "on", "in", "at", "up", "out", "some", "my", "our",
    ]

    static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
    }

    /// The name appears in the sentence as whole words.
    static func spoken(_ name: String, in transcript: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return false }
        return RuleBasedVoiceIntentParser.firstMatch(
            in: transcript, pattern: "\\b" + NSRegularExpression.escapedPattern(for: n) + "\\b") != nil
    }

    /// At least two thirds of the phrase's real words were said (a shared
    /// 4-letter start counts, so "scrub"/"scrubbing" and "garbage"/"garbages"
    /// match). Stops the model swapping in a different task or item.
    static func mostlySpoken(_ phrase: String, heard: Set<String>) -> Bool {
        let wanted = words(phrase).subtracting(ignorable)
        guard !wanted.isEmpty else { return true }
        let hits = wanted.filter { w in
            heard.contains(w) || heard.contains { h in h.count >= 4 && w.count >= 4 && h.prefix(4) == w.prefix(4) }
        }
        return Double(hits.count) / Double(wanted.count) >= 2.0 / 3.0
    }
}

#endif
