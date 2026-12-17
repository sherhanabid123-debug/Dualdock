import AppKit
import Foundation

@MainActor
final class ApplicationManager {
    private let iconCache = NSCache<NSString, NSImage>()

    init() {
        iconCache.countLimit = 64
        iconCache.totalCostLimit = 8 * 1024 * 1024
    }

    // MARK: - Icon Retrieval

    func icon(for item: DockItem, targetPointSize: CGFloat = 96, cacheResult: Bool = true) -> NSImage {
        let key = "\(item.canonicalKey)@\(Int(targetPointSize))" as NSString
        if cacheResult, let cached = iconCache.object(forKey: key) {
            return cached
        }

        let resolvedPath = resolvedApplicationPath(for: item)
        let rawIcon: NSImage
        if let resolvedPath, FileManager.default.fileExists(atPath: resolvedPath) {
            rawIcon = NSWorkspace.shared.icon(forFile: resolvedPath)
        } else {
            rawIcon = NSWorkspace.shared.icon(for: .applicationBundle)
        }

        // Rasterize to a single crisp bitmap representation instead of retaining all 32 icns reps (up to 1024px).
        let pixelSide = Int(min(192, max(32, targetPointSize * 2)))
        let singleRep = Self.rasterizedIcon(rawIcon, pointSize: targetPointSize, pixelSide: pixelSide)

        if cacheResult {
            let cost = pixelSide * pixelSide * 4
            iconCache.setObject(singleRep, forKey: key, cost: cost)
        }
        return singleRep
    }

    private static func rasterizedIcon(_ source: NSImage, pointSize: CGFloat, pixelSide: Int) -> NSImage {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelSide,
            pixelsHigh: pixelSide,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            let fallback = (source.copy() as? NSImage) ?? source
            fallback.size = NSSize(width: pointSize, height: pointSize)
            return fallback
        }

        rep.size = NSSize(width: pointSize, height: pointSize)
        NSGraphicsContext.saveGraphicsState()
        if let context = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = context
            context.imageInterpolation = .high
            source.draw(
                in: NSRect(x: 0, y: 0, width: pointSize, height: pointSize),
                from: .zero,
                operation: .copy,
                fraction: 1.0
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        let result = NSImage(size: NSSize(width: pointSize, height: pointSize))
        result.addRepresentation(rep)
        return result
    }

    func clearIconCache() {
        iconCache.removeAllObjects()
    }

    // MARK: - Resolution

    func resolvedApplicationPath(for item: DockItem) -> String? {
        if FileManager.default.fileExists(atPath: item.path) {
            return item.path
        }
        if let bundleID = item.bundleIdentifier,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return url.path
        }
        return nil
    }

    func makeDockItem(fromAppURL url: URL) -> DockItem? {
        let standardized = url.standardizedFileURL
        guard standardized.pathExtension.lowercased() == "app",
              FileManager.default.fileExists(atPath: standardized.path) else {
            return nil
        }

        let bundle = Bundle(url: standardized)
        let bundleID = bundle?.bundleIdentifier
        let rawName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? FileManager.default.displayName(atPath: standardized.path)
        let displayName = rawName.hasSuffix(".app")
            ? String(rawName.dropLast(4))
            : rawName

        return DockItem(
            bundleIdentifier: bundleID,
            path: standardized.path,
            displayName: displayName,
            isPinned: true,
            isAvailable: true
        )
    }

    // MARK: - Launching & Activation

    func activateOrLaunch(_ item: DockItem, runningApp: NSRunningApplication?) {
        if let runningApp, !runningApp.isTerminated {
            if runningApp.isHidden {
                runningApp.unhide()
            }
            let activated = runningApp.activate(options: [.activateAllWindows])

            if let bundleURL = runningApp.bundleURL ?? resolvedURL(for: item) {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                config.createsNewApplicationInstance = false
                NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, error in
                    if let error {
                        Log.apps.debug("Reopen notice for \(item.displayName): \(error.localizedDescription)")
                    }
                }
            } else if !activated {
                Log.apps.warning("Could not activate running app \(item.displayName)")
            }
            return
        }

        guard let url = resolvedURL(for: item) else {
            Log.apps.error("Cannot launch missing application: \(item.displayName) at \(item.path)")
            return
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = false
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error {
                Log.apps.error("Failed to launch \(item.displayName): \(error.localizedDescription)")
            }
        }
    }

    func showInFinder(_ item: DockItem) {
        guard let url = resolvedURL(for: item) else {
            Log.apps.warning("Cannot reveal missing app in Finder: \(item.path)")
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func hide(_ runningApp: NSRunningApplication) {
        runningApp.hide()
    }

    func unhide(_ runningApp: NSRunningApplication) {
        runningApp.unhide()
        runningApp.activate(options: [.activateAllWindows])
    }

    func quit(_ runningApp: NSRunningApplication) {
        if !runningApp.terminate() {
            Log.apps.info("Application \(runningApp.localizedName ?? "unknown") declined terminate() or deferred")
        }
    }

    private func resolvedURL(for item: DockItem) -> URL? {
        if let path = resolvedApplicationPath(for: item) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    // MARK: - Installed Applications Discovery

    nonisolated static func discoverInstalledApplications() async -> [DockItem] {
        await Task.detached(priority: .userInitiated) {
            let fileManager = FileManager.default
            let searchRoots: [URL] = [
                URL(fileURLWithPath: "/Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
                fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true),
                URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app", isDirectory: false)
            ]

            var discovered: [DockItem] = []
            var seenKeys = Set<String>()

            func appendIfApp(_ url: URL) {
                guard url.pathExtension.lowercased() == "app" else { return }
                let resolved = url.resolvingSymlinksInPath()
                guard fileManager.fileExists(atPath: resolved.path) else { return }

                let bundle = Bundle(url: resolved) ?? Bundle(url: url)
                let bundleID = bundle?.bundleIdentifier
                let rawName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? fileManager.displayName(atPath: url.path)
                let displayName = rawName.hasSuffix(".app") ? String(rawName.dropLast(4)) : rawName

                let item = DockItem(
                    bundleIdentifier: bundleID,
                    path: url.path,
                    displayName: displayName,
                    isPinned: true,
                    isAvailable: true
                )
                if seenKeys.insert(item.canonicalKey).inserted {
                    discovered.append(item)
                }
            }

            for root in searchRoots {
                if root.pathExtension.lowercased() == "app" {
                    appendIfApp(root)
                    continue
                }
                guard let contents = try? fileManager.contentsOfDirectory(
                    at: root,
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for entry in contents {
                    if entry.pathExtension.lowercased() == "app" {
                        appendIfApp(entry)
                    } else if let isDir = try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory,
                              isDir == true {
                        // Inspect one subfolder level (e.g., /Applications/Setapp or Utilities).
                        if let nested = try? fileManager.contentsOfDirectory(
                            at: entry,
                            includingPropertiesForKeys: nil,
                            options: [.skipsHiddenFiles]
                        ) {
                            for nestedItem in nested where nestedItem.pathExtension.lowercased() == "app" {
                                appendIfApp(nestedItem)
                            }
                        }
                    }
                }
            }

            return discovered.sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        }.value
    }
}
