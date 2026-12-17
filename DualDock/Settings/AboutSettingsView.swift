import AppKit
import SwiftUI

struct AboutSettingsView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    private var copyright: String {
        Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String
            ?? "Copyright © 2026 Sherhan Abid. All rights reserved."
    }

    var body: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 12)

            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 84, height: 84)

            Text("DualDock")
                .font(.title.bold())

            Text("Version \(version) (Build \(build))")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Text("A lightweight, native secondary Dock for macOS multi-display setups. Runs independently alongside the built-in macOS Dock without modifying system preferences.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)

            Divider()
                .frame(width: 280)
                .padding(.vertical, 4)

            VStack(spacing: 4) {
                Label("100% Local & Offline — Zero Telemetry", systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(copyright)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
