import CoreGraphics
import Foundation

/// Option B: ignore the Magic Mouse body moving. macOS moves the pointer before any app sees the
/// movement, so MagicPad remembers the last good spot and puts the pointer back there.
public struct PointerPin: Sendable {
    /// A move this soon after a trackpad touch came from the trackpad, so it is allowed.
    static let trackpadWindow = 0.15

    /// The last spot the pointer was put by a finger (MagicPad or the trackpad).
    public private(set) var position: CGPoint?

    public init() {}

    /// True when the move came from pushing the mouse body (not MagicPad, not the trackpad).
    public static func isMouseBodyMove(isOurs: Bool, now: Double, lastTrackpadTouch: Double) -> Bool {
        !isOurs && now - lastTrackpadTouch > trackpadWindow
    }

    /// A good move: MagicPad's own, or the trackpad's.
    public mutating func moved(to point: CGPoint) { position = point }

    /// The mouse body moved the pointer. Returns where to put it back, or nil if no spot is known yet
    /// (then the current spot becomes the pin).
    public mutating func restorePoint(current: CGPoint) -> CGPoint? {
        guard let position else {
            self.position = current
            return nil
        }
        return position
    }

    /// Start fresh, for example when the feature is switched on again.
    public mutating func forget() { position = nil }
}
