import SwiftUI

struct DisplaySettingsView: View {
    @Bindable var preferences: PreferencesManager
    let displayManager: DisplayManager
    let onApplyLayout: () -> Void

    var body: some View {
        Form {
            Section {
                Toggle("Automatically detect external display", isOn: Binding(
                    get: { preferences.autoSelectExternalDisplay },
                    set: { newValue in
                        preferences.autoSelectExternalDisplay = newValue
                        onApplyLayout()
                    }
                ))

                if !preferences.autoSelectExternalDisplay {
                    Picker("Target display", selection: Binding(
                        get: { preferences.preferredDisplayID ?? "" },
                        set: { newID in
                            if let display = displayManager.connectedDisplays.first(where: { $0.id == newID }) {
                                displayManager.selectDisplay(display, preferences: preferences)
                                onApplyLayout()
                            }
                        }
                    )) {
                        ForEach(displayManager.connectedDisplays) { display in
                            Text("\(display.name) — \(display.resolutionDescription) (\(display.badgeText))")
                                .tag(display.id)
                        }
                    }
                }

                if let active = displayManager.activeTargetDisplay {
                    LabeledContent("Active Display") {
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(active.name)
                                    .fontWeight(.medium)
                                Text(active.badgeText)
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(.quaternary, in: Capsule())
                            }
                            Text(active.resolutionDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    LabeledContent("Active Display") {
                        Label(
                            preferences.preferredDisplayName.map { "\($0) (Disconnected)" } ?? "No External Display Connected",
                            systemImage: "display.trianglebadge.exclamationmark"
                        )
                        .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Target Display")
            }

            Section {
                Picker("Position on screen", selection: Binding(
                    get: { preferences.dockPosition },
                    set: { newValue in
                        preferences.dockPosition = newValue
                        onApplyLayout()
                    }
                )) {
                    ForEach(DockPosition.allCases) { position in
                        Text(position.title).tag(position)
                    }
                }
                .pickerStyle(.segmented)

                Picker("Alignment", selection: Binding(
                    get: { preferences.dockAlignment },
                    set: { newValue in
                        preferences.dockAlignment = newValue
                        onApplyLayout()
                    }
                )) {
                    ForEach(DockAlignment.allCases) { alignment in
                        Text(alignment.title(for: preferences.dockPosition)).tag(alignment)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Placement")
            }

            Section {
                Toggle("Hide when selected display is disconnected", isOn: $preferences.hideWhenDisconnected)
                Toggle("Fall back to primary display when external display is disconnected", isOn: Binding(
                    get: { preferences.fallbackToPrimaryDisplay },
                    set: { newValue in
                        preferences.fallbackToPrimaryDisplay = newValue
                        onApplyLayout()
                    }
                ))
            } header: {
                Text("Disconnection Handling")
            } footer: {
                Text("By default, DualDock hides automatically when your external monitor disconnects and restores when it reconnects.")
            }
        }
        .formStyle(.grouped)
    }
}
