import Foundation

struct DockItem: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    var bundleIdentifier: String?
    var path: String
    var displayName: String
    var isPinned: Bool
    var isAvailable: Bool

    init(
        id: UUID = UUID(),
        bundleIdentifier: String? = nil,
        path: String,
        displayName: String,
        isPinned: Bool = true,
        isAvailable: Bool = true
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.path = path
        self.displayName = displayName
        self.isPinned = isPinned
        self.isAvailable = isAvailable
    }

    /// Canonical identifier used to deduplicate apps across Cryptex/symlink/case differences.
    var canonicalKey: String {
        if let bundleID = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           !bundleID.isEmpty {
            return "bundle:\(bundleID.lowercased())"
        }
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path.lowercased()
        return "path:\(standardized)"
    }

    var fileURL: URL {
        URL(fileURLWithPath: path)
    }
}
