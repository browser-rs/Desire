import Foundation

/// Pixel-space render window. Quantized overscan avoids rebuilding clip trees
/// on every scroll pixel; retained selections keep active drag state alive.
nonisolated enum TimelineViewportCore {
    static func window(offset: Double, width: Double) -> ClosedRange<Double> {
        guard offset.isFinite, width.isFinite, width > 0 else { return 0...2048 }
        let bucket = 256.0
        let lower = max(0, floor(offset / bucket) * bucket - bucket)
        let upper = max(lower, ceil((max(0, offset) + width) / bucket) * bucket + bucket)
        return lower...upper
    }

    static func intersects(start: Double, duration: Double, pixelsPerSecond: Double,
                           window: ClosedRange<Double>) -> Bool {
        guard start.isFinite, duration.isFinite, pixelsPerSecond.isFinite,
              duration > 0, pixelsPerSecond > 0 else { return false }
        let left = start * pixelsPerSecond
        let right = left + max(20, duration * pixelsPerSecond)
        return left <= window.upperBound && right >= window.lowerBound
    }
}
