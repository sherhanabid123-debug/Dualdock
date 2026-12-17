import SwiftUI

struct BehaviourSettingsView: View {
    @Bindable var preferences: PreferencesManager
    let onAutoHideChanged: () -> Void

    var body: some View {
        Form {
            Section {
                Toggle("Automatically hide and show DualDock", isOn: Binding(
                    get: { preferences.autoHideEnabled },
                    set: { newValue in
                        preferences.autoHideEnabled = newValue
                        onAutoHideChanged()
                    }
                ))

                if preferences.autoHideEnabled {
                    LabeledContent("Reveal delay") {
                        HStack(spacing: 10) {
                            Slider(value: $preferences.revealDelay, in: 0.0...0.8, step: 0.05)
                                .frame(width: 200)
                            Text(String(format: "%.2fs", preferences.revealDelay))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }

                    LabeledContent("Auto-hide delay") {
                        HStack(spacing: 10) {
                            Slider(value: $preferences.autoHideDelay, in: 0.1...2.0, step: 0.1)
                                .frame(width: 200)
                            Text(String(format: "%.1fs", preferences.autoHideDelay))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 48, alignment: .trailing)
                        }
                    }
                }
            } header: {
                Text("Auto-Hide")
            } footer: {
                Text("When enabled, DualDock hides off-screen and reveals when your cursor reaches the configured display edge.")
            }

            Section {
                Toggle("Enable animations", isOn: $preferences.animationsEnabled)
                Toggle("Respect macOS Reduce Motion", isOn: $preferences.respectReduceMotion)
                Toggle("Respect macOS Reduce Transparency", isOn: $preferences.respectReduceTransparency)
            } header: {
                Text("Motion & Accessibility")
            }
        }
        .formStyle(.grouped)
    }
}
