import AppKit
import Foundation

@MainActor
final class NativeDockReader {
    struct ReadResult: Sendable {
        let items: [DockItem]
        let modCount: Int?
        let sourceDescription: String
        let isReadable: Bool
    }

    var onNativeDockChanged: (@MainActor () -> Void)?

    private var fileDescriptor: Int32 = -1
    private var dispatchSource: DispatchSourceFileSystemObject?
    private var debounceTask: Task<Void, Never>?
    private var lastObservedModCount: Int?

    private static var dockPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.dock.plist", isDirectory: false)
    }

    deinit {
        dispatchSource?.cancel()
        debounceTask?.cancel()
    }

    // MARK: - Read-Only Native Dock Parsing

    func readNativeDockApps(includeFinderIfMissing: Bool = true) -> ReadResult {
        if let plist = Self.readDockPropertyList() {
            let modCount = plist["mod-count"] as? Int
            lastObservedModCount = modCount
            let rawApps = plist["persistent-apps"] as? [[String: Any]] ?? []
            let items = Self.parsePersistentApps(rawApps, includeFinderIfMissing: includeFinderIfMissing)
            return ReadResult(
                items: items,
                modCount: modCount,
                sourceDescription: "com.apple.dock.plist",
                isReadable: true
            )
        }

        if let suite = UserDefaults(suiteName: "com.apple.dock") {
            let modCount = suite.object(forKey: "mod-count") as? Int
            lastObservedModCount = modCount
            let rawApps = suite.array(forKey: "persistent-apps") as? [[String: Any]] ?? []
            let items = Self.parsePersistentApps(rawApps, includeFinderIfMissing: includeFinderIfMissing)
            return ReadResult(
                items: items,
                modCount: modCount,
                sourceDescription: "UserDefaults(com.apple.dock)",
                isReadable: true
            )
        }

        Log.nativeDock.warning("Native Dock preferences could not be read.")
        return ReadResult(
            items: includeFinderIfMissing ? Self.finderFallbackList() : [],
            modCount: nil,
            sourceDescription: "Unavailable",
            isReadable: false
        )
    }

    private static func readDockPropertyList() -> [String: Any]? {
        let url = dockPlistURL
        guard FileManager.default.isReadableFile(atPath: url.path),
              let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else {
            return nil
        }
        guard let plist = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        ) as? [String: Any] else {
            return nil
        }
        return plist
    }

    nonisolated static func parsePersistentApps(
        _ rawApps: [[String: Any]],
        includeFinderIfMissing: Bool = true,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) },
        bundleLookup: (String) -> URL? = { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
    ) -> [DockItem] {
        var items: [DockItem] = []
        var seenKeys = Set<String>()

        if includeFinderIfMissing {
            let finderURL = bundleLookup("com.apple.finder")
                ?? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
            if fileExists(finderURL.path) {
                let finder = DockItem(
                    bundleIdentifier: "com.apple.finder",
                    path: finderURL.path,
                    displayName: "Finder",
                    isPinned: true,
                    isAvailable: true
                )
                seenKeys.insert(finder.canonicalKey)
                items.append(finder)
            }
        }

        for entry in rawApps {
            let tileType = entry["tile-type"] as? String ?? "file-tile"
            guard tileType == "file-tile" else { continue }
            guard let tileData = entry["tile-data"] as? [String: Any] else { continue }

            let bundleID = tileData["bundle-identifier"] as? String
            let label = tileData["file-label"] as? String

            var resolvedURL: URL?

            // 1. Try _CFURLString from file-data.
            if let fileData = tileData["file-data"] as? [String: Any],
               let urlString = fileData["_CFURLString"] as? String,
               let parsedURL = URL(string: urlString) {
                let path = parsedURL.path
                if !path.isEmpty, fileExists(path) {
                    resolvedURL = URL(fileURLWithPath: path)
                }
            }

            // 2. Fallback: resolve bookmark data if app moved or _CFURLString is stale.
            if resolvedURL == nil, let bookmarkData = tileData["book"] as? Data {
                var isStale = false
                if let bookmarkedURL = try? URL(
                    resolvingBookmarkData: bookmarkData,
                    options: [.withoutUI, .withoutMounting],
                    relativeTo: nil,
                    bookmarkDataIsStale: &isStale
                ), fileExists(bookmarkedURL.path) {
                    resolvedURL = bookmarkedURL
                }
            }

            // 3. Fallback: resolve by bundle identifier via LaunchServices.
            if resolvedURL == nil, let bundleID, let appURL = bundleLookup(bundleID), fileExists(appURL.path) {
                resolvedURL = appURL
            }

            guard let finalURL = resolvedURL else {
                Log.nativeDock.debug("Skipping missing native Dock entry: \(label ?? bundleID ?? "unknown")")
                continue
            }

            // Only include application bundles in the Dock item list.
            if finalURL.pathExtension.lowercased() != "app" {
                continue
            }

            let resolvedName: String
            if let label, !label.isEmpty {
                resolvedName = label
            } else {
                let bundle = Bundle(url: finalURL)
                let raw = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? finalURL.deletingPathExtension().lastPathComponent
                resolvedName = raw
            }

            let effectiveBundleID = bundleID ?? Bundle(url: finalURL)?.bundleIdentifier
            let item = DockItem(
                bundleIdentifier: effectiveBundleID,
                path: finalURL.path,
                displayName: resolvedName,
                isPinned: true,
                isAvailable: true
            )

            if seenKeys.insert(item.canonicalKey).inserted {
                items.append(item)
            }
        }

        return items
    }

    private static func finderFallbackList() -> [DockItem] {
        let path = "/System/Library/CoreServices/Finder.app"
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        return [
            DockItem(
                bundleIdentifier: "com.apple.finder",
                path: path,
                displayName: "Finder",
                isPinned: true,
                isAvailable: true
            )
        ]
    }

    // MARK: - Passive File System Observation (Zero Polling)

    func startObserving() {
        stopObserving()
        attachFileMonitor()
    }

    func stopObserving() {
        debounceTask?.cancel()
        debounceTask = nil
        dispatchSource?.cancel()
        dispatchSource = nil
        fileDescriptor = -1
    }

    private func attachFileMonitor() {
        let path = Self.dockPlistURL.path
        let fd = open(path, O_EVTONLY)
        guard fd != -1 else {
            Log.nativeDock.debug("com.apple.dock.plist not openable for vnode watch; manual refresh remains available.")
            return
        }
        fileDescriptor = fd

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .attrib],
            queue: .main
        )

        source.setEventHandler { [weak self] in
            guard let self else { return }
            let flags = source.data
            let needsReattach = flags.contains(.delete) || flags.contains(.rename)
            if needsReattach {
                // cfprefsd writes atomically by replacing the plist via rename; re-attach after debounce.
                self.dispatchSource?.cancel()
                self.dispatchSource = nil
                self.fileDescriptor = -1
            }
            self.scheduleChangeNotification(reattach: needsReattach)
        }

        source.setCancelHandler {
            close(fd)
        }

        dispatchSource = source
        source.resume()
    }

    private func scheduleChangeNotification(reattach: Bool) {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }

            if reattach && self.dispatchSource == nil {
                self.attachFileMonitor()
            }

            if let plist = Self.readDockPropertyList() {
                let newModCount = plist["mod-count"] as? Int
                if newModCount != nil && newModCount == self.lastObservedModCount {
                    return
                }
                self.lastObservedModCount = newModCount
            }

            self.onNativeDockChanged?()
        }
    }
}
