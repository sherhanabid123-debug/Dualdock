import AppKit
import SwiftUI

struct HoveredIconBoundsKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

struct DockIconView: View {
    let item: DockItem
    let iconImage: NSImage
    let baseSize: CGFloat
    let scale: CGFloat
    let position: DockPosition
    let isRunning: Bool
    let showRunningIndicator: Bool
    let isHovered: Bool
    let animationsEnabled: Bool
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

        iconContent(indicatorColor: indicatorColor)
            .zIndex(isHovered ? 50 : 0)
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
            .anchorPreference(key: HoveredIconBoundsKey.self, value: .bounds) { anchor in
                isHovered ? anchor : nil
            }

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
}

/// Native macOS Dock hover label with an integrated speech-bubble pointer aimed at the hovered icon.
struct DockTooltipLabel: View {
    let title: String
    let position: DockPosition
    let reduceTransparency: Bool

    @Environment(\.colorScheme) private var colorScheme

    private let pointerSize: CGFloat = 6

    var body: some View {
        let shape = DockTooltipBubbleShape(position: position, pointerSize: pointerSize, cornerRadius: 11)

        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .padding(pointerPaddingEdge, pointerSize)
            .background {
                if reduceTransparency {
                    shape.fill(colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.94))
                } else {
                    shape.fill(.regularMaterial)
                }
            }
            .overlay {
                shape.stroke(
                    colorScheme == .dark ? Color.white.opacity(0.20) : Color.black.opacity(0.12),
                    lineWidth: 0.75
                )
            }
            .shadow(color: .black.opacity(0.26), radius: 8, x: 0, y: 3)
    }

    private var pointerPaddingEdge: Edge.Set {
        switch position {
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }
}

private struct DockTooltipBubbleShape: Shape {
    let position: DockPosition
    let pointerSize: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let bubbleRect: CGRect
        switch position {
        case .bottom:
            bubbleRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: max(1, rect.height - pointerSize))
        case .left:
            bubbleRect = CGRect(x: rect.minX + pointerSize, y: rect.minY, width: max(1, rect.width - pointerSize), height: rect.height)
        case .right:
            bubbleRect = CGRect(x: rect.minX, y: rect.minY, width: max(1, rect.width - pointerSize), height: rect.height)
        }

        let r = min(cornerRadius, min(bubbleRect.width, bubbleRect.height) / 2)
        var path = Path()

        switch position {
        case .bottom:
            let tipX = bubbleRect.midX
            let halfBase = pointerSize * 1.15

            path.move(to: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.minY))
            path.addLine(to: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.minY))
            path.addArc(
                center: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.minY + r),
                radius: r,
                startAngle: .degrees(-90),
                endAngle: .degrees(0),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: bubbleRect.maxX, y: bubbleRect.maxY - r))
            path.addArc(
                center: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.maxY - r),
                radius: r,
                startAngle: .degrees(0),
                endAngle: .degrees(90),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: tipX + halfBase, y: bubbleRect.maxY))
            path.addLine(to: CGPoint(x: tipX, y: bubbleRect.maxY + pointerSize))
            path.addLine(to: CGPoint(x: tipX - halfBase, y: bubbleRect.maxY))
            path.addLine(to: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.maxY))
            path.addArc(
                center: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.maxY - r),
                radius: r,
                startAngle: .degrees(90),
                endAngle: .degrees(180),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: bubbleRect.minX, y: bubbleRect.minY + r))
            path.addArc(
                center: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.minY + r),
                radius: r,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
            path.closeSubpath()

        case .left:
            let tipY = bubbleRect.midY
            let halfBase = pointerSize * 1.15

            path.move(to: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.minY))
            path.addLine(to: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.minY))
            path.addArc(
                center: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.minY + r),
                radius: r,
                startAngle: .degrees(-90),
                endAngle: .degrees(0),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: bubbleRect.maxX, y: bubbleRect.maxY - r))
            path.addArc(
                center: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.maxY - r),
                radius: r,
                startAngle: .degrees(0),
                endAngle: .degrees(90),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.maxY))
            path.addArc(
                center: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.maxY - r),
                radius: r,
                startAngle: .degrees(90),
                endAngle: .degrees(180),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: bubbleRect.minX, y: tipY + halfBase))
            path.addLine(to: CGPoint(x: bubbleRect.minX - pointerSize, y: tipY))
            path.addLine(to: CGPoint(x: bubbleRect.minX, y: tipY - halfBase))
            path.addLine(to: CGPoint(x: bubbleRect.minX, y: bubbleRect.minY + r))
            path.addArc(
                center: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.minY + r),
                radius: r,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
            path.closeSubpath()

        case .right:
            let tipY = bubbleRect.midY
            let halfBase = pointerSize * 1.15

            path.move(to: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.minY))
            path.addLine(to: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.minY))
            path.addArc(
                center: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.minY + r),
                radius: r,
                startAngle: .degrees(-90),
                endAngle: .degrees(0),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: bubbleRect.maxX, y: tipY - halfBase))
            path.addLine(to: CGPoint(x: bubbleRect.maxX + pointerSize, y: tipY))
            path.addLine(to: CGPoint(x: bubbleRect.maxX, y: tipY + halfBase))
            path.addLine(to: CGPoint(x: bubbleRect.maxX, y: bubbleRect.maxY - r))
            path.addArc(
                center: CGPoint(x: bubbleRect.maxX - r, y: bubbleRect.maxY - r),
                radius: r,
                startAngle: .degrees(0),
                endAngle: .degrees(90),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.maxY))
            path.addArc(
                center: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.maxY - r),
                radius: r,
                startAngle: .degrees(90),
                endAngle: .degrees(180),
                clockwise: false
            )
            path.addLine(to: CGPoint(x: bubbleRect.minX, y: bubbleRect.minY + r))
            path.addArc(
                center: CGPoint(x: bubbleRect.minX + r, y: bubbleRect.minY + r),
                radius: r,
                startAngle: .degrees(180),
                endAngle: .degrees(270),
                clockwise: false
            )
            path.closeSubpath()
        }

        return path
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
