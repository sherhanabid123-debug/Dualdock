import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class DockManager {
    let preferences: PreferencesManager
    let applicationManager: ApplicationManager
    let nativeDockReader: NativeDockReader
    let runningAppsObserver: RunningAppsObserver

    private(set) var mirroredPinnedItems: [DockItem] = []
    private(set) var unpinnedRunningItems: [DockItem] = []
    private(set) var nativeDockReadable: Bool = true
    private(set) var nativeDockSource: String = "com.apple.dock.plist"
    private(set) var lastRefreshDate: Date?

    var pinnedItems: [DockItem] {
        switch preferences.dockMode {
        case .mirror:
            return mirroredPinnedItems
        case .custom:
            return preferences.customItems
        }
    }

    private(set) var isDormant: Bool = false

    init(
        preferences: PreferencesManager,
        applicationManager: ApplicationManager,
        nativeDockReader: NativeDockReader,
        runningAppsObserver: RunningAppsObserver
    ) {
        self.preferences = preferences
        self.applicationManager = applicationManager
        self.nativeDockReader = nativeDockReader
        self.runningAppsObserver = runningAppsObserver

        self.nativeDockReader.onNativeDockChanged = { [weak self] in
            self?.refreshNativeDock()
        }
        self.runningAppsObserver.onRunningAppsChanged = { [weak self] in
            self?.rebuildUnpinnedRunningItems()
        }

        syncObserversForCurrentMode()
        rebuildUnpinnedRunningItems()
    }

    func enterDormantMode() {
        guard !isDormant else { return }
        isDormant = true
        nativeDockReader.stopObserving()
        runningAppsObserver.stopObserving(clearState: true)
        if !mirroredPinnedItems.isEmpty {
            mirroredPinnedItems = []
        }
        if !unpinnedRunningItems.isEmpty {
            unpinnedRunningItems = []
        }
        applicationManager.clearIconCache()
        Log.dock.info("DualDock entered dormant standby mode.")
    }

    func resumeActiveMode() {
        let wasDormant = isDormant
        isDormant = false
        syncObserversForCurrentMode()
        rebuildUnpinnedRunningItems()
        if wasDormant {
            Log.dock.info("DualDock resumed active mode.")
        }
    }

    func syncObserversForCurrentMode() {
        guard !isDormant else { return }

        if preferences.dockMode == .mirror {
            if mirroredPinnedItems.isEmpty {
                refreshNativeDock()
            }
            nativeDockReader.startObserving()
        } else {
            nativeDockReader.stopObserving()
            if !mirroredPinnedItems.isEmpty {
                mirroredPinnedItems = []
            }
        }

        if preferences.showRunningApplications || preferences.showRunningIndicators {
            runningAppsObserver.startObserving()
        } else {
            runningAppsObserver.stopObserving(clearState: true)
        }
    }

    func shutdown() {
        nativeDockReader.stopObserving()
        runningAppsObserver.stopObserving(clearState: true)
        applicationManager.clearIconCache()
    }

    // MARK: - Native Dock Mirror

    func refreshNativeDock() {
        let result = nativeDockReader.readNativeDockApps(includeFinderIfMissing: true)
        if mirroredPinnedItems != result.items {
            mirroredPinnedItems = result.items
        }
        nativeDockReadable = result.isReadable
        nativeDockSource = result.sourceDescription
        lastRefreshDate = Date()
        rebuildUnpinnedRunningItems()
    }

    // MARK: - Running Apps Merging (Deduplicated)

    func rebuildUnpinnedRunningItems() {
        guard preferences.showRunningApplications else {
            if !unpinnedRunningItems.isEmpty {
                unpinnedRunningItems = []
            }
            return
        }

        let pinnedKeys = Set(pinnedItems.map(\.canonicalKey))
        var seen = pinnedKeys
        var extras: [DockItem] = []

        for app in runningAppsObserver.runningRegularApps {
            guard let bundleURL = app.bundleURL else { continue }
            let name = app.localizedName ?? bundleURL.deletingPathExtension().lastPathComponent
            let item = DockItem(
                bundleIdentifier: app.bundleIdentifier,
                path: bundleURL.path,
                displayName: name,
                isPinned: false,
                isAvailable: true
            )
            if seen.insert(item.canonicalKey).inserted {
                extras.append(item)
            }
        }

        if unpinnedRunningItems != extras {
            unpinnedRunningItems = extras
        }
    }

    // MARK: - Running State Lookup

    func isRunning(_ item: DockItem) -> Bool {
        runningAppsObserver.isRunning(item)
    }

    func runningApp(for item: DockItem) -> NSRunningApplication? {
        runningAppsObserver.runningApplication(for: item)
    }

    // MARK: - Item Actions

    func handlePrimaryClick(on item: DockItem) {
        let running = runningAppsObserver.runningApplication(for: item)
        applicationManager.activateOrLaunch(item, runningApp: running)
    }

    func showInFinder(_ item: DockItem) {
        applicationManager.showInFinder(item)
    }

    func hideApp(_ item: DockItem) {
        guard let running = runningAppsObserver.runningApplication(for: item) else { return }
        applicationManager.hide(running)
    }

    func unhideApp(_ item: DockItem) {
        guard let running = runningAppsObserver.runningApplication(for: item) else { return }
        applicationManager.unhide(running)
    }

    func quitApp(_ item: DockItem) {
        guard let running = runningAppsObserver.runningApplication(for: item) else { return }
        applicationManager.quit(running)
    }

    // MARK: - Custom Dock Mutations (Never modifies native Dock)

    @discardableResult
    func addCustomApplication(from url: URL, at insertionIndex: Int? = nil) -> Bool {
        guard let newItem = applicationManager.makeDockItem(fromAppURL: url) else {
            return false
        }
        return addCustomItem(newItem, at: insertionIndex)
    }

    @discardableResult
    func addCustomItem(_ item: DockItem, at insertionIndex: Int? = nil) -> Bool {
        var pinnedCopy = item
        pinnedCopy.isPinned = true

        let exists = preferences.customItems.contains { $0.canonicalKey == pinnedCopy.canonicalKey }
        guard !exists else {
            return false
        }

        var updated = preferences.customItems
        if let insertionIndex, insertionIndex >= 0, insertionIndex <= updated.count {
            updated.insert(pinnedCopy, at: insertionIndex)
        } else {
            updated.append(pinnedCopy)
        }
        preferences.customItems = updated
        rebuildUnpinnedRunningItems()
        return true
    }

    func pinRunningAppToCustomDock(_ item: DockItem) {
        if preferences.dockMode != .custom {
            preferences.dockMode = .custom
        }
        _ = addCustomItem(item)
    }

    func removeCustomItem(_ item: DockItem) {
        guard preferences.dockMode == .custom else { return }
        preferences.customItems.removeAll { $0.id == item.id || $0.canonicalKey == item.canonicalKey }
        rebuildUnpinnedRunningItems()
    }

    func moveCustomItem(from sourceIndex: Int, to destinationIndex: Int) {
        var updated = preferences.customItems
        guard sourceIndex >= 0, sourceIndex < updated.count,
              destinationIndex >= 0, destinationIndex <= updated.count else {
            return
        }
        let moved = updated.remove(at: sourceIndex)
        let target = destinationIndex > sourceIndex ? destinationIndex - 1 : destinationIndex
        updated.insert(moved, at: max(0, min(target, updated.count)))
        preferences.customItems = updated
    }

    func moveCustomItems(fromOffsets source: IndexSet, toOffset destination: Int) {
        var updated = preferences.customItems
        let moving = source.sorted().map { updated[$0] }
        for index in source.sorted(by: >) {
            updated.remove(at: index)
        }
        let adjustedDest = destination - source.filter { $0 < destination }.count
        let clampedDest = max(0, min(adjustedDest, updated.count))
        updated.insert(contentsOf: moving, at: clampedDest)
        preferences.customItems = updated
    }

    func restoreDefaultCustomConfiguration() {
        preferences.restoreDefaultCustomItems()
        rebuildUnpinnedRunningItems()
    }

    func copyNativeDockToCustom() {
        refreshNativeDock()
        preferences.customItems = mirroredPinnedItems.map { item in
            var copy = item
            copy.isPinned = true
            return copy
        }
        preferences.dockMode = .custom
        rebuildUnpinnedRunningItems()
    }
}
