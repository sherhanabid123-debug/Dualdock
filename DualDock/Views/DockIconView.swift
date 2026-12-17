import AppKit
import SwiftUI

struct DockIconView: View {
    let item: DockItem
    let iconImage: NSImage
    let baseSize: CGFloat
    let scale: CGFloat
    let position: DockPosition
    let isRunning: Bool
    let showRunningIndicator: Bool
    let isHovered: Bool
    let showHoverLabel: Bool
    let animationsEnabled: Bool
    let reduceTransparency: Bool
    let onPrimaryClick: () -> Void
    let onBuildContextMenu: () -> NSMenu
    let onContextMenuWillOpen: () -> Void
    let onContextMenuDidClose: () -> Void

    @State private var isPressed = false
    @Environment(\.colorScheme) private var colorScheme

    private var renderedSize: CGFloat {
        baseSize * scale
    }

    var body: some View {
        let indicatorColor = colorScheme == .dark
            ? Color.white.opacity(0.88)
            : Color.black.opacity(0.75)

        ZStack {
            iconContent(indicatorColor: indicatorColor)
        }
        .overlay(alignment: tooltipOverlayAlignment) {
            if isHovered && showHoverLabel {
                DockTooltipLabel(
                    title: item.displayName,
                    position: position,
                    reduceTransparency: reduceTransparency
                )
                .fixedSize()
                .allowsHitTesting(false)
                .modifier(TooltipPositionAlignment(position: position, extraLift: max(0, renderedSize - baseSize)))
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }
        }
        .overlay {
            RightClickMenuBridge(
                onBuildContextMenu: onBuildContextMenu,
                onMenuWillOpen: onContextMenuWillOpen,
                onMenuDidClose: onContextMenuDidClose
            )
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if animationsEnabled {
                withAnimation(.easeOut(duration: 0.08)) {
                    isPressed = true
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(90))
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                        isPressed = false
                    }
                }
            }
            onPrimaryClick()
        }
        .accessibilityLabel(Text(item.displayName))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func iconContent(indicatorColor: Color) -> some View {
        let iconView = Image(nsImage: iconImage)
            .resizable()
            .interpolation(.high)
            .antialiased(true)
            .aspectRatio(contentMode: .fit)
            .frame(width: renderedSize, height: renderedSize)
            .scaleEffect(isPressed ? 0.90 : 1.0)
            .opacity(item.isAvailable ? 1.0 : 0.45)
            .shadow(color: .black.opacity(0.18), radius: 3, x: 0, y: 1.5)

        let dot = Circle()
            .fill(indicatorColor)
            .frame(width: 4, height: 4)
            .opacity(isRunning && showRunningIndicator ? 1.0 : 0.0)

        switch position {
        case .bottom:
            VStack(spacing: 3) {
                iconView
                dot
            }
            .frame(width: renderedSize, height: baseSize + 7, alignment: .bottom)
        case .left:
            HStack(spacing: 3) {
                dot
                iconView
            }
            .frame(width: baseSize + 7, height: renderedSize, alignment: .leading)
        case .right:
            HStack(spacing: 3) {
                iconView
                dot
            }
            .frame(width: baseSize + 7, height: renderedSize, alignment: .trailing)
        }
    }

    private var tooltipOverlayAlignment: Alignment {
        switch position {
        case .bottom: return .top
        case .left: return .trailing
        case .right: return .leading
        }
    }
}

private struct TooltipPositionAlignment: ViewModifier {
    let position: DockPosition
    let extraLift: CGFloat

    func body(content: Content) -> some View {
        switch position {
        case .bottom:
            content.alignmentGuide(.top) { d in
                d[.bottom] + 10 + extraLift
            }
        case .left:
            content.alignmentGuide(.trailing) { d in
                d[.leading] - 12 - extraLift
            }
        case .right:
            content.alignmentGuide(.leading) { d in
                d[.trailing] + 12 + extraLift
            }
        }
    }
}

private struct DockTooltipLabel: View {
    let title: String
    let position: DockPosition
    let reduceTransparency: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(title)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if reduceTransparency {
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.94))
                } else {
                    Capsule(style: .continuous)
                        .fill(.regularMaterial)
                }
            }
            .overlay {
                Capsule(style: .continuous)
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.10),
                        lineWidth: 0.75
                    )
            }
            .shadow(color: .black.opacity(0.20), radius: 6, x: 0, y: 3)
    }
}

/// Bridges right-click (`rightMouseDown`) directly to a native `NSMenu` with `NSMenuDelegate`,
/// leaving left-clicks and drags untouched for SwiftUI.
struct RightClickMenuBridge: NSViewRepresentable {
    let onBuildContextMenu: () -> NSMenu
    let onMenuWillOpen: () -> Void
    let onMenuDidClose: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onMenuWillOpen: onMenuWillOpen, onMenuDidClose: onMenuDidClose)
    }

    func makeNSView(context: Context) -> RightClickInterceptorView {
        let view = RightClickInterceptorView()
        view.coordinator = context.coordinator
        view.onBuildContextMenu = onBuildContextMenu
        return view
    }

    func updateNSView(_ nsView: RightClickInterceptorView, context: Context) {
        context.coordinator.onMenuWillOpen = onMenuWillOpen
        context.coordinator.onMenuDidClose = onMenuDidClose
        nsView.onBuildContextMenu = onBuildContextMenu
    }

    final class Coordinator: NSObject, NSMenuDelegate {
        var onMenuWillOpen: () -> Void
        var onMenuDidClose: () -> Void

        init(onMenuWillOpen: @escaping () -> Void, onMenuDidClose: @escaping () -> Void) {
            self.onMenuWillOpen = onMenuWillOpen
            self.onMenuDidClose = onMenuDidClose
        }

        func menuWillOpen(_ menu: NSMenu) {
            onMenuWillOpen()
        }

        func menuDidClose(_ menu: NSMenu) {
            onMenuDidClose()
        }
    }

    final class RightClickInterceptorView: NSView {
        weak var coordinator: Coordinator?
        var onBuildContextMenu: (() -> NSMenu)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            switch event.type {
            case .rightMouseDown, .rightMouseUp:
                return super.hitTest(point)
            case .leftMouseDown where event.modifierFlags.contains(.control):
                return super.hitTest(point)
            default:
                return nil
            }
        }

        override func rightMouseDown(with event: NSEvent) {
            presentMenu(with: event)
        }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) {
                presentMenu(with: event)
            } else {
                super.mouseDown(with: event)
            }
        }

        private func presentMenu(with event: NSEvent) {
            guard let menu = onBuildContextMenu?() else { return }
            menu.delegate = coordinator
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}
