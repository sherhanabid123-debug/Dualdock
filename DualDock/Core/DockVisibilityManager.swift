import AppKit
import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class DockVisibilityManager {
    private(set) var isDockVisible: Bool = true
    private(set) var isAutoHidden: Bool = false
    private(set) var isSuppressedForFullscreen: Bool = false
    private(set) var isCursorInsideDock: Bool = false
    private(set) var isContextMenuOpen: Bool = false

    var onVisibilityChanged: (@MainActor (_ shouldShowDock: Bool, _ animated: Bool) -> Void)?

    private let preferences: PreferencesManager
    private let displayManager: DisplayManager

    private var revealTask: Task<Void, Never>?
    private var autoHideTask: Task<Void, Never>?
    private var workspaceObservers: [NSObjectProtocol] = []

    init(preferences: PreferencesManager, displayManager: DisplayManager) {
        self.preferences = preferences
        self.displayManager = displayManager

        isAutoHidden = preferences.autoHideEnabled
        observeWorkspaceEvents()
        reevaluateVisibility(animated: false)
    }

    func startObserving() {
        guard workspaceObservers.isEmpty else { return }
        observeWorkspaceEvents()
    }

    func stopObserving() {
        revealTask?.cancel()
        revealTask = nil
        autoHideTask?.cancel()
        autoHideTask = nil
        let nc = NSWorkspace.shared.notificationCenter
        for token in workspaceObservers {
            nc.removeObserver(token)
        }
        workspaceObservers.removeAll()
    }

    // MARK: - Public Controls

    func reevaluateVisibility(animated: Bool = true) {
        guard preferences.isEnabled, let targetDisplay = displayManager.activeTargetDisplay else {
            setVisible(false, animated: animated)
            return
        }

        if preferences.hideDuringFullscreen {
            isSuppressedForFullscreen = Self.detectFullscreenWindow(on: targetDisplay)
        } else {
            isSuppressedForFullscreen = false
        }

        if isSuppressedForFullscreen {
            setVisible(false, animated: animated)
            return
        }

        if preferences.autoHideEnabled {
            let shouldBeShown = !isAutoHidden || isCursorInsideDock || isContextMenuOpen
            setVisible(shouldBeShown, animated: animated)
        } else {
            isAutoHidden = false
            setVisible(true, animated: animated)
        }
    }

    func handleAutoHideSettingChanged() {
        revealTask?.cancel()
        autoHideTask?.cancel()
        if preferences.autoHideEnabled {
            if !isCursorInsideDock && !isContextMenuOpen {
                isAutoHidden = true
            }
        } else {
            isAutoHidden = false
        }
        reevaluateVisibility(animated: true)
    }

    func edgeTriggerEntered() {
        guard preferences.isEnabled, preferences.autoHideEnabled, !isSuppressedForFullscreen else { return }
        autoHideTask?.cancel()
        autoHideTask = nil

        guard isAutoHidden else { return }
        revealTask?.cancel()

        let delay = preferences.revealDelay
        revealTask = Task { [weak self] in
            if delay > 0 {
                try? await Task.sleep(for: .seconds(delay))
            }
            guard !Task.isCancelled, let self else { return }
            self.isAutoHidden = false
            self.reevaluateVisibility(animated: true)
        }
    }

    func edgeTriggerExited() {
        revealTask?.cancel()
        revealTask = nil
    }

    func dockCursorEntered() {
        isCursorInsideDock = true
        autoHideTask?.cancel()
        autoHideTask = nil
        revealTask?.cancel()
        revealTask = nil
        if preferences.autoHideEnabled && isAutoHidden {
            isAutoHidden = false
            reevaluateVisibility(animated: true)
        }
    }

    func dockCursorExited() {
        isCursorInsideDock = false
        scheduleAutoHideIfNeeded()
    }

    func contextMenuWillOpen() {
        isContextMenuOpen = true
        autoHideTask?.cancel()
        autoHideTask = nil
    }

    func contextMenuDidClose() {
        isContextMenuOpen = false
        scheduleAutoHideIfNeeded()
    }

    func forceRevealTemporarily() {
        guard preferences.autoHideEnabled else { return }
        isAutoHidden = false
        reevaluateVisibility(animated: true)
        scheduleAutoHideIfNeeded()
    }

    private func scheduleAutoHideIfNeeded() {
        guard preferences.autoHideEnabled, !isCursorInsideDock, !isContextMenuOpen else { return }
        autoHideTask?.cancel()
        let delay = preferences.autoHideDelay
        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            guard !self.isCursorInsideDock, !self.isContextMenuOpen else { return }
            self.isAutoHidden = true
            self.reevaluateVisibility(animated: true)
        }
    }

    private func setVisible(_ visible: Bool, animated: Bool) {
        let changed = (isDockVisible != visible)
        isDockVisible = visible
        if changed {
            onVisibilityChanged?(visible, animated)
        }
    }

    // MARK: - Event-Driven Fullscreen Detection (Zero Polling)

    private func observeWorkspaceEvents() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification
        ]

        for name in names {
            let token = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    // Small settle delay so Space transition animations/windows finish updating bounds.
                    try? await Task.sleep(for: .milliseconds(150))
                    self.reevaluateVisibility(animated: true)
                }
            }
            workspaceObservers.append(token)
        }
    }

    /// Detects whether a fullscreen or screen-filling window covers the target display without requiring
    /// Screen Recording permissions (uses public window bounds and layer metadata only).
    nonisolated static func detectFullscreenWindow(on display: DisplayInfo) -> Bool {
        guard let mainScreenFrame = NSScreen.screens.first(where: {
            DisplayManager.directDisplayID(for: $0) == CGMainDisplayID()
        })?.frame ?? NSScreen.screens.first?.frame else {
            return false
        }

        let targetCGRect = DisplayManager.cocoaToCGWindowRect(display.frame, primaryScreenHeight: mainScreenFrame.height)
        guard let windowList = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return false
        }

        let selfPID = ProcessInfo.processInfo.processIdentifier
        let dockOwnerNames = Set(["Dock", "Window Server", "WindowManager"])
        _ = dockOwnerNames

        for window in windowList {
            if let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid == selfPID {
                continue
            }
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            // Ignore system overlays like Dock (20), Menubar (24), or high status overlays unless normal/fullscreen.
            guard layer == 0 || layer == Int(CGWindowLevelForKey(.normalWindow)) else {
                continue
            }

            guard let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }

            // A window covering virtually the entire display frame (within 2pt tolerance) indicates fullscreen.
            let matchesWidth = abs(bounds.width - targetCGRect.width) <= 2.0
            let matchesHeight = abs(bounds.height - targetCGRect.height) <= 2.0
            let matchesOriginX = abs(bounds.minX - targetCGRect.minX) <= 2.0
            let matchesOriginY = abs(bounds.minY - targetCGRect.minY) <= 2.0
            if matchesWidth && matchesHeight && matchesOriginX && matchesOriginY {
                return true
            }
        }

        return false
    }
}
