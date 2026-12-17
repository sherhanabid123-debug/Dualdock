import AppKit
import CoreGraphics
import Foundation
import Observation

@MainActor
@Observable
final class DisplayManager {
    private(set) var connectedDisplays: [DisplayInfo] = []
    private(set) var activeTargetDisplay: DisplayInfo?
    private(set) var activeTargetScreen: NSScreen?

    var onDisplayConfigurationChanged: (@MainActor () -> Void)?

    private var screenObserver: NSObjectProtocol?
    private var wakeObserver: NSObjectProtocol?

    init() {
        refreshDisplays()
        startObserving()
    }

    func stopObserving() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }

    func refreshDisplays() {
        let screens = NSScreen.screens
        let mainID = CGMainDisplayID()

        connectedDisplays = screens.compactMap { screen in
            guard let displayID = Self.directDisplayID(for: screen) else { return nil }
            let uuid = Self.stableDisplayIdentifier(for: displayID)
            let isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
            return DisplayInfo(
                id: uuid,
                directDisplayID: displayID,
                name: screen.localizedName,
                frame: screen.frame,
                visibleFrame: screen.visibleFrame,
                backingScaleFactor: screen.backingScaleFactor,
                isMain: displayID == mainID,
                isBuiltIn: isBuiltIn,
                isConnected: true
            )
        }
    }

    func resolveTargetDisplay(using preferences: PreferencesManager) {
        refreshDisplays()

        let resolvedInfo: DisplayInfo?
        if preferences.autoSelectExternalDisplay {
            // Prefer first connected non-built-in display; if user previously selected a specific
            // external display that is connected, honor it first.
            if let preferredID = preferences.preferredDisplayID,
               let preferredExternal = connectedDisplays.first(where: { $0.id == preferredID && !$0.isBuiltIn }) {
                resolvedInfo = preferredExternal
            } else if let firstExternal = connectedDisplays.first(where: { !$0.isBuiltIn }) {
                resolvedInfo = firstExternal
            } else if preferences.fallbackToPrimaryDisplay {
                resolvedInfo = connectedDisplays.first(where: { $0.isMain }) ?? connectedDisplays.first
            } else {
                resolvedInfo = nil
            }
        } else if let preferredID = preferences.preferredDisplayID {
            if let exact = connectedDisplays.first(where: { $0.id == preferredID }) {
                resolvedInfo = exact
            } else if preferences.fallbackToPrimaryDisplay && !preferences.hideWhenDisconnected {
                resolvedInfo = connectedDisplays.first(where: { $0.isMain }) ?? connectedDisplays.first
            } else if !preferences.hideWhenDisconnected && preferences.fallbackToPrimaryDisplay {
                resolvedInfo = connectedDisplays.first(where: { $0.isMain })
            } else {
                resolvedInfo = preferences.fallbackToPrimaryDisplay
                    ? (connectedDisplays.first(where: { $0.isMain }) ?? connectedDisplays.first)
                    : nil
            }
        } else {
            if let firstExternal = connectedDisplays.first(where: { !$0.isBuiltIn }) {
                resolvedInfo = firstExternal
            } else if preferences.fallbackToPrimaryDisplay {
                resolvedInfo = connectedDisplays.first(where: { $0.isMain }) ?? connectedDisplays.first
            } else {
                resolvedInfo = nil
            }
        }

        if let resolvedInfo {
            activeTargetDisplay = resolvedInfo
            activeTargetScreen = NSScreen.screens.first {
                Self.directDisplayID(for: $0) == resolvedInfo.directDisplayID
            }
            if preferences.preferredDisplayID == nil || (preferences.autoSelectExternalDisplay && !resolvedInfo.isBuiltIn) {
                if preferences.preferredDisplayID != resolvedInfo.id {
                    preferences.preferredDisplayID = resolvedInfo.id
                }
                if preferences.preferredDisplayName != resolvedInfo.name {
                    preferences.preferredDisplayName = resolvedInfo.name
                }
            }
        } else {
            activeTargetDisplay = nil
            activeTargetScreen = nil
        }
    }

    func selectDisplay(_ display: DisplayInfo, preferences: PreferencesManager) {
        preferences.autoSelectExternalDisplay = false
        preferences.preferredDisplayID = display.id
        preferences.preferredDisplayName = display.name
        resolveTargetDisplay(using: preferences)
    }

    // MARK: - Display Identifiers

    nonisolated static func directDisplayID(for screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    nonisolated static func stableDisplayIdentifier(for displayID: CGDirectDisplayID) -> String {
        if let unmanagedUUID = CGDisplayCreateUUIDFromDisplayID(displayID) {
            let uuid = unmanagedUUID.takeRetainedValue()
            let string = CFUUIDCreateString(nil, uuid) as String
            return string
        }
        return "display:\(displayID)"
    }

    // MARK: - Coordinate & Frame Calculations

    /// Computes the window frame (including transparent headroom for magnification and hover labels)
    /// and the visible Dock pill rect inside the window's coordinate space.
    nonisolated static func calculateDockGeometry(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        pillSize: CGSize,
        position: DockPosition,
        alignment: DockAlignment,
        edgeMargin: CGFloat,
        headroomPadding: CGFloat,
        sidePadding: CGFloat
    ) -> (windowFrame: CGRect, pillFrameInWindow: CGRect) {
        // Use visibleFrame along the top/menu-bar edge so left/right Docks never overlap the menu bar,
        // while anchoring to screenFrame on edges that don't have the native Dock.
        let safeTop = visibleFrame.maxY
        let safeBottom = screenFrame.minY
        let safeLeft = screenFrame.minX
        let safeRight = screenFrame.maxX

        let windowSize: CGSize
        let windowOrigin: CGPoint
        let pillOriginInWindow: CGPoint

        switch position {
        case .bottom:
            let totalWidth = min(screenFrame.width, pillSize.width + sidePadding * 2)
            let totalHeight = min(screenFrame.height, pillSize.height + edgeMargin + headroomPadding)

            let originX: CGFloat
            let pillX: CGFloat
            switch alignment {
            case .start:
                originX = safeLeft
                pillX = edgeMargin.rounded()
            case .center:
                originX = safeLeft + (screenFrame.width - totalWidth) / 2.0
                pillX = ((totalWidth - pillSize.width) / 2.0).rounded()
            case .end:
                originX = safeRight - totalWidth
                pillX = (totalWidth - edgeMargin - pillSize.width).rounded()
            }

            let originY = safeBottom
            windowSize = CGSize(width: totalWidth, height: totalHeight)
            windowOrigin = CGPoint(x: originX.rounded(), y: originY.rounded())
            pillOriginInWindow = CGPoint(x: pillX, y: edgeMargin.rounded())

        case .left:
            let availableHeight = max(100, safeTop - safeBottom)
            let totalWidth = min(screenFrame.width, pillSize.width + edgeMargin + headroomPadding)
            let totalHeight = min(availableHeight, pillSize.height + sidePadding * 2)

            let originY: CGFloat
            let pillY: CGFloat
            switch alignment {
            case .start:
                originY = safeTop - totalHeight
                pillY = (totalHeight - edgeMargin - pillSize.height).rounded()
            case .center:
                originY = safeBottom + (availableHeight - totalHeight) / 2.0
                pillY = ((totalHeight - pillSize.height) / 2.0).rounded()
            case .end:
                originY = safeBottom
                pillY = edgeMargin.rounded()
            }

            let originX = safeLeft
            windowSize = CGSize(width: totalWidth, height: totalHeight)
            windowOrigin = CGPoint(x: originX.rounded(), y: originY.rounded())
            pillOriginInWindow = CGPoint(x: edgeMargin.rounded(), y: pillY)

        case .right:
            let availableHeight = max(100, safeTop - safeBottom)
            let totalWidth = min(screenFrame.width, pillSize.width + edgeMargin + headroomPadding)
            let totalHeight = min(availableHeight, pillSize.height + sidePadding * 2)

            let originY: CGFloat
            let pillY: CGFloat
            switch alignment {
            case .start:
                originY = safeTop - totalHeight
                pillY = (totalHeight - edgeMargin - pillSize.height).rounded()
            case .center:
                originY = safeBottom + (availableHeight - totalHeight) / 2.0
                pillY = ((totalHeight - pillSize.height) / 2.0).rounded()
            case .end:
                originY = safeBottom
                pillY = edgeMargin.rounded()
            }

            let originX = safeRight - totalWidth
            windowSize = CGSize(width: totalWidth, height: totalHeight)
            windowOrigin = CGPoint(x: originX.rounded(), y: originY.rounded())
            pillOriginInWindow = CGPoint(x: (totalWidth - edgeMargin - pillSize.width).rounded(), y: pillY)
        }

        return (
            windowFrame: CGRect(origin: windowOrigin, size: windowSize),
            pillFrameInWindow: CGRect(origin: pillOriginInWindow, size: pillSize)
        )
    }

    nonisolated static func edgeTriggerFrame(
        screenFrame: CGRect,
        visibleFrame: CGRect,
        position: DockPosition,
        thickness: CGFloat = 3.0
    ) -> CGRect {
        switch position {
        case .bottom:
            return CGRect(
                x: screenFrame.minX,
                y: screenFrame.minY,
                width: screenFrame.width,
                height: thickness
            )
        case .left:
            return CGRect(
                x: screenFrame.minX,
                y: screenFrame.minY,
                width: thickness,
                height: max(100, visibleFrame.maxY - screenFrame.minY)
            )
        case .right:
            return CGRect(
                x: screenFrame.maxX - thickness,
                y: screenFrame.minY,
                width: thickness,
                height: max(100, visibleFrame.maxY - screenFrame.minY)
            )
        }
    }

    /// Converts Cocoa screen frame (bottom-left primary origin) into CG display coordinates (top-left primary origin).
    nonisolated static func cocoaToCGWindowRect(_ cocoaRect: CGRect, primaryScreenHeight: CGFloat) -> CGRect {
        CGRect(
            x: cocoaRect.minX,
            y: primaryScreenHeight - cocoaRect.maxY,
            width: cocoaRect.width,
            height: cocoaRect.height
        )
    }

    // MARK: - Notifications

    private func startObserving() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onDisplayConfigurationChanged?()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                // Give displays a short beat to finish re-negotiating after wake/clamshell transition.
                try? await Task.sleep(for: .milliseconds(450))
                self?.onDisplayConfigurationChanged?()
            }
        }
    }
}
