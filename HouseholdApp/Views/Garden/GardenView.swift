// GardenView.swift
// The Plants tab: an Indoor/Outdoor switch over one list (PlantListView) and
// one plant screen (PlantDetailView). ("Garden" in names here is from before
// the tab was Plants.)

import SwiftUI

struct GardenView: View {

    @EnvironmentObject private var gardenStore:   GardenStore
    @EnvironmentObject private var plantStore:    HousePlantStore
    @EnvironmentObject private var router:        TabRouter

    @AppStorage(PlantSide.storageKey) private var side = PlantSide.outdoor
    /// The plant that's open.
    @State private var path: [String] = []
    @State private var showingAddPlant = false
    @State private var showingVoice = false
    @State private var showingVoicePaywall = false
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @State private var showingAddChore = false

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Picker("Show", selection: $side) {
                    ForEach(PlantSide.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 8)
                PlantListView(side: side) { path = [$0] }
                    .id(side)   // its own scroll position
            }
            .background(Color(.systemGroupedBackground))
            .navigationDestination(for: String.self) { PlantDetailView(plantId: $0) }
            .navigationTitle("Plants")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        if subscriptions.isUnlocked(.voice) { showingVoice = true } else { showingVoicePaywall = true }
                    } label: {
                        Image(systemName: "mic.fill").font(.title3)
                    }
                    .accessibilityLabel("Add by voice")
                }
                if side == .outdoor {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button { showingAddChore = true } label: {
                            Image(systemName: "checklist").font(.title3)
                        }
                        .accessibilityLabel("Add Garden Chore")
                    }
                }
                ToolbarItem(placement: .navigationBarLeading) { GuideButton(tab: .garden) }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingAddPlant = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .accessibilityLabel("Add Plant")
                }
            }
            .sheet(isPresented: $showingAddPlant) { PlantFormView(newOn: side) }
            .sheet(isPresented: $showingVoice) { VoiceCaptureView(defaultKind: .plant) }
            .paywall(isPresented: $showingVoicePaywall, feature: .voice)
            .sheet(isPresented: $showingAddChore) { ChoreFormView(chore: nil, defaultGardening: true) }
            .onAppear(perform: handleDeepLink)
            .onChange(of: router.plantToOpen) { _, _ in handleDeepLink() }
        }
    }

    /// Opens a plant from a care job in Chores.
    private func handleDeepLink() {
        guard let id = router.plantToOpen else { return }
        router.plantToOpen = nil
        if plantStore.plant(id) != nil { side = .indoor }
        else if gardenStore.plants.contains(where: { $0.id == id }) { side = .outdoor }
        else { return }
        path = [id]
    }
}
