import XCTest
@testable import DualDock

final class DualDockTests: XCTestCase {
    // MARK: - NativeDockReader Tests

    func testParsePersistentAppsFiltersSpacersAndResolvesValidEntries() {
        let rawApps: [[String: Any]] = [
            [
                "tile-type": "file-tile",
                "tile-data": [
                    "bundle-identifier": "com.apple.Safari",
                    "file-label": "Safari",
                    "file-data": [
                        "_CFURLString": "file:///System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/",
                        "_CFURLStringType": 15
                    ]
                ]
            ],
            [
                "tile-type": "spacer-tile",
                "tile-data": [:]
            ],
            [
                "tile-type": "file-tile",
                "tile-data": [
                    "bundle-identifier": "com.example.DeletedApp",
                    "file-label": "DeletedApp",
                    "file-data": [
                        "_CFURLString": "file:///Applications/DeletedApp.app/",
                        "_CFURLStringType": 15
                    ]
                ]
            ],
            [
                "tile-type": "file-tile",
                "tile-data": [
                    "bundle-identifier": "com.apple.Terminal",
                    "file-label": "Terminal",
                    "file-data": [
                        "_CFURLString": "file:///System/Applications/Utilities/Terminal.app/",
                        "_CFURLStringType": 15
                    ]
                ]
            ]
        ]

        let existingPaths: Set<String> = [
            "/System/Library/CoreServices/Finder.app",
            "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app",
            "/System/Applications/Utilities/Terminal.app"
        ]

        let parsed = NativeDockReader.parsePersistentApps(
            rawApps,
            includeFinderIfMissing: true,
            fileExists: { existingPaths.contains($0) },
            bundleLookup: { _ in nil }
        )

        XCTAssertEqual(parsed.count, 3)
        XCTAssertEqual(parsed.map(\.displayName), ["Finder", "Safari", "Terminal"])
        XCTAssertEqual(parsed.map(\.bundleIdentifier), ["com.apple.finder", "com.apple.Safari", "com.apple.Terminal"])
    }

    func testParsePersistentAppsFallsBackToBundleLookupWhenPathMoved() {
        let rawApps: [[String: Any]] = [
            [
                "tile-type": "file-tile",
                "tile-data": [
                    "bundle-identifier": "com.microsoft.VSCode",
                    "file-label": "Visual Studio Code",
                    "file-data": [
                        "_CFURLString": "file:///OldFolder/Visual%20Studio%20Code.app/",
                        "_CFURLStringType": 15
                    ]
                ]
            ]
        ]

        let relocatedPath = "/Applications/Visual Studio Code.app"
        let parsed = NativeDockReader.parsePersistentApps(
            rawApps,
            includeFinderIfMissing: false,
            fileExists: { $0 == relocatedPath },
            bundleLookup: { bundleID in
                bundleID == "com.microsoft.VSCode" ? URL(fileURLWithPath: relocatedPath) : nil
            }
        )

        XCTAssertEqual(parsed.count, 1)
        XCTAssertEqual(parsed.first?.path, relocatedPath)
        XCTAssertEqual(parsed.first?.displayName, "Visual Studio Code")
    }

    // MARK: - Display Geometry Tests (including negative coordinates)

    func testBottomCenteredDockOnNegativeLeftExternalMonitor() {
        let screenFrame = CGRect(x: -1920, y: 452, width: 1920, height: 1080)
        let visibleFrame = CGRect(x: -1920, y: 452, width: 1920, height: 1050)
        let pillSize = CGSize(width: 400, height: 70)

        let geometry = DisplayManager.calculateDockGeometry(
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            pillSize: pillSize,
            position: .bottom,
            alignment: .center,
            edgeMargin: 6,
            headroomPadding: 84,
            sidePadding: 96
        )

        XCTAssertEqual(geometry.windowFrame.minY, 452)
        XCTAssertEqual(geometry.windowFrame.midX, -960, accuracy: 1.0)
        XCTAssertEqual(geometry.windowFrame.height, 70 + 6 + 84)
        XCTAssertEqual(geometry.pillFrameInWindow.minY, 6)
    }

    func testLeftAndRightDockGeometryRespectsMenuBarVisibleFrame() {
        let screenFrame = CGRect(x: 1470, y: 0, width: 2560, height: 1440)
        let visibleFrame = CGRect(x: 1470, y: 0, width: 2560, height: 1410)
        let pillSize = CGSize(width: 72, height: 360)

        let leftGeo = DisplayManager.calculateDockGeometry(
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            pillSize: pillSize,
            position: .left,
            alignment: .start,
            edgeMargin: 8,
            headroomPadding: 84,
            sidePadding: 96
        )
        XCTAssertEqual(leftGeo.windowFrame.minX, 1470)
        XCTAssertEqual(leftGeo.windowFrame.maxY, 1410)

        let rightGeo = DisplayManager.calculateDockGeometry(
            screenFrame: screenFrame,
            visibleFrame: visibleFrame,
            pillSize: pillSize,
            position: .right,
            alignment: .end,
            edgeMargin: 8,
            headroomPadding: 84,
            sidePadding: 96
        )
        XCTAssertEqual(rightGeo.windowFrame.maxX, 1470 + 2560)
        XCTAssertEqual(rightGeo.windowFrame.minY, 0)
    }

    func testCocoaToCGWindowRectConversionMatchesMultiDisplayLayout() {
        let dellCocoa = CGRect(x: -1920, y: 452, width: 1920, height: 1080)
        let cgRect = DisplayManager.cocoaToCGWindowRect(dellCocoa, primaryScreenHeight: 956)
        XCTAssertEqual(cgRect.origin.x, -1920)
        XCTAssertEqual(cgRect.origin.y, -576)
        XCTAssertEqual(cgRect.width, 1920)
        XCTAssertEqual(cgRect.height, 1080)
    }

    // MARK: - Magnification Tests

    func testMagnificationPeakAndFalloff() {
        let scales = MagnificationCalculator.scales(
            itemCount: 7,
            hoveredPosition: 3.5 * 58.0, // Center of item index 3
            baseStride: 58.0,
            intensity: 0.6,
            isEnabled: true
        )

        XCTAssertEqual(scales.count, 7)
        XCTAssertEqual(scales[3], 1.0 + 0.6 * 1.0, accuracy: 0.001)
        XCTAssertGreaterThan(scales[2], 1.0)
        XCTAssertEqual(scales[2], scales[4], accuracy: 0.001)
        XCTAssertEqual(scales[0], 1.0, accuracy: 0.001)
        XCTAssertEqual(scales[6], 1.0, accuracy: 0.001)
    }

    func testEffectiveIconSizeScalesDownToFitDisplayWidth() {
        let fitted = DockLayoutMetrics.effectiveIconSize(
            requestedIconSize: 84,
            pinnedCount: 28,
            unpinnedCount: 2,
            iconSpacing: 8,
            edgeMargin: 6,
            maxScreenSpan: 1920
        )
        XCTAssertLessThan(fitted, 84)
        XCTAssertGreaterThanOrEqual(fitted, 20)
    }

    func testMagnificationDisabledReturnsUnitScales() {
        let scales = MagnificationCalculator.scales(
            itemCount: 4,
            hoveredPosition: 80,
            baseStride: 58,
            intensity: 0.8,
            isEnabled: false
        )
        XCTAssertEqual(scales, [1.0, 1.0, 1.0, 1.0])
    }

    // MARK: - Preferences & DockManager Persistence Tests

    @MainActor
    func testPreferencesPersistenceAndCorruptedCustomDataRecovery() throws {
        let suiteName = "com.dualdock.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(Data("not-valid-json".utf8), forKey: "dualdock.customItemsData")
        let prefs = PreferencesManager(defaults: defaults)
        XCTAssertFalse(prefs.customItems.isEmpty, "Corrupted JSON should recover gracefully to defaults")

        prefs.dockMode = .custom
        prefs.iconSize = 60
        prefs.dockPosition = .right

        let customApp = DockItem(
            bundleIdentifier: "com.example.Tool",
            path: "/Applications/Tool.app",
            displayName: "Tool"
        )
        prefs.customItems = [customApp]

        let reloaded = PreferencesManager(defaults: defaults)
        XCTAssertEqual(reloaded.dockMode, .custom)
        XCTAssertEqual(reloaded.iconSize, 60)
        XCTAssertEqual(reloaded.dockPosition, .right)
        XCTAssertEqual(reloaded.customItems.count, 1)
        XCTAssertEqual(reloaded.customItems.first?.displayName, "Tool")
    }

    @MainActor
    func testBackupFilePreservesCustomAppsIfUserDefaultsLost() throws {
        let suiteName = "com.dualdock.tests.backup.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let tempBackup = FileManager.default.temporaryDirectory
            .appendingPathComponent("dualdock-test-\(UUID().uuidString).json")
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tempBackup)
        }

        let prefs = PreferencesManager(defaults: defaults, customItemsBackupURL: tempBackup)
        let customOnly = DockItem(
            bundleIdentifier: "com.electron.wispr-flow",
            path: "/Applications/Wispr Flow.app",
            displayName: "Wispr Flow"
        )
        prefs.customItems = [customOnly]

        // Simulate UserDefaults entry missing while atomic backup exists.
        defaults.removeObject(forKey: "dualdock.customItemsData")

        let restored = PreferencesManager(defaults: defaults, customItemsBackupURL: tempBackup)
        XCTAssertEqual(restored.customItems.map(\.displayName), ["Wispr Flow"])
    }

    @MainActor
    func testModeSwitchingPreservesCustomArrangement() throws {
        let suiteName = "com.dualdock.tests.mode.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = PreferencesManager(defaults: defaults)
        let customA = DockItem(bundleIdentifier: "com.test.A", path: "/Applications/A.app", displayName: "App A")
        let customB = DockItem(bundleIdentifier: "com.test.B", path: "/Applications/B.app", displayName: "App B")
        prefs.customItems = [customA, customB]
        prefs.dockMode = .custom

        let manager = DockManager(
            preferences: prefs,
            applicationManager: ApplicationManager(),
            nativeDockReader: NativeDockReader(),
            runningAppsObserver: RunningAppsObserver()
        )
        defer { manager.shutdown() }

        XCTAssertEqual(manager.pinnedItems.map(\.displayName), ["App A", "App B"])

        // Switch to Mirror mode and back to Custom mode.
        prefs.dockMode = .mirror
        XCTAssertFalse(manager.pinnedItems.contains(where: { $0.bundleIdentifier == "com.test.A" }))

        prefs.dockMode = .custom
        XCTAssertEqual(manager.pinnedItems.map(\.displayName), ["App A", "App B"])

        // Reorder and deduplicate test.
        manager.moveCustomItem(from: 0, to: 2)
        XCTAssertEqual(manager.pinnedItems.map(\.displayName), ["App B", "App A"])
        XCTAssertFalse(manager.addCustomItem(customA), "Duplicate canonical key must be rejected")
    }

    @MainActor
    func testDormantModeStopsObserversAndPreservesCustomItemsOnResume() throws {
        let suiteName = "com.dualdock.tests.dormant.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = PreferencesManager(defaults: defaults)
        let customApp = DockItem(bundleIdentifier: "com.test.Custom", path: "/Applications/Custom.app", displayName: "Custom")
        prefs.customItems = [customApp]
        prefs.dockMode = .custom

        let runningObserver = RunningAppsObserver()
        let manager = DockManager(
            preferences: prefs,
            applicationManager: ApplicationManager(),
            nativeDockReader: NativeDockReader(),
            runningAppsObserver: runningObserver
        )
        defer { manager.shutdown() }

        XCTAssertTrue(runningObserver.isObserving)
        manager.enterDormantMode()
        XCTAssertTrue(manager.isDormant)
        XCTAssertFalse(runningObserver.isObserving)
        XCTAssertTrue(manager.unpinnedRunningItems.isEmpty)

        manager.resumeActiveMode()
        XCTAssertFalse(manager.isDormant)
        XCTAssertTrue(runningObserver.isObserving)
        XCTAssertEqual(manager.pinnedItems.map(\.displayName), ["Custom"])
    }
}
