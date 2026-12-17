import CoreGraphics
import Foundation

struct DisplayInfo: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let directDisplayID: UInt32
    let name: String
    let frame: CGRect
    let visibleFrame: CGRect
    let backingScaleFactor: CGFloat
    let isMain: Bool
    let isBuiltIn: Bool
    let isConnected: Bool

    var resolutionDescription: String {
        let width = Int(frame.width.rounded())
        let height = Int(frame.height.rounded())
        if backingScaleFactor > 1.0 {
            return "\(width) × \(height) (Retina \(Int(backingScaleFactor))x)"
        }
        return "\(width) × \(height)"
    }

    var badgeText: String {
        if isBuiltIn {
            return "Built-in"
        }
        return "External"
    }
}
