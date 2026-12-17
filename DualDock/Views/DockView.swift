import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum DockLayoutMetrics {
    static let pillPaddingMain: CGFloat = 10
    static let pillPaddingCross: CGFloat = 7
    static let separatorThickness: CGFloat = 9
    static let indicatorAllowance: CGFloat = 7
    static let headroomPadding: CGFloat = 112
    static let sidePadding: CGFloat = 110

    static func headroomPadding(
        for iconSize: CGFloat,
        magnificationEnabled: Bool,
        intensity: Double
    ) -> CGFloat {
        let extraLift = magnificationEnabled ? ceil(iconSize * CGFloat(intensity)) : 0
        return max(headroomPadding, extraLift + 64)
    }

    /// Automatically scales down `requestedIconSize` if too many apps would exceed the screen span,
    /// matching native macOS Dock overflow behavior.
    static func effectiveIconSize(
        requestedIconSize: CGFloat,
        pinnedCount: Int,
        unpinnedCount: Int,
        iconSpacing: CGFloat,
        edgeMargin: CGFloat,
        maxScreenSpan: CGFloat?
    ) -> CGFloat {
        let totalItems = max(1, pinnedCount + unpinnedCount)
        guard let maxScreenSpan, maxScreenSpan > 120 else {
            return requestedIconSize
        }

        let hasSeparator = pinnedCount > 0 && unpinnedCount > 0
        let separatorSpan: CGFloat = hasSeparator ? (separatorThickness + iconSpacing * 2) : 0
        let fixedOverhead = pillPaddingMain * 2
            + CGFloat(max(0, totalItems - 1)) * iconSpacing
            + separatorSpan
            + edgeMargin * 2
            + 24

        let availableForIcons = max(CGFloat(totalItems) * 20, maxScreenSpan - fixedOverhead)
        let maxPerIcon = availableForIcons / CGFloat(totalItems)
        return min(requestedIconSize, max(20, floor(maxPerIcon)))
    }

    static func basePillSize(
        pinnedCount: Int,
        unpinnedCount: Int,
        iconSize: CGFloat,
        iconSpacing: CGFloat,
        position: DockPosition
    ) -> CGSize {
        let totalItems = max(1, pinnedCount + unpinnedCount)
        let hasSeparator = pinnedCount > 0 && unpinnedCount > 0
        let itemsSpan = CGFloat(totalItems) * iconSize + CGFloat(max(0, totalItems - 1)) * iconSpacing
        let separatorSpan: CGFloat = hasSeparator ? (separatorThickness + iconSpacing * 2) : 0
        let mainLength = pillPaddingMain * 2 + itemsSpan + separatorSpan
        let crossThickness = pillPaddingCross * 2 + iconSize + indicatorAllowance

        if position.isHorizontal {
            return CGSize(width: mainLength, height: crossThickness)
        } else {
            return CGSize(width: crossThickness, height: mainLength)
        }
    }

    static func cornerRadius(for crossThickness: CGFloat) -> CGFloat {
        min(24, max(14, crossThickness * 0.30))
    }
}

@MainActor
private final class PillGeometryCache {
    var pillSize: CGSize = .zero
    var lastReportedFrame: CGRect = .zero
}

struct DockView: View {
    let dockManager: DockManager
    let preferences: PreferencesManager
    let displayManager: DisplayManager
    let visibilityManager: DockVisibilityManager
    let onPillBoundsChange: (CGRect) -> Void
    let onOpenSettings: (SettingsTab) -> Void

    @State private var hoverLocationInPill: CGPoint?
    @State private var geometryCache = PillGeometryCache()
    @State private var draggedCustomItemID: UUID?
    @Environment(\.colorScheme) private var colorScheme

    private var pinnedItems: [DockItem] { dockManager.pinnedItems }
    private var unpinnedItems: [DockItem] { dockManager.unpinnedRunningItems }
    private var allItems: [DockItem] { pinnedItems + unpinnedItems }
    private var hasSeparator: Bool { !pinnedItems.isEmpty && !unpinnedItems.isEmpty }

    private var spacing: CGFloat { CGFloat(preferences.iconSpacing) }
    private var position: DockPosition { preferences.dockPosition }

    private var maxScreenSpan: CGFloat? {
        guard let display = displayManager.activeTargetDisplay else { return nil }
        return position.isHorizontal ? display.frame.width : display.visibleFrame.height
    }

    private var baseSize: CGFloat {
        DockLayoutMetrics.effectiveIconSize(
            requestedIconSize: CGFloat(preferences.iconSize),
            pinnedCount: pinnedItems.count,
            unpinnedCount: unpinnedItems.count,
            iconSpacing: spacing,
            edgeMargin: CGFloat(preferences.screenEdgeMargin),
            maxScreenSpan: maxScreenSpan
        )
    }

    private var crossThickness: CGFloat {
        DockLayoutMetrics.pillPaddingCross * 2 + baseSize + DockLayoutMetrics.indicatorAllowance
    }

    private var cornerRadius: CGFloat {
        DockLayoutMetrics.cornerRadius(for: crossThickness)
    }

    private var computedAxisCursor: CGFloat? {
        let items = allItems
        guard !items.isEmpty, let loc = hoverLocationInPill else { return nil }

        let stride = baseSize + spacing
        let separatorOffset: CGFloat = hasSeparator ? (DockLayoutMetrics.separatorThickness + spacing * 2) : 0
        let totalUnmagnifiedSpan = CGFloat(items.count) * stride - spacing

        let currentMainLength = position.isHorizontal ? geometryCache.pillSize.width : geometryCache.pillSize.height
        let currentIconsSpan = max(1, currentMainLength - DockLayoutMetrics.pillPaddingMain * 2 - separatorOffset)
        let rawAxis = (position.isHorizontal ? loc.x : loc.y) - DockLayoutMetrics.pillPaddingMain

        let normalized: CGFloat
        if currentMainLength > 0 {
            let clamped = min(max(rawAxis, 0), currentMainLength - DockLayoutMetrics.pillPaddingMain * 2)
            let fraction = clamped / (currentIconsSpan + separatorOffset)
            normalized = fraction * totalUnmagnifiedSpan
        } else {
            normalized = rawAxis
        }

        return normalized
    }

    private var computedScales: [CGFloat] {
        let items = allItems
        guard !items.isEmpty else { return [] }
        return MagnificationCalculator.scales(
            itemCount: items.count,
            hoveredPosition: computedAxisCursor,
            baseStride: baseSize + spacing,
            intensity: preferences.magnificationIntensity,
            isEnabled: preferences.effectiveMagnificationEnabled
        )
    }

    private var hoveredItemIndex: Int? {
        guard let cursor = computedAxisCursor else { return nil }
        let items = allItems
        guard !items.isEmpty else { return nil }

        let stride = baseSize + spacing
        let index = Int((cursor / stride).rounded(.down))
        guard index >= 0 && index < items.count else { return nil }
        return index
    }

    var body: some View {
        let scales = computedScales
        let hoveredIndex = hoveredItemIndex

        let pill = iconStack(scales: scales, hoveredIndex: hoveredIndex)
            .padding(position.isHorizontal ? .horizontal : .vertical, DockLayoutMetrics.pillPaddingMain)
            .padding(position.isHorizontal ? .vertical : .horizontal, DockLayoutMetrics.pillPaddingCross)
            .background {
                DockBackgroundView(
                    style: preferences.backgroundStyle,
                    cornerRadius: cornerRadius,
                    opacity: preferences.backgroundOpacity,
                    reduceTransparency: preferences.effectiveReduceTransparency
                )
                .overlay {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            colorScheme == .dark ? Color.white.opacity(0.20) : Color.black.opacity(0.10),
                            lineWidth: 0.75
                        )
                }
                .overlay {
                    RightClickMenuBridge(
                        onBuildContextMenu: buildDockOptionsMenu,
                        onMenuWillOpen: { visibilityManager.contextMenuWillOpen() },
                        onMenuDidClose: { visibilityManager.contextMenuDidClose() }
                    )
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.18), radius: 18, x: 0, y: 8)
            }
            .fixedSize()
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("dockWindow"))
                    Color.clear
                        .onAppear {
                            geometryCache.pillSize = frame.size
                            geometryCache.lastReportedFrame = frame
                            onPillBoundsChange(frame)
                        }
                        .onChange(of: frame) { _, newFrame in
                            geometryCache.pillSize = newFrame.size
                            let last = geometryCache.lastReportedFrame
                            if abs(newFrame.origin.x - last.origin.x) > 0.5
                                || abs(newFrame.origin.y - last.origin.y) > 0.5
                                || abs(newFrame.width - last.width) > 0.5
                                || abs(newFrame.height - last.height) > 0.5 {
                                geometryCache.lastReportedFrame = newFrame
                                onPillBoundsChange(newFrame)
                            }
                        }
                }
            }
            .coordinateSpace(name: "dockPill")
            .onContinuousHover(coordinateSpace: .named("dockPill")) { phase in
                switch phase {
                case .active(let location):
                    if hoverLocationInPill == nil {
                        visibilityManager.dockCursorEntered()
                    }
                    if preferences.effectiveAnimationsEnabled {
                        withAnimation(.interactiveSpring(response: 0.16, dampingFraction: 0.84)) {
                            hoverLocationInPill = location
                        }
                    } else {
                        hoverLocationInPill = location
                    }
                case .ended:
                    if preferences.effectiveAnimationsEnabled {
                        withAnimation(.easeOut(duration: 0.18)) {
                            hoverLocationInPill = nil
                        }
                    } else {
                        hoverLocationInPill = nil
                    }
                    visibilityManager.dockCursorExited()
                }
            }
            .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                handleExternalFileDrop(providers: providers)
            }

        Color.clear
            .overlay(alignment: windowContentAlignment) {
                pill
                    .padding(pillOuterPaddingEdge, CGFloat(preferences.screenEdgeMargin))
            }
            .overlayPreferenceValue(HoveredIconBoundsKey.self) { anchor in
                GeometryReader { geo in
                    if let anchor,
                       let hoveredIndex,
                       hoveredIndex < allItems.count,
                       preferences.showHoverLabels {
                        let hoveredItem = allItems[hoveredIndex]
                        let iconRect = geo[anchor]
                        tooltipOverlay(for: hoveredItem, iconRect: iconRect, containerSize: geo.size)
                    }
                }
                .allowsHitTesting(false)
            }
            .coordinateSpace(name: "dockWindow")
    }

    @ViewBuilder
    private func tooltipOverlay(for item: DockItem, iconRect: CGRect, containerSize: CGSize) -> some View {
        let label = DockTooltipLabel(
            title: item.displayName,
            position: position,
            reduceTransparency: preferences.effectiveReduceTransparency
        )
        .fixedSize()

        switch position {
        case .bottom:
            let bottomY = max(44, iconRect.minY - 6)
            let clampedX = min(max(92, iconRect.midX), max(92, containerSize.width - 92))
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                label
            }
            .frame(width: 1, height: bottomY)
            .position(x: clampedX, y: bottomY / 2)

        case .left:
            let startX = iconRect.maxX + 6
            let availableWidth = max(60, containerSize.width - startX)
            let clampedY = min(max(24, iconRect.midY), max(24, containerSize.height - 24))
            HStack(spacing: 0) {
                label
                Spacer(minLength: 0)
            }
            .frame(width: availableWidth, height: 1)
            .position(x: startX + availableWidth / 2, y: clampedY)

        case .right:
            let availableWidth = max(60, iconRect.minX - 6)
            let clampedY = min(max(24, iconRect.midY), max(24, containerSize.height - 24))
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                label
            }
            .frame(width: availableWidth, height: 1)
            .position(x: availableWidth / 2, y: clampedY)
        }
    }

    @ViewBuilder
    private func iconStack(scales: [CGFloat], hoveredIndex: Int?) -> some View {
        if position.isHorizontal {
            HStack(alignment: .bottom, spacing: spacing) {
                iconViews(scales: scales, hoveredIndex: hoveredIndex)
            }
        } else {
            VStack(alignment: position == .left ? .leading : .trailing, spacing: spacing) {
                iconViews(scales: scales, hoveredIndex: hoveredIndex)
            }
        }
    }

    @ViewBuilder
    private func iconViews(scales: [CGFloat], hoveredIndex: Int?) -> some View {
        ForEach(Array(pinnedItems.enumerated()), id: \.element.id) { index, item in
            let scale = index < scales.count ? scales[index] : 1.0
            let isHovered = hoveredIndex == index
            dockIcon(item: item, scale: scale, isHovered: isHovered, allowReorder: preferences.dockMode == .custom)
        }

        if hasSeparator {
            DockSeparatorView(isHorizontalDock: position.isHorizontal, length: baseSize)
        }

        ForEach(Array(unpinnedItems.enumerated()), id: \.element.id) { offset, item in
            let globalIndex = pinnedItems.count + offset
            let scale = globalIndex < scales.count ? scales[globalIndex] : 1.0
            let isHovered = hoveredIndex == globalIndex
            dockIcon(item: item, scale: scale, isHovered: isHovered, allowReorder: false)
        }
    }

    @ViewBuilder
    private func dockIcon(item: DockItem, scale: CGFloat, isHovered: Bool, allowReorder: Bool) -> some View {
        let iconImage = dockManager.applicationManager.icon(for: item)
        let running = dockManager.isRunning(item)

        let baseIcon = DockIconView(
            item: item,
            iconImage: iconImage,
            baseSize: baseSize,
            scale: scale,
            position: position,
            isRunning: running,
            showRunningIndicator: preferences.showRunningIndicators,
            isHovered: isHovered,
            animationsEnabled: preferences.effectiveAnimationsEnabled,
            onPrimaryClick: {
                dockManager.handlePrimaryClick(on: item)
            },
            onBuildContextMenu: {
                buildContextMenu(for: item)
            },
            onContextMenuWillOpen: {
                visibilityManager.contextMenuWillOpen()
            },
            onContextMenuDidClose: {
                visibilityManager.contextMenuDidClose()
            }
        )

        if allowReorder {
            baseIcon
                .onDrag {
                    draggedCustomItemID = item.id
                    return NSItemProvider(object: item.id.uuidString as NSString)
                }
                .onDrop(
                    of: [UTType.text, UTType.fileURL],
                    delegate: DockItemDropDelegate(
                        targetItem: item,
                        draggedItemID: $draggedCustomItemID,
                        dockManager: dockManager
                    )
                )
        } else {
            baseIcon
        }
    }

    private var windowContentAlignment: Alignment {
        switch (position, preferences.dockAlignment) {
        case (.bottom, .start): return .bottomLeading
        case (.bottom, .center): return .bottom
        case (.bottom, .end): return .bottomTrailing
        case (.left, .start): return .topLeading
        case (.left, .center): return .leading
        case (.left, .end): return .bottomLeading
        case (.right, .start): return .topTrailing
        case (.right, .center): return .trailing
        case (.right, .end): return .bottomTrailing
        }
    }

    private var pillOuterPaddingEdge: Edge.Set {
        switch (position, preferences.dockAlignment) {
        case (.bottom, .start): return [.bottom, .leading]
        case (.bottom, .center): return .bottom
        case (.bottom, .end): return [.bottom, .trailing]
        case (.left, .start): return [.leading, .top]
        case (.left, .center): return .leading
        case (.left, .end): return [.leading, .bottom]
        case (.right, .start): return [.trailing, .top]
        case (.right, .center): return .trailing
        case (.right, .end): return [.trailing, .bottom]
        }
    }

    // MARK: - Finder Drop Support

    private func handleExternalFileDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { rawItem, _ in
                let url: URL?
                if let data = rawItem as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let directURL = rawItem as? URL {
                    url = directURL
                } else {
                    url = nil
                }

                guard let url, url.pathExtension.lowercased() == "app" else { return }
                Task { @MainActor in
                    if preferences.dockMode != .custom {
                        preferences.dockMode = .custom
                    }
                    _ = dockManager.addCustomApplication(from: url)
                }
            }
        }
        return accepted
    }

    // MARK: - Dock Options Context Menu (Divider / Background)

    private func buildDockOptionsMenu() -> NSMenu {
        let menu = NSMenu(title: "DualDock")
        menu.autoenablesItems = false

        let magTitle = preferences.magnificationEnabled ? "Turn Magnification Off" : "Turn Magnification On"
        let magItem = DockMenuItem(title: magTitle, action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
        magItem.handler = {
            preferences.magnificationEnabled.toggle()
        }
        magItem.target = DockContextMenuTarget.shared
        menu.addItem(magItem)

        let sizeMenuItem = NSMenuItem(title: "Dock Size", action: nil, keyEquivalent: "")
        let sizeSubmenu = NSMenu(title: "Dock Size")
        for preset: (String, Double) in [("Small (36 pt)", 36), ("Medium (52 pt)", 52), ("Large (68 pt)", 68), ("Extra Large (84 pt)", 84)] {
            let entry = DockMenuItem(title: preset.0, action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
            entry.state = abs(preferences.iconSize - preset.1) < 3 ? .on : .off
            entry.handler = {
                preferences.iconSize = preset.1
            }
            entry.target = DockContextMenuTarget.shared
            sizeSubmenu.addItem(entry)
        }
        sizeMenuItem.submenu = sizeSubmenu
        menu.addItem(sizeMenuItem)

        let posMenuItem = NSMenuItem(title: "Position on Screen", action: nil, keyEquivalent: "")
        let posSubmenu = NSMenu(title: "Position on Screen")
        for pos in DockPosition.allCases {
            let entry = DockMenuItem(title: pos.title, action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
            entry.state = (preferences.dockPosition == pos) ? .on : .off
            entry.handler = {
                preferences.dockPosition = pos
            }
            entry.target = DockContextMenuTarget.shared
            posSubmenu.addItem(entry)
        }
        posMenuItem.submenu = posSubmenu
        menu.addItem(posMenuItem)

        menu.addItem(.separator())

        for mode in DockMode.allCases {
            let modeItem = DockMenuItem(title: mode.title, action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
            modeItem.state = (preferences.dockMode == mode) ? .on : .off
            modeItem.handler = {
                preferences.dockMode = mode
                if mode == .mirror {
                    dockManager.refreshNativeDock()
                } else {
                    dockManager.rebuildUnpinnedRunningItems()
                }
            }
            modeItem.target = DockContextMenuTarget.shared
            menu.addItem(modeItem)
        }

        let addAppsItem = DockMenuItem(title: "Customize & Add Applications…", action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
        addAppsItem.handler = {
            preferences.dockMode = .custom
            onOpenSettings(.applications)
        }
        addAppsItem.target = DockContextMenuTarget.shared
        menu.addItem(addAppsItem)

        menu.addItem(.separator())

        let settingsItem = DockMenuItem(title: "DualDock Appearance & Settings…", action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
        settingsItem.handler = {
            onOpenSettings(.appearance)
        }
        settingsItem.target = DockContextMenuTarget.shared
        menu.addItem(settingsItem)

        return menu
    }

    // MARK: - App Icon Context Menu

    private func buildContextMenu(for item: DockItem) -> NSMenu {
        let menu = NSMenu(title: item.displayName)
        menu.autoenablesItems = false

        let runningApp = dockManager.runningApp(for: item)

        let openItem = DockMenuItem(title: "Open", action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
        openItem.isEnabled = item.isAvailable || runningApp != nil
        openItem.handler = {
            dockManager.handlePrimaryClick(on: item)
        }
        openItem.target = DockContextMenuTarget.shared
        menu.addItem(openItem)

        let showFinderItem = DockMenuItem(title: "Show in Finder", action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
        showFinderItem.isEnabled = dockManager.applicationManager.resolvedApplicationPath(for: item) != nil
        showFinderItem.handler = {
            dockManager.showInFinder(item)
        }
        showFinderItem.target = DockContextMenuTarget.shared
        menu.addItem(showFinderItem)

        if let runningApp, !runningApp.isTerminated {
            menu.addItem(.separator())

            let hideTitle = runningApp.isHidden ? "Show" : "Hide"
            let hideItem = DockMenuItem(title: hideTitle, action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
            hideItem.handler = {
                if runningApp.isHidden {
                    dockManager.unhideApp(item)
                } else {
                    dockManager.hideApp(item)
                }
            }
            hideItem.target = DockContextMenuTarget.shared
            menu.addItem(hideItem)

            let quitItem = DockMenuItem(title: "Quit", action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
            quitItem.handler = {
                dockManager.quitApp(item)
            }
            quitItem.target = DockContextMenuTarget.shared
            menu.addItem(quitItem)
        }

        if !item.isPinned {
            menu.addItem(.separator())
            let keepItem = DockMenuItem(title: "Keep in Dock", action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
            keepItem.handler = {
                dockManager.pinRunningAppToCustomDock(item)
            }
            keepItem.target = DockContextMenuTarget.shared
            menu.addItem(keepItem)
        } else if preferences.dockMode == .custom {
            menu.addItem(.separator())
            let removeItem = DockMenuItem(title: "Remove from Dock", action: #selector(DockContextMenuTarget.handleAction(_:)), keyEquivalent: "")
            removeItem.handler = {
                dockManager.removeCustomItem(item)
            }
            removeItem.target = DockContextMenuTarget.shared
            menu.addItem(removeItem)
        }

        return menu
    }
}

private final class DockMenuItem: NSMenuItem {
    var handler: (() -> Void)?
}

@MainActor
private final class DockContextMenuTarget: NSObject {
    static let shared = DockContextMenuTarget()

    @objc func handleAction(_ sender: NSMenuItem) {
        (sender as? DockMenuItem)?.handler?()
    }
}

private struct DockItemDropDelegate: DropDelegate {
    let targetItem: DockItem
    @Binding var draggedItemID: UUID?
    let dockManager: DockManager

    func dropEntered(info: DropInfo) {
        guard let draggedID = draggedItemID,
              draggedID != targetItem.id else { return }

        let items = dockManager.pinnedItems
        guard let fromIndex = items.firstIndex(where: { $0.id == draggedID }),
              let toIndex = items.firstIndex(where: { $0.id == targetItem.id }) else {
            return
        }

        let dest = toIndex > fromIndex ? toIndex + 1 : toIndex
        dockManager.moveCustomItem(from: fromIndex, to: dest)
    }

    func performDrop(info: DropInfo) -> Bool {
        if let draggedID = draggedItemID,
           dockManager.pinnedItems.contains(where: { $0.id == draggedID }) {
            draggedItemID = nil
            return true
        }
        draggedItemID = nil

        let providers = info.itemProviders(for: [UTType.fileURL])
        guard !providers.isEmpty else { return false }
        let insertionIndex = dockManager.pinnedItems.firstIndex(where: { $0.id == targetItem.id })
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { rawItem, _ in
                let url: URL?
                if let data = rawItem as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let directURL = rawItem as? URL {
                    url = directURL
                } else {
                    url = nil
                }
                guard let url, url.pathExtension.lowercased() == "app" else { return }
                Task { @MainActor in
                    _ = dockManager.addCustomApplication(from: url, at: insertionIndex)
                }
            }
        }
        return true
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: draggedItemID != nil ? .move : .copy)
    }
}
