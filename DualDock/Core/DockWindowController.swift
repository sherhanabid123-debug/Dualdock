import AppKit
import SwiftUI

private final class DockPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Container NSView that restricts mouse hit-testing strictly to the visible Dock pill
/// (plus generous interactive border for magnified icons) so surrounding transparent headroom
/// never intercepts clicks intended for underlying windows.
private final class DockHitContainerView: NSView {
    var swiftUIPillFrame: CGRect = .zero
    var dockPosition: DockPosition = .bottom
    var extraMagnificationReach: CGFloat = 24

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard swiftUIPillFrame.width > 0, swiftUIPillFrame.height > 0 else {
            return super.hitTest(point)
        }
        // Convert SwiftUI top-left coordinates to AppKit bottom-left coordinates.
        var appKitPillRect = CGRect(
            x: swiftUIPillFrame.minX,
            y: bounds.height - swiftUIPillFrame.maxY,
            width: swiftUIPillFrame.width,
            height: swiftUIPillFrame.height
        ).insetBy(dx: -8, dy: -8)

        switch dockPosition {
        case .bottom:
            appKitPillRect.size.height += extraMagnificationReach
        case .left:
            appKitPillRect.size.width += extraMagnificationReach
        case .right:
            appKitPillRect.origin.x -= extraMagnificationReach
            appKitPillRect.size.width += extraMagnificationReach
        }

        guard appKitPillRect.contains(point) else {
            return nil
        }
        return super.hitTest(point)
    }
}

private final class EdgeTriggerView: NSView {
    var onEntered: (() -> Void)?
    var onExited: (() -> Void)?
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onEntered?()
    }

    override func mouseExited(with event: NSEvent) {
        onExited?()
    }
}

@MainActor
final class DockWindowController {
    private let preferences: PreferencesManager
    private let displayManager: DisplayManager
    private let dockManager: DockManager
    private let visibilityManager: DockVisibilityManager
    private let onOpenSettings: (SettingsTab) -> Void

    private var dockPanel: DockPanel?
    private var containerView: DockHitContainerView?
    private var hostingView: NSHostingView<DockView>?
    private var edgeTriggerPanel: DockPanel?
    private var edgeTriggerView: EdgeTriggerView?

    private var isCurrentlyShowingPanel = false

    init(
        preferences: PreferencesManager,
        displayManager: DisplayManager,
        dockManager: DockManager,
        visibilityManager: DockVisibilityManager,
        onOpenSettings: @escaping (SettingsTab) -> Void
    ) {
        self.preferences = preferences
        self.displayManager = displayManager
        self.dockManager = dockManager
        self.visibilityManager = visibilityManager
        self.onOpenSettings = onOpenSettings

        bindVisibility()
        observeModelChanges()
        updateLayoutAndVisibility(animated: false)
    }

    func teardown() {
        enterDormantState()
    }

    func updateLayoutAndVisibility(animated: Bool = true) {
        displayManager.resolveTargetDisplay(using: preferences)

        guard preferences.isEnabled, let targetScreen = displayManager.activeTargetScreen else {
            enterDormantState()
            return
        }

        dockManager.resumeActiveMode()
        visibilityManager.startObserving()
        ensurePanelsCreated()
        visibilityManager.reevaluateVisibility(animated: animated)

        let geometry = computeGeometry(for: targetScreen)
        if let dockPanel, let containerView {
            containerView.dockPosition = preferences.dockPosition
            containerView.extraMagnificationReach = preferences.effectiveMagnificationEnabled
                ? max(20, CGFloat(preferences.iconSize * preferences.magnificationIntensity) + 8)
                : 10
            containerView.frame = CGRect(origin: .zero, size: geometry.windowFrame.size)
            hostingView?.frame = containerView.bounds
            dockPanel.setFrame(geometry.windowFrame, display: true)
        }

        updateEdgeTrigger(for: targetScreen)

        if visibilityManager.isDockVisible {
            showDockPanel(targetFrame: geometry.windowFrame, animated: animated)
        } else {
            hideDockPanel(animated: animated, targetFrame: geometry.windowFrame)
        }
    }

    private func ensurePanelsCreated() {
        if dockPanel == nil {
            setupPanels()
        }
    }

    private func enterDormantState() {
        isCurrentlyShowingPanel = false
        dockPanel?.orderOut(nil)
        dockPanel = nil
        edgeTriggerPanel?.orderOut(nil)
        edgeTriggerPanel = nil
        hostingView = nil
        containerView = nil
        edgeTriggerView = nil
        visibilityManager.stopObserving()
        dockManager.enterDormantMode()
    }

    // MARK: - Setup

    private func setupPanels() {
        let panel = DockPanel(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 140),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.ignoresMouseEvents = false
        panel.animationBehavior = .none

        let container = DockHitContainerView(frame: NSRect(x: 0, y: 0, width: 400, height: 140))
        let rootView = DockView(
            dockManager: dockManager,
            preferences: preferences,
            displayManager: displayManager,
            visibilityManager: visibilityManager,
            onPillBoundsChange: { [weak container] newFrame in
                container?.swiftUIPillFrame = newFrame
            },
            onOpenSettings: onOpenSettings
        )

        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        panel.contentView = container
        self.dockPanel = panel
        self.containerView = container
        self.hostingView = hosting

        // Edge trigger panel for zero-polling auto-hide reveal.
        let triggerPanel = DockPanel(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 3),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        triggerPanel.isFloatingPanel = true
        triggerPanel.becomesKeyOnlyIfNeeded = true
        triggerPanel.hidesOnDeactivate = false
        triggerPanel.level = .statusBar
        triggerPanel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        triggerPanel.isOpaque = false
        triggerPanel.backgroundColor = NSColor(white: 0, alpha: 0.001)
        triggerPanel.hasShadow = false
        triggerPanel.isMovable = false
        triggerPanel.animationBehavior = .none

        let triggerView = EdgeTriggerView(frame: NSRect(x: 0, y: 0, width: 100, height: 3))
        triggerView.autoresizingMask = [.width, .height]
        triggerView.onEntered = { [weak self] in
            self?.visibilityManager.edgeTriggerEntered()
        }
        triggerView.onExited = { [weak self] in
            self?.visibilityManager.edgeTriggerExited()
        }
        triggerPanel.contentView = triggerView

        self.edgeTriggerPanel = triggerPanel
        self.edgeTriggerView = triggerView
    }

    private func bindVisibility() {
        visibilityManager.onVisibilityChanged = { [weak self] shouldShow, animated in
            guard let self else { return }
            guard self.preferences.isEnabled, let screen = self.displayManager.activeTargetScreen else {
                self.hideDockPanel(animated: false)
                self.hideEdgeTrigger()
                return
            }
            let geometry = self.computeGeometry(for: screen)
            if shouldShow {
                self.showDockPanel(targetFrame: geometry.windowFrame, animated: animated)
            } else {
                self.hideDockPanel(animated: animated, targetFrame: geometry.windowFrame)
            }
            self.updateEdgeTrigger(for: screen)
        }
    }

    private func observeModelChanges() {
        withObservationTracking {
            _ = preferences.isEnabled
            _ = preferences.dockMode
            _ = preferences.dockPosition
            _ = preferences.dockAlignment
            _ = preferences.iconSize
            _ = preferences.iconSpacing
            _ = preferences.magnificationEnabled
            _ = preferences.magnificationIntensity
            _ = preferences.screenEdgeMargin
            _ = preferences.showRunningApplications
            _ = preferences.showRunningIndicators
            _ = preferences.hideDuringFullscreen
            _ = preferences.autoHideEnabled
            _ = preferences.autoSelectExternalDisplay
            _ = preferences.preferredDisplayID
            _ = preferences.fallbackToPrimaryDisplay
            _ = preferences.hideWhenDisconnected
            _ = preferences.customItems
            _ = dockManager.pinnedItems
            _ = dockManager.unpinnedRunningItems
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !self.dockManager.isDormant {
                    self.dockManager.syncObserversForCurrentMode()
                    self.dockManager.rebuildUnpinnedRunningItems()
                }
                self.updateLayoutAndVisibility(animated: false)
                self.observeModelChanges()
            }
        }
    }

    // MARK: - Geometry & Transitions

    private func computeGeometry(for screen: NSScreen) -> (windowFrame: CGRect, pillFrameInWindow: CGRect) {
        let maxSpan = preferences.dockPosition.isHorizontal ? screen.frame.width : screen.visibleFrame.height
        let effectiveSize = DockLayoutMetrics.effectiveIconSize(
            requestedIconSize: CGFloat(preferences.iconSize),
            pinnedCount: dockManager.pinnedItems.count,
            unpinnedCount: dockManager.unpinnedRunningItems.count,
            iconSpacing: CGFloat(preferences.iconSpacing),
            edgeMargin: CGFloat(preferences.screenEdgeMargin),
            maxScreenSpan: maxSpan
        )
        let basePill = DockLayoutMetrics.basePillSize(
            pinnedCount: dockManager.pinnedItems.count,
            unpinnedCount: dockManager.unpinnedRunningItems.count,
            iconSize: effectiveSize,
            iconSpacing: CGFloat(preferences.iconSpacing),
            position: preferences.dockPosition
        )

        let headroom = DockLayoutMetrics.headroomPadding(
            for: effectiveSize,
            magnificationEnabled: preferences.effectiveMagnificationEnabled,
            intensity: preferences.magnificationIntensity
        )

        return DisplayManager.calculateDockGeometry(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            pillSize: basePill,
            position: preferences.dockPosition,
            alignment: preferences.dockAlignment,
            edgeMargin: CGFloat(preferences.screenEdgeMargin),
            headroomPadding: headroom,
            sidePadding: DockLayoutMetrics.sidePadding
        )
    }

    private func showDockPanel(targetFrame: CGRect, animated: Bool) {
        guard let dockPanel else { return }
        let useAnimation = animated && preferences.effectiveAnimationsEnabled

        if !isCurrentlyShowingPanel {
            isCurrentlyShowingPanel = true
            if useAnimation {
                let offscreenFrame = offsetFrameForHide(targetFrame)
                dockPanel.alphaValue = 0.0
                dockPanel.setFrame(offscreenFrame, display: false)
                dockPanel.orderFrontRegardless()

                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.22
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    dockPanel.animator().alphaValue = 1.0
                    dockPanel.animator().setFrame(targetFrame, display: true)
                }
            } else {
                dockPanel.alphaValue = 1.0
                dockPanel.setFrame(targetFrame, display: true)
                dockPanel.orderFrontRegardless()
            }
        } else {
            dockPanel.alphaValue = 1.0
            dockPanel.setFrame(targetFrame, display: true)
            dockPanel.orderFrontRegardless()
        }
    }

    private func hideDockPanel(animated: Bool, targetFrame: CGRect? = nil) {
        guard let dockPanel else { return }
        guard isCurrentlyShowingPanel || dockPanel.isVisible else { return }

        isCurrentlyShowingPanel = false
        let useAnimation = animated && preferences.effectiveAnimationsEnabled
        let baseFrame = targetFrame ?? dockPanel.frame

        if useAnimation {
            let offscreenFrame = offsetFrameForHide(baseFrame)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                dockPanel.animator().alphaValue = 0.0
                dockPanel.animator().setFrame(offscreenFrame, display: true)
            } completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, !self.isCurrentlyShowingPanel else { return }
                    self.dockPanel?.orderOut(nil)
                    self.dockPanel?.alphaValue = 1.0
                }
            }
        } else {
            dockPanel.orderOut(nil)
            dockPanel.alphaValue = 1.0
        }
    }

    private func offsetFrameForHide(_ frame: CGRect) -> CGRect {
        let travel: CGFloat = CGFloat(preferences.iconSize) + CGFloat(preferences.screenEdgeMargin) + 32
        switch preferences.dockPosition {
        case .bottom:
            return frame.offsetBy(dx: 0, dy: -travel)
        case .left:
            return frame.offsetBy(dx: -travel, dy: 0)
        case .right:
            return frame.offsetBy(dx: travel, dy: 0)
        }
    }

    private func updateEdgeTrigger(for screen: NSScreen) {
        guard let edgeTriggerPanel else { return }
        let needsTrigger = preferences.isEnabled
            && preferences.autoHideEnabled
            && !visibilityManager.isDockVisible
            && !visibilityManager.isSuppressedForFullscreen

        guard needsTrigger else {
            hideEdgeTrigger()
            return
        }

        let triggerFrame = DisplayManager.edgeTriggerFrame(
            screenFrame: screen.frame,
            visibleFrame: screen.visibleFrame,
            position: preferences.dockPosition
        )
        edgeTriggerPanel.setFrame(triggerFrame, display: false)
        edgeTriggerPanel.orderFrontRegardless()
    }

    private func hideEdgeTrigger() {
        edgeTriggerPanel?.orderOut(nil)
    }
}
