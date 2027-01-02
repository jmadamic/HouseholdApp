// VoiceCaptureView.swift
// Voice entry. Opens listening; stops by itself after a pause; then:
//  - a chore or meal opens its normal form, filled in, to confirm;
//  - shopping or packing items show as a checklist to untick, edit and add
//    in one go (several items per sentence).
// Nothing is saved until the person confirms.
//
// Parsing uses Apple Intelligence on phones that support it, otherwise the
// rules parser (VoiceParsers.best()).

import SwiftUI

struct VoiceCaptureView: View {

    /// The tab voice was opened from: the kind assumed when nothing says otherwise.
    var defaultKind: VoiceIntentKind = .chore

    /// The mic glyph grows with Dynamic Type.
    @ScaledMetric(relativeTo: .largeTitle) private var micSize: CGFloat = 48
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appSettings: AppSettings
    @EnvironmentObject private var householdCtrl: HouseholdController
    @EnvironmentObject private var shoppingStore: ShoppingStore
    @EnvironmentObject private var packingStore: PackingStore
    @EnvironmentObject private var tripStore: TripStore
    @EnvironmentObject private var wishStore: WishStore

    @StateObject private var speech = SpeechCapture()
    @State private var isParsing = false
    @State private var intent: VoiceIntent? = nil
    @State private var items: [ReviewItem] = []
    @State private var store: String = ""
    @State private var tripId: String = ""
    @State private var choreDraft: ChoreDoc? = nil
    @State private var shoppingDraft: ShoppingItemDoc? = nil
    @State private var mealDraft: MealDoc? = nil
    @State private var plantDraft: GardenPlantDoc? = nil
    // Wants review
    @State private var wantName = ""
    @State private var wantBudget = ""
    @State private var wantCriteria: [ReviewCriterion] = []

    private struct ReviewCriterion: Identifiable {
        let id = UUID()
        var include = true
        var text: String
        var isMustHave: Bool
    }

    @State private var parser: any VoiceIntentParsing = VoiceParsers.best()

    private struct ReviewItem: Identifiable {
        let id = UUID()
        var include = true
        var name: String
        var quantity: String
    }

    var body: some View {
        NavigationStack {
            Group {
                if let intent, intent.kind == .want {
                    wantReview(intent)
                } else if let intent, intent.kind == .shopping || intent.kind == .packing {
                    reviewList(intent)
                } else {
                    listeningView
                }
            }
            .navigationTitle(intent.map { $0.kind == .want ? "New Want" : $0.kind == .packing ? "Packing List" : "Shopping List" } ?? "Voice Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { speech.reset(); dismiss() }
                }
            }
            .task {
                parser.prepare(context: voiceContext)
                #if DEBUG
                if let text = SpeechCapture.simulatedTranscript {
                    // As if spoken: real speech takes seconds, so the sheet
                    // has finished appearing before a form is presented.
                    try? await Task.sleep(for: .seconds(1))
                    speech.simulate(text)
                    return
                }
                #endif
                await speech.start()
            }
            .onDisappear { speech.reset() }
            .onChange(of: speech.finishedCount) { _, _ in Task { await understand() } }
            // A form closing (saved or cancelled) ends voice entry too.
            .sheet(item: $choreDraft, onDismiss: { dismiss() }) { draft in
                ChoreFormView(chore: draft, isPrefilledDraft: true)
            }
            .sheet(item: $mealDraft, onDismiss: { dismiss() }) { draft in
                MealFormView(meal: draft, isPrefilledDraft: true)
            }
            .sheet(item: $plantDraft, onDismiss: { dismiss() }) { draft in
                // Indoor only when asked from that side of Plants; the form can switch.
                let shown = UserDefaults.standard.string(forKey: PlantSide.storageKey).flatMap(PlantSide.init)
                PlantFormView(draft: draft, side: defaultKind == .plant ? shown ?? .outdoor : .outdoor)
            }
            .sheet(item: $shoppingDraft, onDismiss: { dismiss() }) { draft in
                ShoppingFormView(item: draft, isPrefilledDraft: true)
            }
        }
    }

    // MARK: - Listening

    private var listeningView: some View {
        VStack(spacing: 20) {
            Spacer()

            Button {
                if speech.isRecording { speech.finish() } else { restart() }
            } label: {
                ZStack {
                    Circle()
                        .fill(speech.isRecording ? Color.red.opacity(0.15) : Color.accentColor.opacity(0.12))
                        .frame(width: 140, height: 140)
                    if isParsing {
                        ProgressView().controlSize(.large)
                    } else {
                        Image(systemName: speech.isRecording ? "waveform" : "mic.fill")
                            .font(.system(size: micSize))
                            .foregroundStyle(speech.isRecording ? Color.red : Color.accentColor)
                            .symbolEffect(.variableColor.iterative, isActive: speech.isRecording && !reduceMotion)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(isParsing)
            .accessibilityLabel(speech.isRecording ? "Stop listening" : "Start listening")

            Text(statusText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !speech.transcript.isEmpty {
                Text("\u{201C}\(speech.transcript)\u{201D}")
                    .font(.body)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
                    .padding(.horizontal)
            }

            if let error = speech.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            Spacer()

            if speech.transcript.isEmpty, !isParsing {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Try saying:").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(examples, id: \.self) { Text("\u{201C}\($0)\u{201D}") }
                    if VoiceParsers.usesAppleIntelligence {
                        Label("Understood with Apple Intelligence, on this iPhone", systemImage: "sparkles")
                            .padding(.top, 4)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
        }
    }

    private var statusText: String {
        if isParsing { return "Working it out…" }
        if speech.isRecording { return speech.transcript.isEmpty ? "Listening…" : "Listening… pause when you're done" }
        return speech.transcript.isEmpty ? "Tap the mic and say what you need" : "Tap the mic to try again"
    }

    private var examples: [String] {
        switch defaultKind {
        case .shopping: return ["We need milk, eggs and 2 loaves of bread",
                                "Paper towels and dish soap from Costco",
                                "We're out of coffee"]
        case .meal:     return ["Tacos for dinner Friday",
                                "Pancakes for breakfast tomorrow",
                                "Spaghetti on Wednesday"]
        case .packing:  return ["Sunscreen, towels and bug spray",
                                "Pack chargers for the cottage trip"]
        case .chore:    return ["Take out the garbage every Tuesday",
                                "Alex needs to mow the lawn this weekend",
                                "Remind me to call the plumber tomorrow at 3"]
        case .plant:    return ["Planted 3 tomato plants today, ready in 60 days",
                                "Basil, always ready",
                                "Weed the vegetable beds on Saturday"]
        case .want:     return ["Looking for a dishwasher under $800 that's quiet",
                                "A new couch, must be comfy, ideally grey",
                                "Winter tires for Alex's car"]
        }
    }

    private func restart() {
        intent = nil
        parser.prepare(context: voiceContext)
        Task { await speech.start() }
    }

    private var voiceContext: VoiceContext {
        VoiceContext(
            members: appSettings.members,
            stores: appSettings.stores,
            trips: tripStore.activeTrips.map { VoiceTrip(id: $0.id, name: $0.name, startDate: $0.startDate) },
            defaultKind: defaultKind,
            now: Date())
    }

    // MARK: - Understanding

    private func understand() async {
        let text = speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        isParsing = true
        let result = await parser.parse(text, context: voiceContext)
        isParsing = false
        route(result)
    }

    private func route(_ result: VoiceIntent) {
        switch result.kind {
        case .chore:
            choreDraft = choreDoc(from: result)
        case .meal:
            mealDraft = mealDoc(from: result)
        case .shopping, .packing:
            items = result.items.map { ReviewItem(name: $0.name, quantity: $0.quantity ?? "") }
            store = result.store ?? ""
            tripId = result.tripId ?? tripStore.activeTrips.first?.id ?? ""
            intent = result
        case .plant:
            plantDraft = plantDoc(from: result)
        case .want:
            wantName = result.title
            wantBudget = result.budget ?? ""
            wantCriteria = result.criteria.map { ReviewCriterion(text: $0.text, isMustHave: $0.isMustHave) }
            intent = result
        }
    }

    // MARK: - Want review

    @ViewBuilder
    private func wantReview(_ intent: VoiceIntent) -> some View {
        Form {
            Section {
                TextField("What do you want?", text: $wantName)
                TextField("Budget (optional, e.g. \"under $1500\")", text: $wantBudget)
            } header: {
                Text("\u{201C}\(intent.transcript)\u{201D}").textCase(nil)
            } footer: {
                if intent.usedAppleIntelligence {
                    Label("Understood with Apple Intelligence", systemImage: "sparkles")
                }
            }

            if !wantCriteria.isEmpty {
                Section {
                    ForEach($wantCriteria) { $c in
                        HStack(spacing: 12) {
                            Button { c.include.toggle() } label: {
                                Image(systemName: c.include ? "checkmark.circle.fill" : "circle")
                                    .font(.title3)
                                    .foregroundStyle(c.include ? Color.accentColor : Color.secondary)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(c.include ? "Included" : "Left out")
                            TextField("Quality", text: $c.text)
                                .foregroundStyle(c.include ? .primary : .secondary)
                            Button { c.isMustHave.toggle() } label: {
                                Text(c.isMustHave ? "Must" : "Nice")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(c.isMustHave ? Color.accentColor : Color.secondary)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .background((c.isMustHave ? Color.accentColor : Color.secondary).opacity(0.12), in: Capsule())
                                    .frame(minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(c.isMustHave ? "Must have" : "Nice to have")
                            .accessibilityHint("Double tap to switch")
                        }
                    }
                    .onDelete { wantCriteria.remove(atOffsets: $0) }
                } header: {
                    Text("What it needs")
                } footer: {
                    Text("Tap Must or Nice to switch. You can add notes and links after.")
                }
            }

            if !intent.assignedMembers.isEmpty {
                Section {
                    LabeledContent("For", value: intent.assignedMembers.map { appSettings.memberName(at: $0) }.joined(separator: ", "))
                }
            }

            Section {
                Button {
                    addWant(intent)
                } label: {
                    Text("Add to Wants")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(wantName.trimmingCharacters(in: .whitespaces).isEmpty)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                Button("Say It Again") { restart() }
            }
        }
    }

    private func addWant(_ intent: VoiceIntent) {
        guard let hid = householdCtrl.household?.id else { return }
        let budget = wantBudget.trimmingCharacters(in: .whitespaces)
        let criteria = wantCriteria
            .filter { $0.include && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { WishCriterion(text: $0.text.trimmingCharacters(in: .whitespaces), isMustHave: $0.isMustHave) }
        wishStore.save(WishDoc(
            id: UUID().uuidString, name: wantName.trimmingCharacters(in: .whitespaces),
            status: WishStatus.looking.rawValue, notes: [], criteria: criteria, links: [],
            budget: budget.isEmpty ? nil : budget,
            assignedToMembers: intent.assignedMembers, createdAt: Date()
        ), householdId: hid)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }

    // MARK: - Review list (shopping / packing)

    @ViewBuilder
    private func reviewList(_ intent: VoiceIntent) -> some View {
        let isShopping = intent.kind == .shopping
        let count = items.filter { $0.include && !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }.count
        Form {
            Section {
                ForEach($items) { $item in
                    HStack(spacing: 12) {
                        Button { item.include.toggle() } label: {
                            Image(systemName: item.include ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(item.include ? Color.accentColor : Color.secondary)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.include ? "Included" : "Left out")
                        .accessibilityHint("Double tap to \(item.include ? "leave out" : "include") \(item.name)")
                        TextField("Item", text: $item.name)
                            .foregroundStyle(item.include ? .primary : .secondary)
                        TextField("Qty", text: $item.quantity)
                            .multilineTextAlignment(.trailing)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: 90)
                    }
                }
                .onDelete { items.remove(atOffsets: $0) }
            } header: {
                Text("\u{201C}\(intent.transcript)\u{201D}")
                    .textCase(nil)
            } footer: {
                if intent.usedAppleIntelligence {
                    Label("Understood with Apple Intelligence", systemImage: "sparkles")
                }
            }

            Section {
                if isShopping {
                    Picker("Store", selection: $store) {
                        Text("No store").tag("")
                        ForEach(storeChoices, id: \.self) { Text($0).tag($0) }
                    }
                    if let date = intent.date {
                        LabeledContent("Need by", value: date.formatted(date: .abbreviated, time: intent.hasTime ? .shortened : .omitted))
                    }
                } else if tripStore.activeTrips.isEmpty {
                    Text("Add a trip in the Trips tab first, then pack for it here.")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Trip", selection: $tripId) {
                        ForEach(tripStore.activeTrips) { Text($0.name).tag($0.id) }
                    }
                }
                if !intent.assignedMembers.isEmpty {
                    LabeledContent("For", value: intent.assignedMembers.map { appSettings.memberName(at: $0) }.joined(separator: ", "))
                }
            }

            Section {
                Button {
                    addAll(intent)
                } label: {
                    Text(count == 1 ? "Add 1 Item" : "Add \(count) Items")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(count == 0 || (!isShopping && tripId.isEmpty))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                if isShopping, items.count == 1, let only = items.first {
                    Button("More Details…") { shoppingDraft = shoppingDoc(only, intent: intent) }
                }
                Button("Say It Again") { restart() }
            }
        }
    }

    /// The household's stores, plus a new one that was just spoken.
    private var storeChoices: [String] {
        let known = appSettings.stores
        return store.isEmpty || known.contains(store) ? known : known + [store]
    }

    private func addAll(_ intent: VoiceIntent) {
        guard let hid = householdCtrl.household?.id else { return }
        if !store.isEmpty, !appSettings.stores.contains(store) { appSettings.addStore(store) }
        let chosen = items.filter { $0.include && !$0.name.trimmingCharacters(in: .whitespaces).isEmpty }
        if intent.kind == .shopping {
            for item in chosen { shoppingStore.save(shoppingDoc(item, intent: intent), householdId: hid) }
        } else {
            for item in chosen {
                let qty = item.quantity.trimmingCharacters(in: .whitespaces)
                let name = item.name.trimmingCharacters(in: .whitespaces)
                packingStore.save(PackingItemDoc(
                    id: UUID().uuidString, tripId: tripId,
                    name: qty.isEmpty ? name : "\(name) (\(qty))",
                    section: "Other", isPacked: false, packedAt: nil, createdAt: Date()
                ), householdId: hid)
            }
        }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }

    // MARK: - Drafts

    private func shoppingDoc(_ item: ReviewItem, intent: VoiceIntent) -> ShoppingItemDoc {
        let qty = item.quantity.trimmingCharacters(in: .whitespaces)
        var doc = ShoppingItemDoc(
            id: UUID().uuidString, name: item.name.trimmingCharacters(in: .whitespaces),
            quantity: qty.isEmpty ? nil : qty,
            store: store.isEmpty ? nil : store, itemType: nil,
            assignedToMembers: intent.assignedMembers,
            isPurchased: false, purchasedAt: nil, notes: nil,
            sortOrder: 0, createdAt: Date()
        )
        if let date = intent.date {
            doc.needByDate = date
            doc.hasNeedByTime = intent.hasTime
        }
        return doc
    }

    private func choreDoc(from intent: VoiceIntent) -> ChoreDoc {
        var chore = ChoreDoc(
            id: UUID().uuidString, title: intent.title, notes: nil,
            assignedToMembers: intent.assignedMembers,
            dueDateType: DueDateType.none.rawValue, dueDate: nil,
            repeatInterval: intent.repeatInterval.rawValue,
            isCompleted: false, completedAt: nil, completedByMembers: [],
            categoryId: nil, sortOrder: 0, createdAt: Date()
        )
        chore.customRepeat = intent.customRepeat
        if intent.isGardening { chore.isGardening = true }
        if let date = intent.date {
            chore.dueDateTypeEnum = .specificDate
            chore.dueDate = date
            chore.hasDueTime = intent.hasTime
        }
        return chore
    }

    private func plantDoc(from intent: VoiceIntent) -> GardenPlantDoc {
        let ready = Calendar.current.startOfDay(for: intent.date ?? Date())
        var plant = GardenPlantDoc(
            id: UUID().uuidString, name: intent.title, quantity: intent.quantity,
            expectedReadyDate: ready, plantedAt: intent.plantedAt, notes: nil,
            isHarvested: false, harvestedAt: nil, createdAt: Date()
        )
        plant.isAlwaysReady = intent.alwaysReady
        // No date said = no harvest, rather than one made up.
        plant.harvests = intent.alwaysReady || intent.date == nil ? [] : [PlantHarvest(expectedDate: ready)]
        return plant
    }

    private func mealDoc(from intent: VoiceIntent) -> MealDoc {
        var meal = MealDoc(
            id: UUID().uuidString, name: intent.title.isEmpty ? nil : intent.title,
            day: Calendar.current.startOfDay(for: intent.date ?? Date()),
            mealType: (intent.mealType ?? .dinner).rawValue,
            assignedToMembers: intent.assignedMembers, ingredients: [], notes: nil,
            isCompleted: false, completedAt: nil, createdAt: Date()
        )
        meal.tripId = intent.tripId
        return meal
    }
}
