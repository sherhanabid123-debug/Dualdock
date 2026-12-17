import SwiftUI

enum SettingsTab: Hashable {
    case general
    case display
    case appearance
    case applications
    case behaviour
    case about
}

@MainActor
@Observable
final class SettingsCoordinator {
    var selectedTab: SettingsTab = .general
}

struct SettingsView: View {
    @Bindable var coordinator: SettingsCoordinator
    let preferences: PreferencesManager
    let displayManager: DisplayManager
    let dockManager: DockManager
    let visibilityManager: DockVisibilityManager
    let onApplyLayout: () -> Void

    var body: some View {
        TabView(selection: $coordinator.selectedTab) {
            GeneralSettingsView(preferences: preferences)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }
                .tag(SettingsTab.general)

            DisplaySettingsView(
                preferences: preferences,
                displayManager: displayManager,
                onApplyLayout: onApplyLayout
            )
            .tabItem {
                Label("Display", systemImage: "display")
            }
            .tag(SettingsTab.display)

            AppearanceSettingsView(
                preferences: preferences,
                dockManager: dockManager
            )
            .tabItem {
                Label("Appearance", systemImage: "paintbrush")
            }
            .tag(SettingsTab.appearance)

            ApplicationsSettingsView(
                preferences: preferences,
                dockManager: dockManager
            )
            .tabItem {
                Label("Applications", systemImage: "square.grid.2x2")
            }
            .tag(SettingsTab.applications)

            BehaviourSettingsView(
                preferences: preferences,
                onAutoHideChanged: {
                    visibilityManager.handleAutoHideSettingChanged()
                }
            )
            .tabItem {
                Label("Behaviour", systemImage: "sparkles")
            }
            .tag(SettingsTab.behaviour)

            AboutSettingsView()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
                .tag(SettingsTab.about)
        }
        .frame(width: 640, height: 530)
    }
}
