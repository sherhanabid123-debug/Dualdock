import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let preferences = PreferencesManager()
    let applicationManager = ApplicationManager()
    let nativeDockReader = NativeDockReader()
    let runningAppsObserver = RunningAppsObserver()
    let displayManager = DisplayManager()
    let settingsCoordinator = SettingsCoordinator()

    private(set) lazy var dockManager = DockManager(
        preferences: preferences,
        applicationManager: applicationManager,
        nativeDockReader: nativeDockReader,
        runningAppsObserver: runningAppsObserver
    )

    private(set) lazy var visibilityManager = DockVisibilityManager(
        preferences: preferences,
        displayManager: displayManager
    )

    private var dockWindowController: DockWindowController?
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Skip launching live Dock panels when hosted by XCTest.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }

        NSApp.setActivationPolicy(.accessory)

        displayManager.onDisplayConfigurationChanged = { [weak self] in
            self?.dockWindowController?.updateLayoutAndVisibility(animated: false)
        }

        dockWindowController = DockWindowController(
            preferences: preferences,
            displayManager: displayManager,
            dockManager: dockManager,
            visibilityManager: visibilityManager,
            onOpenSettings: { [weak self] tab in
                self?.openSettings(tab: tab)
            }
        )

        syncStatusItemVisibility()
        observeMenuBarIconPreference()

        Log.general.info("DualDock launched successfully.")
    }

    func applicationWillTerminate(_ notification: Notification) {
        preferences.flush()
        dockWindowController?.teardown()
        visibilityManager.stopObserving()
        displayManager.stopObserving()
        dockManager.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(tab: .general)
        return true
    }

    // MARK: - Menu Bar Icon

    private func observeMenuBarIconPreference() {
        withObservationTracking {
            _ = preferences.showMenuBarIcon
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncStatusItemVisibility()
                self.observeMenuBarIconPreference()
            }
        }
    }

    private func syncStatusItemVisibility() {
        if preferences.showMenuBarIcon {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                if let button = item.button {
                    button.image = Self.makeMenuBarTemplateIcon()
                    button.image?.isTemplate = true
                    button.toolTip = "DualDock"
                }
                let menu = NSMenu(title: "DualDock")
                menu.delegate = self
                item.menu = menu
                statusItem = item
            }
        } else if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private static func makeMenuBarTemplateIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Primary laptop display (left/back)
            let primaryRect = NSRect(x: 1.5, y: 6.5, width: 9.0, height: 7.0)
            let primaryPath = NSBezierPath(roundedRect: primaryRect, xRadius: 1.4, yRadius: 1.4)
            primaryPath.lineWidth = 1.25
            primaryPath.stroke()

            let primaryDock = NSBezierPath(roundedRect: NSRect(x: 3.3, y: 7.6, width: 5.4, height: 1.4), xRadius: 0.7, yRadius: 0.7)
            primaryDock.fill()

            // Secondary external display (right/front)
            let secondaryRect = NSRect(x: 7.5, y: 3.5, width: 9.0, height: 7.0)
            NSColor.clear.setFill()
            let secondaryPath = NSBezierPath(roundedRect: secondaryRect, xRadius: 1.4, yRadius: 1.4)
            secondaryPath.lineWidth = 1.25
            secondaryPath.stroke()

            NSColor.black.setFill()
            let secondaryDock = NSBezierPath(roundedRect: NSRect(x: 9.3, y: 4.6, width: 5.4, height: 1.5), xRadius: 0.75, yRadius: 0.75)
            secondaryDock.fill()

            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - Dynamic Menu Construction

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggleTitle = preferences.isEnabled ? "Hide DualDock" : "Show DualDock"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(toggleDualDock), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        // Dock Mode submenu
        let modeItem = NSMenuItem(title: "Dock Mode", action: nil, keyEquivalent: "")
        let modeMenu = NSMenu(title: "Dock Mode")
        for mode in DockMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(selectDockMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (preferences.dockMode == mode) ? .on : .off
            modeMenu.addItem(item)
        }
        modeMenu.addItem(.separator())
        let customizeAppsItem = NSMenuItem(title: "Add / Manage Custom Apps…", action: #selector(openCustomAppsSettings), keyEquivalent: "")
        customizeAppsItem.target = self
        modeMenu.addItem(customizeAppsItem)
        modeItem.submenu = modeMenu
        menu.addItem(modeItem)

        // Dock Size & Magnification submenu
        let appearanceItem = NSMenuItem(title: "Dock Size & Magnification", action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu(title: "Dock Size & Magnification")

        let magToggle = NSMenuItem(
            title: "Magnification",
            action: #selector(toggleMagnification),
            keyEquivalent: ""
        )
        magToggle.target = self
        magToggle.state = preferences.magnificationEnabled ? .on : .off
        appearanceMenu.addItem(magToggle)
        appearanceMenu.addItem(.separator())

        for preset: (title: String, size: Double) in [
            ("Small (36 pt)", 36),
            ("Medium (52 pt)", 52),
            ("Large (68 pt)", 68),
            ("Extra Large (84 pt)", 84)
        ] {
            let sizeItem = NSMenuItem(title: preset.title, action: #selector(selectIconSizePreset(_:)), keyEquivalent: "")
            sizeItem.target = self
            sizeItem.representedObject = preset.size
            sizeItem.state = abs(preferences.iconSize - preset.size) < 3 ? .on : .off
            appearanceMenu.addItem(sizeItem)
        }
        appearanceMenu.addItem(.separator())
        let fineTuneItem = NSMenuItem(title: "Fine-Tune Size & Appearance…", action: #selector(openAppearanceSettings), keyEquivalent: "")
        fineTuneItem.target = self
        appearanceMenu.addItem(fineTuneItem)

        appearanceItem.submenu = appearanceMenu
        menu.addItem(appearanceItem)

        // Target Display submenu
        displayManager.refreshDisplays()
        let displayItem = NSMenuItem(title: "Target Display", action: nil, keyEquivalent: "")
        let displayMenu = NSMenu(title: "Target Display")

        let autoItem = NSMenuItem(
            title: "Automatic (External Display)",
            action: #selector(selectAutomaticExternalDisplay),
            keyEquivalent: ""
        )
        autoItem.target = self
        autoItem.state = preferences.autoSelectExternalDisplay ? .on : .off
        displayMenu.addItem(autoItem)
        displayMenu.addItem(.separator())

        for display in displayManager.connectedDisplays {
            let title = "\(display.name) (\(display.resolutionDescription)) — \(display.badgeText)"
            let entry = NSMenuItem(title: title, action: #selector(selectTargetDisplay(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = display.id
            let isSelected = !preferences.autoSelectExternalDisplay
                && preferences.preferredDisplayID == display.id
            let isActive = preferences.autoSelectExternalDisplay
                && displayManager.activeTargetDisplay?.id == display.id
            entry.state = (isSelected || isActive) ? .on : .off
            displayMenu.addItem(entry)
        }
        displayItem.submenu = displayMenu
        menu.addItem(displayItem)

        let refreshItem = NSMenuItem(
            title: "Refresh Native Dock",
            action: #selector(refreshNativeDock),
            keyEquivalent: "r"
        )
        refreshItem.target = self
        refreshItem.isEnabled = (preferences.dockMode == .mirror)
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsMenuAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let aboutItem = NSMenuItem(title: "About DualDock", action: #selector(openAboutMenuAction), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit DualDock", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc private func toggleDualDock() {
        preferences.isEnabled.toggle()
        dockWindowController?.updateLayoutAndVisibility(animated: true)
    }

    @objc private func selectDockMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let mode = DockMode(rawValue: raw) else { return }
        preferences.dockMode = mode
        if mode == .mirror {
            dockManager.refreshNativeDock()
        } else {
            dockManager.rebuildUnpinnedRunningItems()
        }
    }

    @objc private func selectAutomaticExternalDisplay() {
        preferences.autoSelectExternalDisplay = true
        dockWindowController?.updateLayoutAndVisibility(animated: false)
    }

    @objc private func selectTargetDisplay(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let display = displayManager.connectedDisplays.first(where: { $0.id == id }) else {
            return
        }
        displayManager.selectDisplay(display, preferences: preferences)
        dockWindowController?.updateLayoutAndVisibility(animated: false)
    }

    @objc private func refreshNativeDock() {
        dockManager.refreshNativeDock()
    }

    @objc private func openCustomAppsSettings() {
        preferences.dockMode = .custom
        openSettings(tab: .applications)
    }

    @objc private func toggleMagnification() {
        preferences.magnificationEnabled.toggle()
    }

    @objc private func selectIconSizePreset(_ sender: NSMenuItem) {
        guard let size = sender.representedObject as? Double else { return }
        preferences.iconSize = size
    }

    @objc private func openAppearanceSettings() {
        openSettings(tab: .appearance)
    }

    @objc private func openSettingsMenuAction() {
        openSettings(tab: .general)
    }

    @objc private func openAboutMenuAction() {
        openSettings(tab: .about)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Settings Window Management

    func dockLayoutChangedFromSettings() {
        dockWindowController?.updateLayoutAndVisibility(animated: false)
    }

    func openSettings(tab: SettingsTab = .general) {
        settingsCoordinator.selectedTab = tab

        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = SettingsView(
            coordinator: settingsCoordinator,
            preferences: preferences,
            displayManager: displayManager,
            dockManager: dockManager,
            visibilityManager: visibilityManager,
            onApplyLayout: { [weak self] in
                self?.dockWindowController?.updateLayoutAndVisibility(animated: false)
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 530),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "DualDock Settings"
        window.contentViewController = NSHostingController(rootView: rootView)
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self

        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if let closed = notification.object as? NSWindow, closed === settingsWindow {
            settingsWindow = nil
        }
    }
}
