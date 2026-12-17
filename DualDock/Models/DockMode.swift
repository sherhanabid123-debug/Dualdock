import Foundation

enum DockMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case mirror
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mirror: return "Mirror Native Dock"
        case .custom: return "Custom Dock"
        }
    }

    var subtitle: String {
        switch self {
        case .mirror:
            return "Read-only mirror of the pinned applications in your macOS Dock."
        case .custom:
            return "Independent collection of applications for your secondary display."
        }
    }
}
