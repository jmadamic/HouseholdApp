// PackingListView.swift
// The Trips tab (AppTab.packing): one row per trip/event, each opening its packing list.

import SwiftUI

struct PackingListView: View {

    @EnvironmentObject private var appSettings:   AppSettings
    @EnvironmentObject private var tripStore:     TripStore
    @EnvironmentObject private var packingStore:  PackingStore
    @EnvironmentObject private var householdCtrl: HouseholdController

    @State private var showingAddTrip  = false
    @State private var showingVoice = false
    @State private var showingVoicePaywall = false
    @EnvironmentObject private var subscriptions: SubscriptionStore
    @State private var tripToEdit: TripDoc? = nil
    @State private var showDeleteAlert = false
    @State private var tripToDelete: TripDoc? = nil

    private var householdId: String { householdCtrl.household?.id ?? "" }

    var body: some View {
        NavigationStack {
            Group {
                if tripStore.trips.isEmpty {   // nothing at all, archived included
                    ContentUnavailableView("No Trips", systemImage: "suitcase.rolling.fill",
                                          description: Text("Tap + to create a trip or event to pack for."))
                } else {
                    List {
                        ForEach(tripStore.activeTrips) { trip in
                            NavigationLink {
                                TripDetailView(trip: trip)
                            } label: {
                                tripRow(trip)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    tripToDelete = trip; showDeleteAlert = true
                                } label: { Label("Delete", systemImage: "trash") }
                            }
                            .swipeActions(edge: .leading) {
                                Button { tripToEdit = trip } label: {
                                    Label("Edit", systemImage: "pencil")
                                }
                                .tint(.blue)
                                Button {
                                    tripStore.setArchived(trip, true, householdId: householdId)
                                } label: { Label("Archive", systemImage: "archivebox") }
                                .tint(.indigo)
                            }
                        }

                        if !tripStore.archivedTrips.isEmpty {
                            Section {
                                NavigationLink {
                                    ArchivedTripsView()
                                } label: {
                                    Label("Archived Trips", systemImage: "archivebox")
                                        .badge(tripStore.archivedTrips.count)
                                }
                            } footer: {
                                Text("Trips clear a week after they end. Archive one to keep its packing list for next time.")
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(.compact)
                }
            }
            .navigationTitle("Trips")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        if subscriptions.isUnlocked(.voice) { showingVoice = true } else { showingVoicePaywall = true }
                    } label: {
                        Image(systemName: "mic.fill").font(.title3)
                    }
                    .accessibilityLabel("Add by voice")
                }
                ToolbarItem(placement: .navigationBarLeading) { GuideButton(tab: .packing) }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingAddTrip = true } label: {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }
                    .accessibilityLabel("Add Trip")
                }
            }
            .sheet(isPresented: $showingAddTrip) { TripFormView(trip: nil) }
            .sheet(isPresented: $showingVoice) { VoiceCaptureView(defaultKind: .packing) }
            .paywall(isPresented: $showingVoicePaywall, feature: .voice)
            .sheet(item: $tripToEdit)            { TripFormView(trip: $0) }
            .alert("Delete Trip?", isPresented: $showDeleteAlert, presenting: tripToDelete) { trip in
                Button("Delete", role: .destructive) {
                    tripStore.delete(trip, householdId: householdId)
                }
                Button("Cancel", role: .cancel) {}
            } message: { trip in
                let count = packingStore.items(forTrip: trip.id).count
                return Text("\"\(trip.nameSafe)\" and its \(count) packing item(s) will be permanently deleted.")
            }
        }
    }

    /// The trip's own reminders for VoiceOver; empty when it uses the default.
    private func reminderSummary(_ trip: TripDoc) -> String {
        guard let r = trip.reminders else { return "" }
        guard !r.daysBefore.isEmpty else { return ", no reminders" }
        return ", reminders " + r.daysBefore.sorted(by: >).map(TripReminders.label).joined(separator: ", ")
    }

    private func tripRow(_ trip: TripDoc) -> some View {
        let items  = packingStore.items(forTrip: trip.id)
        let packed = items.filter(\.isPacked).count

        return HStack(spacing: 12) {
            Image(systemName: "suitcase.rolling.fill")
                .font(.title3)
                .foregroundStyle(.blue)
                .frame(width: 32)
            VStack(alignment: .leading, spacing: 4) {
                Text(trip.nameSafe).font(.body)
                TagRow {
                    Text(trip.dateRangeLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    if let countdown = trip.countdownLabel {
                        Text(countdown).tagPill(.blue)
                    }
                    if let reminders = trip.reminders {
                        // Only trips with their own reminders; the rest follow the default.
                        Label(reminders.summary ?? "No reminders",
                              systemImage: reminders.summary == nil ? "bell.slash" : "bell")
                            .labelStyle(.tag)
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            .accessibilityLabel(reminders.summary == nil ? "No reminders"
                                : "Reminders: " + reminders.daysBefore.sorted(by: >)
                                    .map(TripReminders.label).joined(separator: ", "))
                    }
                }
            }
            Spacer()
            if !items.isEmpty {
                Text("\(packed)/\(items.count)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(packed == items.count ? .green : .secondary)
            }
        }
        // One element, so the row's button reads this summary rather than
        // its children's text run together (see ShoppingRowView).
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(trip.nameSafe), \(trip.dateRangeLabel), \(packed) of \(items.count) items packed\(reminderSummary(trip))")
    }
}
