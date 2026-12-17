import CoreGraphics
import Foundation

struct MagnificationCalculator: Sendable {
    /// Computes individual scale factors for icons along the Dock axis using a smooth cosine falloff.
    /// Returns an array of scale multipliers (>= 1.0) matching `itemCount`.
    static func scales(
        itemCount: Int,
        hoveredPosition: CGFloat?,
        baseStride: CGFloat,
        intensity: Double,
        isEnabled: Bool
    ) -> [CGFloat] {
        guard itemCount > 0 else { return [] }
        guard isEnabled, let cursor = hoveredPosition, baseStride > 0 else {
            return Array(repeating: 1.0, count: itemCount)
        }

        // Peak boost scales smoothly up to 2.0x at 100% intensity.
        let clampedIntensity = min(max(intensity, 0.0), 1.0)
        let maxBoost = CGFloat(clampedIntensity * 1.0)
        let influenceRadius = baseStride * 2.35

        var result: [CGFloat] = []
        result.reserveCapacity(itemCount)

        for index in 0..<itemCount {
            let center = (CGFloat(index) + 0.5) * baseStride
            let distance = abs(cursor - center)
            if distance >= influenceRadius {
                result.append(1.0)
            } else {
                // Raised cosine bell: 1.0 at center, smoothly tapering to 0.0 at influenceRadius.
                let normalized = distance / influenceRadius
                let factor = 0.5 * (1.0 + cos(normalized * .pi))
                result.append(1.0 + maxBoost * factor)
            }
        }

        return result
    }
}
