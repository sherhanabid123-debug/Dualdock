import AppKit
import SwiftUI

struct GeneralSettingsView: View {
    @Bindable var preferences: PreferencesManager
    @State private var showMenuBarHideConfirmation = false

    var body: some View {
        Form {
            Section {
                Toggle("Enable DualDock", isOn: $preferences.isEnabled)

                Toggle("Launch at login", isOn: Binding(
                    get: { preferences.launchAtLogin },
                    set: { newValue in
                        _ = preferences.setLaunchAtLogin(newValue)
                    }
                ))

                Toggle("Show menu bar icon", isOn: Binding(
                    get: { preferences.showMenuBarIcon },
                    set: { newValue in
                        if !newValue && preferences.showMenuBarIcon {
                            showMenuBarHideConfirmation = true
                        } else {
                            preferences.showMenuBarIcon = newValue
                        }
                    }
                ))
            } header: {
                Text("Startup & Status")
            } footer: {
                if !preferences.showMenuBarIcon {
                    Text("Menu bar icon is hidden. Reopen DualDock from Finder or Spotlight to open Settings.")
                }
            }

            Section {
                Toggle("Show running applications", isOn: $preferences.showRunningApplications)
                Toggle("Hide during fullscreen usage", isOn: $preferences.hideDuringFullscreen)
            } header: {
                Text("Dock Behaviour")
            } footer: {
                Text("When enabled, running applications not pinned to DualDock appear in a separate section on the right or bottom.")
            }
        }
        .formStyle(.grouped)
        .alert("Hide Menu Bar Icon?", isPresented: $showMenuBarHideConfirmation) {
            Button("Hide Icon", role: .destructive) {
                preferences.showMenuBarIcon = false
            }
            Button("Keep Icon", role: .cancel) {}
        } message: {
            Text("If you hide the menu bar icon, you can reopen DualDock Settings anytime by launching DualDock from Finder or Spotlight.")
        }
    }
}
