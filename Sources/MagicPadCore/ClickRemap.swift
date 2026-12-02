/// Turns a press with two fingers on the mouse into a right-click, like a trackpad.
/// The choice is made once, when the button goes down, and holds until it comes up,
/// so lifting a finger mid-press never turns a right-click back into a left one.
public struct ClickRemapper: Sendable {
    public var enabled: Bool
    private var leftIsRight = false

    public init(enabled: Bool = true) { self.enabled = enabled }

    public mutating func down(_ button: TapSide, fingersOnMouse: Int) -> TapSide {
        guard button == .left else { return button }  // macOS already decided it is a right-click
        leftIsRight = enabled && fingersOnMouse >= 2
        return leftIsRight ? .right : .left
    }

    public func dragged(_ button: TapSide) -> TapSide {
        button == .left && leftIsRight ? .right : button
    }

    public mutating func up(_ button: TapSide) -> TapSide {
        let result = dragged(button)
        if button == .left { leftIsRight = false }
        return result
    }
}
