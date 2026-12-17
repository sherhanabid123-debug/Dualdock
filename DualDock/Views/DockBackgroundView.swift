import AppKit
import SwiftUI

/// Native macOS Dock backdrop using Liquid Glass (`NSGlassEffectView`) on macOS 26+
/// with automatic fallback to `NSVisualEffectView` or opaque adaptive surface for Reduce Transparency.
struct DockBackgroundView: NSViewRepresentable {
    let style: DockBackgroundStyle
    let cornerRadius: CGFloat
    let opacity: Double
    let reduceTransparency: Bool

    @Environment(\.colorScheme) private var colorScheme

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        container.layer?.masksToBounds = false
        updateBackdrop(in: container)
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        updateBackdrop(in: nsView)
    }

    private func updateBackdrop(in container: NSView) {
        if reduceTransparency {
            configureOpaqueBackdrop(in: container)
            return
        }

        if #available(macOS 26.0, *), style != .frosted {
            configureGlassBackdrop(in: container)
        } else {
            configureVisualEffectBackdrop(in: container)
        }
    }

    @available(macOS 26.0, *)
    private func configureGlassBackdrop(in container: NSView) {
        let glassView: NSGlassEffectView
        if let existing = container.subviews.first as? NSGlassEffectView {
            glassView = existing
        } else {
            container.subviews.forEach { $0.removeFromSuperview() }
            glassView = NSGlassEffectView(frame: container.bounds)
            glassView.autoresizingMask = [.width, .height]
            container.addSubview(glassView)
        }

        glassView.cornerRadius = cornerRadius
        glassView.style = .regular
        glassView.alphaValue = CGFloat(opacity)

        if style == .tinted {
            let tintAlpha: CGFloat = colorScheme == .dark ? 0.18 : 0.14
            glassView.tintColor = NSColor.controlAccentColor.withAlphaComponent(tintAlpha)
        } else {
            glassView.tintColor = nil
        }

        if #available(macOS 27.0, *) {
            glassView.effectIsInteractive = false
        }
    }

    private func configureVisualEffectBackdrop(in container: NSView) {
        let effectView: NSVisualEffectView
        if let existing = container.subviews.first as? NSVisualEffectView {
            effectView = existing
        } else {
            container.subviews.forEach { $0.removeFromSuperview() }
            effectView = NSVisualEffectView(frame: container.bounds)
            effectView.autoresizingMask = [.width, .height]
            container.addSubview(effectView)
        }

        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = cornerRadius
        effectView.layer?.cornerCurve = .continuous
        effectView.layer?.masksToBounds = true
        effectView.alphaValue = CGFloat(opacity)
    }

    private func configureOpaqueBackdrop(in container: NSView) {
        let solidView: NSView
        if let existing = container.subviews.first,
           !(existing is NSVisualEffectView) {
            solidView = existing
        } else {
            container.subviews.forEach { $0.removeFromSuperview() }
            solidView = NSView(frame: container.bounds)
            solidView.autoresizingMask = [.width, .height]
            solidView.wantsLayer = true
            container.addSubview(solidView)
        }

        let fillColor: NSColor = colorScheme == .dark
            ? NSColor(calibratedWhite: 0.14, alpha: 0.96)
            : NSColor(calibratedWhite: 0.92, alpha: 0.96)
        solidView.layer?.backgroundColor = fillColor.cgColor
        solidView.layer?.cornerRadius = cornerRadius
        solidView.layer?.cornerCurve = .continuous
        solidView.layer?.masksToBounds = true
    }
}
