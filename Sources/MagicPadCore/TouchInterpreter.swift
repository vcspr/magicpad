import Foundation

/// Size of the touch surface in millimetres. Positions arrive as 0...1, so this turns them into real distance.
public struct SurfaceSize: Sendable, Equatable {
    public var widthMM: Double
    public var heightMM: Double
    public init(widthMM: Double, heightMM: Double) {
        self.widthMM = widthMM
        self.heightMM = heightMM
    }
}

public struct Settings: Sendable, Equatable {
    /// 1 is normal. 2 moves the pointer twice as far.
    public var pointerSpeed: Double
    /// 1 is normal. 2 scrolls twice as far.
    public var scrollSpeed: Double
    /// true: content follows your fingers, like the trackpad default.
    public var naturalScroll: Bool
    /// Swap up and down, in case the surface reports y the other way.
    public var flipY: Bool
    /// A quick one-finger tap clicks.
    public var tapToClick: Bool
    /// Off by default: a quick two-finger tap right-clicks. Off because touching with two fingers
    /// to stop a glide looks the same. Right-click is a two-finger press instead (ClickRemapper).
    public var twoFingerTapRightClick: Bool
    /// Older behaviour, off by default: a one-finger tap on the right half right-clicks.
    public var rightHalfClick: Bool

    public init(pointerSpeed: Double = 1, scrollSpeed: Double = 1, naturalScroll: Bool = true, flipY: Bool = false,
                tapToClick: Bool = true, twoFingerTapRightClick: Bool = false, rightHalfClick: Bool = false) {
        self.pointerSpeed = pointerSpeed
        self.scrollSpeed = scrollSpeed
        self.naturalScroll = naturalScroll
        self.flipY = flipY
        self.tapToClick = tapToClick
        self.twoFingerTapRightClick = twoFingerTapRightClick
        self.rightHalfClick = rightHalfClick
    }
}

/// One finger on the surface. x and y run 0...1; y grows toward the front of the mouse.
public struct Touch: Sendable, Equatable {
    public var id: Int32
    public var x: Double
    public var y: Double
    public init(id: Int32, x: Double, y: Double) {
        self.id = id
        self.x = x
        self.y = y
    }

    /// MultitouchSupport finger states: 3 = make touch, 4 = touching. The rest are hover, lift or linger.
    public static func isContact(state: Int32) -> Bool { state == 3 || state == 4 }
}

public enum ScrollPhase: Sendable, Equatable { case began, changed }

/// Which half of the mouse was tapped. Left half = left click, right half = right click.
public enum TapSide: Sendable, Equatable { case left, right }

public enum TouchOutput: Sendable, Equatable {
    case none
    /// Move the pointer by this many screen points (y grows downward).
    case move(dx: Double, dy: Double)
    /// Scroll the content by this many points. Positive dy moves content down.
    case scroll(dx: Double, dy: Double, phase: ScrollPhase)
    /// Fingers left while scrolling. Velocity is in points per second, for the glide.
    case scrollEnded(vx: Double, vy: Double)
    /// One finger touched and lifted quickly without sliding.
    case tap(TapSide)
}

/// Turns raw touch frames into pointer moves and scrolls, like a trackpad:
/// one finger moves the pointer, two fingers scroll.
public struct TouchInterpreter: Sendable {
    /// A finger must travel this far before anything happens. Stops wobble while clicking.
    static let deadZoneMM = 0.8
    static let pointerPointsPerMM = 12.0
    static let scrollPointsPerMM = 10.0
    /// Faster slides travel further: +1x for every 80 mm/s, up to 4x.
    static let boostPerMMPerSecond = 1.0 / 80.0
    static let maxBoost = 4.0
    /// A tap is a touch shorter than this (seconds).
    static let maxTapDuration = 0.25

    public var surface: SurfaceSize
    public var settings: Settings
    /// True while a scroll glide is running. A touch that starts then only stops the glide.
    public var glideActive = false

    private var ids: [Int32] = []
    private var anchor = (x: 0.0, y: 0.0)
    private var last: (x: Double, y: Double)?
    private var lastTime = 0.0
    private var pastDeadZone = false
    private var scrolling = false
    private var velocity = (x: 0.0, y: 0.0)
    private var tapCandidate = false
    private var touchStart = 0.0
    private var maxFingers = 0
    private var landedOnRight = false

    public init(surface: SurfaceSize, settings: Settings = Settings()) {
        self.surface = surface
        self.settings = settings
    }

    public mutating func process(_ touches: [Touch], at time: Double) -> TouchOutput {
        let newIDs = touches.map(\.id).sorted()
        if newIDs != ids {
            return fingersChanged(touches, ids: newIDs, at: time)
        }
        guard touches.count == 1 || touches.count == 2, let previous = last else { return .none }

        let now = centroidMM(touches)
        let dt = max(time - lastTime, 0.001)
        lastTime = time
        last = now

        if !pastDeadZone {
            guard hypot(now.x - anchor.x, now.y - anchor.y) >= Self.deadZoneMM else { return .none }
            pastDeadZone = true
            tapCandidate = false  // it slid, so it is not a tap
        }

        let dxMM = now.x - previous.x
        let dyMM = now.y - previous.y
        if dxMM == 0 && dyMM == 0 { return .none }  // finger resting: nothing to send
        let speed = hypot(dxMM, dyMM) / dt
        let boost = min(Self.maxBoost, 1 + speed * Self.boostPerMMPerSecond)
        let ySign = settings.flipY ? 1.0 : -1.0  // surface y grows forward, screen y grows down

        if touches.count == 1 {
            let gain = Self.pointerPointsPerMM * settings.pointerSpeed * boost
            return .move(dx: dxMM * gain, dy: ySign * dyMM * gain)
        }

        let gain = Self.scrollPointsPerMM * settings.scrollSpeed * boost
        let direction = settings.naturalScroll ? 1.0 : -1.0
        let dx = direction * dxMM * gain
        let dy = direction * ySign * dyMM * gain
        let phase: ScrollPhase = scrolling ? .changed : .began
        scrolling = true
        velocity = (0.5 * velocity.x + 0.5 * dx / dt, 0.5 * velocity.y + 0.5 * dy / dt)
        return .scroll(dx: dx, dy: dy, phase: phase)
    }

    /// A finger landed or lifted. Start fresh so the pointer never jumps.
    private mutating func fingersChanged(_ touches: [Touch], ids newIDs: [Int32], at time: Double) -> TouchOutput {
        var output: TouchOutput = scrolling ? .scrollEnded(vx: velocity.x, vy: velocity.y) : .none
        if newIDs.isEmpty, tapCandidate, time - touchStart <= Self.maxTapDuration, let side = tapClick() {
            output = .tap(side)
        }
        if ids.isEmpty, !touches.isEmpty {
            // A fresh touch: one or two fingers might be a tap.
            // A touch that stops a glide is never a tap.
            tapCandidate = touches.count <= 2 && !glideActive
            touchStart = time
            maxFingers = touches.count
            landedOnRight = touches.count == 1 && touches[0].x >= 0.5
        } else if !touches.isEmpty {
            // A finger joined or left during the touch.
            maxFingers = max(maxFingers, touches.count)
            if touches.count > 2 { tapCandidate = false }
        } else {
            tapCandidate = false  // all fingers lifted
        }
        ids = newIDs
        scrolling = false
        pastDeadZone = false
        velocity = (0, 0)
        lastTime = time
        if touches.count == 1 || touches.count == 2 {
            let c = centroidMM(touches)
            anchor = c
            last = c
        } else {
            last = nil
        }
        return output
    }

    /// Which click a finished tap makes, or nil if that kind of tap is switched off.
    private func tapClick() -> TapSide? {
        switch maxFingers {
        case 1:
            guard settings.tapToClick else { return nil }
            return settings.rightHalfClick && landedOnRight ? .right : .left
        case 2:
            return settings.twoFingerTapRightClick ? .right : nil
        default:
            return nil
        }
    }

    private func centroidMM(_ touches: [Touch]) -> (x: Double, y: Double) {
        let n = Double(touches.count)
        let x = touches.reduce(0) { $0 + $1.x } / n
        let y = touches.reduce(0) { $0 + $1.y } / n
        return (x * surface.widthMM, y * surface.heightMM)
    }
}
