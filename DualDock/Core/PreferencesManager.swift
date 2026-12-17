import AppKit
import Foundation
import Observation
import ServiceManagement

@MainActor
@Observable
final class PreferencesManager {
    private enum Keys {
        static let isEnabled = "dualdock.isEnabled"
        static let showMenuBarIcon = "dualdock.showMenuBarIcon"
        static let showRunningApplications = "dualdock.showRunningApplications"
        static let hideDuringFullscreen = "dualdock.hideDuringFullscreen"

        static let autoSelectExternalDisplay = "dualdock.autoSelectExternalDisplay"
        static let preferredDisplayID = "dualdock.preferredDisplayID"
        static let preferredDisplayName = "dualdock.preferredDisplayName"
        static let dockPosition = "dualdock.dockPosition"
        static let dockAlignment = "dualdock.dockAlignment"
        static let hideWhenDisconnected = "dualdock.hideWhenDisconnected"
        static let fallbackToPrimaryDisplay = "dualdock.fallbackToPrimaryDisplay"

        static let iconSize = "dualdock.iconSize"
        static let iconSpacing = "dualdock.iconSpacing"
        static let magnificationEnabled = "dualdock.magnificationEnabled"
        static let magnificationIntensity = "dualdock.magnificationIntensity"
        static let backgroundStyle = "dualdock.backgroundStyle"
        static let backgroundOpacity = "dualdock.backgroundOpacity"
        static let screenEdgeMargin = "dualdock.screenEdgeMargin"
        static let showRunningIndicators = "dualdock.showRunningIndicators"
        static let showHoverLabels = "dualdock.showHoverLabels"

        static let autoHideEnabled = "dualdock.autoHideEnabled"
        static let autoHideDelay = "dualdock.autoHideDelay"
        static let revealDelay = "dualdock.revealDelay"
        static let animationsEnabled = "dualdock.animationsEnabled"
        static let respectReduceMotion = "dualdock.respectReduceMotion"
        static let respectReduceTransparency = "dualdock.respectReduceTransparency"

        static let dockMode = "dualdock.dockMode"
        static let customItemsData = "dualdock.customItemsData"
    }

    private let defaults: UserDefaults
    private let customItemsBackupURL: URL?
    private var isLoading = false

    // MARK: - General

    var isEnabled: Bool {
        didSet { persist(isEnabled, forKey: Keys.isEnabled) }
    }

    var showMenuBarIcon: Bool {
        didSet { persist(showMenuBarIcon, forKey: Keys.showMenuBarIcon) }
    }

    var showRunningApplications: Bool {
        didSet { persist(showRunningApplications, forKey: Keys.showRunningApplications) }
    }

    var hideDuringFullscreen: Bool {
        didSet { persist(hideDuringFullscreen, forKey: Keys.hideDuringFullscreen) }
    }

    var launchAtLogin: Bool = false

    // MARK: - Display

    var autoSelectExternalDisplay: Bool {
        didSet { persist(autoSelectExternalDisplay, forKey: Keys.autoSelectExternalDisplay) }
    }

    var preferredDisplayID: String? {
        didSet {
            guard !isLoading else { return }
            if let preferredDisplayID {
                defaults.set(preferredDisplayID, forKey: Keys.preferredDisplayID)
            } else {
                defaults.removeObject(forKey: Keys.preferredDisplayID)
            }
        }
    }

    var preferredDisplayName: String? {
        didSet {
            guard !isLoading else { return }
            if let preferredDisplayName {
                defaults.set(preferredDisplayName, forKey: Keys.preferredDisplayName)
            } else {
                defaults.removeObject(forKey: Keys.preferredDisplayName)
            }
        }
    }

    var dockPosition: DockPosition {
        didSet { persist(dockPosition.rawValue, forKey: Keys.dockPosition) }
    }

    var dockAlignment: DockAlignment {
        didSet { persist(dockAlignment.rawValue, forKey: Keys.dockAlignment) }
    }

    var hideWhenDisconnected: Bool {
        didSet { persist(hideWhenDisconnected, forKey: Keys.hideWhenDisconnected) }
    }

    var fallbackToPrimaryDisplay: Bool {
        didSet { persist(fallbackToPrimaryDisplay, forKey: Keys.fallbackToPrimaryDisplay) }
    }

    // MARK: - Appearance

    var iconSize: Double {
        didSet {
            let clamped = min(max(iconSize, 24), 96)
            if clamped != iconSize {
                iconSize = clamped
                return
            }
            persist(iconSize, forKey: Keys.iconSize)
        }
    }

    var iconSpacing: Double {
        didSet {
            let clamped = min(max(iconSpacing, 2), 16)
            if clamped != iconSpacing {
                iconSpacing = clamped
                return
            }
            persist(iconSpacing, forKey: Keys.iconSpacing)
        }
    }

    var magnificationEnabled: Bool {
        didSet { persist(magnificationEnabled, forKey: Keys.magnificationEnabled) }
    }

    var magnificationIntensity: Double {
        didSet {
            let clamped = min(max(magnificationIntensity, 0.10), 1.0)
            if clamped != magnificationIntensity {
                magnificationIntensity = clamped
                return
            }
            persist(magnificationIntensity, forKey: Keys.magnificationIntensity)
        }
    }

    var backgroundStyle: DockBackgroundStyle {
        didSet { persist(backgroundStyle.rawValue, forKey: Keys.backgroundStyle) }
    }

    var backgroundOpacity: Double {
        didSet {
            let clamped = min(max(backgroundOpacity, 0.25), 1.0)
            if clamped != backgroundOpacity {
                backgroundOpacity = clamped
                return
            }
            persist(backgroundOpacity, forKey: Keys.backgroundOpacity)
        }
    }

    var screenEdgeMargin: Double {
        didSet {
            let clamped = min(max(screenEdgeMargin, 0), 24)
            if clamped != screenEdgeMargin {
                screenEdgeMargin = clamped
                return
            }
            persist(screenEdgeMargin, forKey: Keys.screenEdgeMargin)
        }
    }

    var showRunningIndicators: Bool {
        didSet { persist(showRunningIndicators, forKey: Keys.showRunningIndicators) }
    }

    var showHoverLabels: Bool {
        didSet { persist(showHoverLabels, forKey: Keys.showHoverLabels) }
    }

    // MARK: - Behaviour

    var autoHideEnabled: Bool {
        didSet { persist(autoHideEnabled, forKey: Keys.autoHideEnabled) }
    }

    var autoHideDelay: Double {
        didSet {
            let clamped = min(max(autoHideDelay, 0.1), 2.5)
            if clamped != autoHideDelay {
                autoHideDelay = clamped
                return
            }
            persist(autoHideDelay, forKey: Keys.autoHideDelay)
        }
    }

    var revealDelay: Double {
        didSet {
            let clamped = min(max(revealDelay, 0.0), 1.0)
            if clamped != revealDelay {
                revealDelay = clamped
                return
            }
            persist(revealDelay, forKey: Keys.revealDelay)
        }
    }

    var animationsEnabled: Bool {
        didSet { persist(animationsEnabled, forKey: Keys.animationsEnabled) }
    }

    var respectReduceMotion: Bool {
        didSet { persist(respectReduceMotion, forKey: Keys.respectReduceMotion) }
    }

    var respectReduceTransparency: Bool {
        didSet { persist(respectReduceTransparency, forKey: Keys.respectReduceTransparency) }
    }

    // MARK: - Applications

    var dockMode: DockMode {
        didSet { persist(dockMode.rawValue, forKey: Keys.dockMode) }
    }

    var customItems: [DockItem] {
        didSet { persistCustomItems() }
    }

    // MARK: - Init

    init(defaults: UserDefaults = .standard, customItemsBackupURL: URL? = nil) {
        self.defaults = defaults
        self.customItemsBackupURL = customItemsBackupURL
            ?? (defaults === UserDefaults.standard ? Self.defaultBackupURL : nil)
        self.isLoading = true

        self.isEnabled = defaults.object(forKey: Keys.isEnabled) as? Bool ?? true
        self.showMenuBarIcon = defaults.object(forKey: Keys.showMenuBarIcon) as? Bool ?? true
        self.showRunningApplications = defaults.object(forKey: Keys.showRunningApplications) as? Bool ?? true
        self.hideDuringFullscreen = defaults.object(forKey: Keys.hideDuringFullscreen) as? Bool ?? true

        self.autoSelectExternalDisplay = defaults.object(forKey: Keys.autoSelectExternalDisplay) as? Bool ?? true
        self.preferredDisplayID = defaults.string(forKey: Keys.preferredDisplayID)
        self.preferredDisplayName = defaults.string(forKey: Keys.preferredDisplayName)
        self.dockPosition = DockPosition(rawValue: defaults.string(forKey: Keys.dockPosition) ?? "") ?? .bottom
        self.dockAlignment = DockAlignment(rawValue: defaults.string(forKey: Keys.dockAlignment) ?? "") ?? .center
        self.hideWhenDisconnected = defaults.object(forKey: Keys.hideWhenDisconnected) as? Bool ?? true
        self.fallbackToPrimaryDisplay = defaults.object(forKey: Keys.fallbackToPrimaryDisplay) as? Bool ?? false

        self.iconSize = defaults.object(forKey: Keys.iconSize) as? Double ?? 52.0
        self.iconSpacing = defaults.object(forKey: Keys.iconSpacing) as? Double ?? 6.0
        self.magnificationEnabled = defaults.object(forKey: Keys.magnificationEnabled) as? Bool ?? true
        self.magnificationIntensity = defaults.object(forKey: Keys.magnificationIntensity) as? Double ?? 0.45
        self.backgroundStyle = DockBackgroundStyle(rawValue: defaults.string(forKey: Keys.backgroundStyle) ?? "") ?? .systemGlass
        self.backgroundOpacity = defaults.object(forKey: Keys.backgroundOpacity) as? Double ?? 0.88
        self.screenEdgeMargin = defaults.object(forKey: Keys.screenEdgeMargin) as? Double ?? 6.0
        self.showRunningIndicators = defaults.object(forKey: Keys.showRunningIndicators) as? Bool ?? true
        self.showHoverLabels = defaults.object(forKey: Keys.showHoverLabels) as? Bool ?? true

        self.autoHideEnabled = defaults.object(forKey: Keys.autoHideEnabled) as? Bool ?? false
        self.autoHideDelay = defaults.object(forKey: Keys.autoHideDelay) as? Double ?? 0.5
        self.revealDelay = defaults.object(forKey: Keys.revealDelay) as? Double ?? 0.15
        self.animationsEnabled = defaults.object(forKey: Keys.animationsEnabled) as? Bool ?? true
        self.respectReduceMotion = defaults.object(forKey: Keys.respectReduceMotion) as? Bool ?? true
        self.respectReduceTransparency = defaults.object(forKey: Keys.respectReduceTransparency) as? Bool ?? true

        self.dockMode = DockMode(rawValue: defaults.string(forKey: Keys.dockMode) ?? "") ?? .mirror

        if let loaded = Self.loadPersistedCustomItems(defaults: defaults, backupURL: customItemsBackupURL) {
            self.customItems = loaded
        } else {
            self.customItems = Self.makeDefaultCustomItems()
        }

        self.isLoading = false
        // Seed backup file if UserDefaults already holds custom items.
        if defaults.data(forKey: Keys.customItemsData) != nil {
            writeBackupFile(for: customItems)
        }
        refreshLaunchAtLoginStatus()
    }

    // MARK: - Effective Accessibility State

    var effectiveAnimationsEnabled: Bool {
        if !animationsEnabled { return false }
        if respectReduceMotion && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return false
        }
        return true
    }

    var effectiveMagnificationEnabled: Bool {
        if !magnificationEnabled { return false }
        if respectReduceMotion && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return false
        }
        return true
    }

    var effectiveReduceTransparency: Bool {
        respectReduceTransparency && NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    }

    // MARK: - Custom Items Management

    func restoreDefaultCustomItems() {
        customItems = Self.makeDefaultCustomItems()
    }

    static func makeDefaultCustomItems() -> [DockItem] {
        let candidates: [(bundleID: String, fallbackPath: String, fallbackName: String)] = [
            ("com.apple.finder", "/System/Library/CoreServices/Finder.app", "Finder"),
            ("com.apple.Safari", "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app", "Safari"),
            ("com.apple.dt.Xcode", "/Applications/Xcode.app", "Xcode"),
            ("com.microsoft.VSCode", "/Applications/Visual Studio Code.app", "Visual Studio Code"),
            ("com.apple.Terminal", "/System/Applications/Utilities/Terminal.app", "Terminal"),
            ("com.apple.systempreferences", "/System/Applications/System Settings.app", "System Settings")
        ]

        var items: [DockItem] = []
        var seen = Set<String>()

        for candidate in candidates {
            let resolvedURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: candidate.bundleID)
                ?? (FileManager.default.fileExists(atPath: candidate.fallbackPath)
                    ? URL(fileURLWithPath: candidate.fallbackPath)
                    : nil)

            guard let url = resolvedURL else { continue }
            let bundle = Bundle(url: url)
            let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? FileManager.default.displayName(atPath: url.path)
            let item = DockItem(
                bundleIdentifier: bundle?.bundleIdentifier ?? candidate.bundleID,
                path: url.path,
                displayName: name.replacingOccurrences(of: ".app", with: ""),
                isPinned: true,
                isAvailable: true
            )
            if seen.insert(item.canonicalKey).inserted {
                items.append(item)
            }
        }
        return items
    }

    // MARK: - Launch at Login

    func refreshLaunchAtLoginStatus() {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            launchAtLogin = false
            return
        }
        launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    @discardableResult
    func setLaunchAtLogin(_ enabled: Bool) -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            Log.general.info("Skipping SMAppService registration outside .app bundle")
            return false
        }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
            return true
        } catch {
            Log.general.error("Failed to update Launch at Login state: \(error.localizedDescription)")
            refreshLaunchAtLoginStatus()
            return false
        }
    }

    // MARK: - Persistence Helpers

    private static var defaultBackupURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("DualDock", isDirectory: true)
            .appendingPathComponent("custom-dock.json", isDirectory: false)
    }

    private static func loadPersistedCustomItems(defaults: UserDefaults, backupURL: URL?) -> [DockItem]? {
        let decoder = JSONDecoder()
        if let data = defaults.data(forKey: Keys.customItemsData) {
            if let decoded = try? decoder.decode([DockItem].self, from: data) {
                return decoded
            }
            Log.general.error("Failed to decode UserDefaults custom Dock items; checking backup file.")
        }

        if let backupURL,
           FileManager.default.fileExists(atPath: backupURL.path),
           let backupData = try? Data(contentsOf: backupURL),
           let decoded = try? decoder.decode([DockItem].self, from: backupData) {
            defaults.set(backupData, forKey: Keys.customItemsData)
            return decoded
        }

        return nil
    }

    func flush() {
        defaults.synchronize()
        writeBackupFile(for: customItems)
    }

    private func persist(_ value: Any, forKey key: String) {
        guard !isLoading else { return }
        defaults.set(value, forKey: key)
        if key == Keys.dockMode {
            defaults.synchronize()
        }
    }

    private func persistCustomItems() {
        guard !isLoading else { return }
        do {
            let data = try JSONEncoder().encode(customItems)
            defaults.set(data, forKey: Keys.customItemsData)
            defaults.synchronize()
            writeBackupFile(for: customItems, encodedData: data)
        } catch {
            Log.general.error("Failed to encode custom Dock items: \(error.localizedDescription)")
        }
    }

    private func writeBackupFile(for items: [DockItem], encodedData: Data? = nil) {
        guard let backupURL = customItemsBackupURL else { return }
        do {
            let data = try encodedData ?? JSONEncoder().encode(items)
            let dir = backupURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: backupURL, options: [.atomic])
        } catch {
            Log.general.error("Failed to write custom Dock backup file: \(error.localizedDescription)")
        }
    }
}
