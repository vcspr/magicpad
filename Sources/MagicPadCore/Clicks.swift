import CoreGraphics
import Foundation

/// A real click on the Magic Mouse also puts a finger on the surface. That must not click twice.
public enum TapGuard {
    /// The real click can arrive a moment before the touch is reported.
    static let earlyMargin = 0.05

    public static func shouldClick(touchBegan: Double, lastPhysicalClick: Double) -> Bool {
        lastPhysicalClick < touchBegan - earlyMargin
    }
}

/// Counts taps into single, double and triple clicks, like a real button.
public struct ClickCounter: Sendable {
    /// The system double-click time.
    public var interval: Double
    /// Taps further apart than this (screen points) start a new count.
    static let maxDistance = 8.0

    private var lastSide: TapSide?
    private var lastPoint = CGPoint.zero
    private var lastTime = -Double.infinity
    private var count = 0

    public init(interval: Double) { self.interval = interval }

    /// Returns the click count for this tap: 1, 2, 3...
    public mutating func click(_ side: TapSide, at point: CGPoint, time: Double) -> Int {
        let close = hypot(point.x - lastPoint.x, point.y - lastPoint.y) <= Self.maxDistance
        if side == lastSide, close, time - lastTime <= interval {
            count += 1
        } else {
            count = 1
        }
        lastSide = side
        lastPoint = point
        lastTime = time
        return count
    }
}
