import SwiftUI

@main
struct DualDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(
                coordinator: appDelegate.settingsCoordinator,
                preferences: appDelegate.preferences,
                displayManager: appDelegate.displayManager,
                dockManager: appDelegate.dockManager,
                visibilityManager: appDelegate.visibilityManager,
                onApplyLayout: {
                    appDelegate.dockLayoutChangedFromSettings()
                }
            )
        }
    }
}
