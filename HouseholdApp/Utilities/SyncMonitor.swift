// SyncMonitor.swift
// HouseholdApp
//
// Tells people when their changes haven't reached everyone else yet, instead
// of letting a silently queued edit look like a bug.
//
// Firestore saves every write on the phone first and sends it when it can, so
// nothing is lost while offline, or while the server refuses writes (the free
// plan's daily write quota, Nov 2026). Two signals:
//  - offline: the network path (NWPathMonitor).
//  - behind: online, but writes have been pending for over 20 s.
//    `waitForPendingWrites` resolves once everything written so far is
//    acknowledged; it's local and free (no reads or writes), so it's simply
//    re-armed every few seconds.

import SwiftUI
import Network
import FirebaseFirestore

@MainActor
final class SyncMonitor: ObservableObject {
    enum Status: Equatable { case synced, offline, behind }

    @Published private(set) var status: Status = .synced

    private let pathMonitor = NWPathMonitor()
    private var isOnline = true
    private var waitStartedAt: Date?
    private var timer: Timer?

    /// How long writes may stay unacknowledged while online before saying so.
    private let behindAfter: TimeInterval = 20

    init() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in
                self?.isOnline = online
                self?.recompute()
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "SyncMonitor.path"))
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    deinit {
        pathMonitor.cancel()
        timer?.invalidate()
    }

    private func tick() {
        if waitStartedAt == nil, !AuthController.isClearingDatabase {
            let started = Date()
            waitStartedAt = started
            Firestore.firestore().waitForPendingWrites { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.waitStartedAt == started else { return }
                    self.waitStartedAt = nil
                    self.recompute()
                }
            }
        }
        recompute()
    }

    private func recompute() {
        let stuck = waitStartedAt.map { Date().timeIntervalSince($0) > behindAfter } ?? false
        let next: Status = !isOnline ? .offline : (stuck ? .behind : .synced)
        guard next != status else { return }
        withMotion(.snappy) { status = next }
        if next != .synced, let text = SyncBanner.text(for: next) {
            UIAccessibility.post(notification: .announcement, argument: text)
        }
    }
}

/// A one-line strip under the top edge while changes are waiting to sync.
struct SyncBanner: View {
    @EnvironmentObject private var sync: SyncMonitor

    static func text(for status: SyncMonitor.Status) -> String? {
        switch status {
        case .synced:  return nil
        case .offline: return "You're offline. Changes are saved on this phone and will sync when you reconnect."
        case .behind:  return "Some changes haven't synced yet. They're saved on this phone and will keep trying."
        }
    }

    var body: some View {
        if let text = Self.text(for: sync.status) {
            let color: Color = sync.status == .offline ? .secondary : .orange
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: sync.status == .offline ? "wifi.slash" : "arrow.triangle.2.circlepath")
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(color.opacity(0.12))
            .background(.bar)
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .combine)
        }
    }
}
