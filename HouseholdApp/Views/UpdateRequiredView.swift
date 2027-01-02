// UpdateRequiredView.swift
// Covers the app when the App Store has a newer version (AppUpdateChecker).

import SwiftUI

struct UpdateRequiredView: View {
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .largeTitle) private var iconSize = 56.0

    let update: AppUpdate
    let notNow: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: iconSize))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                Text("Update MapleHome")
                    .font(.title.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Text("Version \(update.version) is out. \(update.isMandatory ? "Update to keep using the app" : "You'll need it to keep using the app"), so everyone in your household is on the same version.")
                    .foregroundStyle(.secondary)
                Text("Your lists are safe, and nothing is lost when you update.")
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .padding(.vertical, 48)
            .frame(maxWidth: 500)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Button { openURL(AppUpdateChecker.storeURL) } label: {
                    Text("Open the App Store").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
                if update.isMandatory {
                    Text("No Update button there yet? Close the App Store and open it again.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                } else {
                    Button(action: notNow) { Text("Not Now").frame(maxWidth: .infinity, minHeight: 44) }
                }
            }
            .frame(maxWidth: 500)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .accessibilityAddTraits(.isModal)
    }
}
