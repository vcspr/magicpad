import CoreGraphics
import Foundation

/// The glide after a two-finger flick, like the trackpad's.
public struct Momentum: Sendable {
    /// Below this speed (points per second) the glide stops.
    static let stopSpeed = 60.0
    /// Speed left after one second of gliding.
    static let keptPerSecond = 0.05

    public private(set) var vx: Double
    public private(set) var vy: Double

    public init(vx: Double, vy: Double) {
        self.vx = vx
        self.vy = vy
    }

    /// The scroll for the next `dt` seconds, or nil when the glide is over.
    public mutating func step(dt: Double) -> (dx: Double, dy: Double)? {
        guard hypot(vx, vy) >= Self.stopSpeed else { return nil }
        let delta = (dx: vx * dt, dy: vy * dt)
        let keep = pow(Self.keptPerSecond, dt)
        vx *= keep
        vy *= keep
        return delta
    }
}

/// Decides which scroll events to block. The Magic Mouse scrolls by itself when one finger slides;
/// MagicPad blocks that and makes its own scroll from two fingers.
public struct ScrollFilter: Sendable {
    /// How long after the last touch on the mouse its own scroll (and glide) can still arrive.
    public var window: Double

    public init(window: Double = 2.0) { self.window = window }

    public func shouldDrop(isOurs: Bool, isContinuous: Bool, now: Double,
                           lastMouseTouch: Double, lastTrackpadTouch: Double) -> Bool {
        if isOurs || !isContinuous { return false }  // ours, or a normal clicky scroll wheel
        if lastTrackpadTouch > lastMouseTouch { return false }  // the built-in trackpad is in use
        return now - lastMouseTouch <= window
    }
}

/// Keeps the pointer on a screen. Moving between screens is fine; leaving all of them is not.
public enum ScreenClamp {
    public static func clamp(_ point: CGPoint, from previous: CGPoint, screens: [CGRect]) -> CGPoint {
        if screens.contains(where: { $0.contains(point) }) { return point }
        guard let home = screens.first(where: { $0.contains(previous) }) ?? screens.first else { return point }
        return CGPoint(x: min(max(point.x, home.minX), home.maxX - 1),
                       y: min(max(point.y, home.minY), home.maxY - 1))
    }
}
