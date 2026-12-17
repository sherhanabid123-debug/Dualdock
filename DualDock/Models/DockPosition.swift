import Foundation

enum DockPosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case bottom
    case left
    case right

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bottom: return "Bottom"
        case .left: return "Left"
        case .right: return "Right"
        }
    }

    var isHorizontal: Bool {
        self == .bottom
    }

    var symbolName: String {
        switch self {
        case .bottom: return "dock.rectangle"
        case .left: return "sidebar.left"
        case .right: return "sidebar.right"
        }
    }
}

enum DockAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case start
    case center
    case end

    var id: String { rawValue }

    func title(for position: DockPosition) -> String {
        switch (position, self) {
        case (.bottom, .start): return "Left"
        case (.bottom, .center): return "Center"
        case (.bottom, .end): return "Right"
        case (_, .start): return "Top"
        case (_, .center): return "Center"
        case (_, .end): return "Bottom"
        }
    }
}

enum DockBackgroundStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case systemGlass
    case frosted
    case tinted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .systemGlass: return "macOS Liquid Glass"
        case .frosted: return "Frosted Material"
        case .tinted: return "Subtle Tinted Glass"
        }
    }
}
