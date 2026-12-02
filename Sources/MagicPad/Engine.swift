import AppKit
import CMultitouch
import MagicPadCore

/// Magic Mouse family IDs from MultitouchSupport (112 = Magic Mouse 2, 113 = USB-C Magic Mouse).
private let magicMouseFamilies: Set<Int32> = [112, 113]

/// Called by MultitouchSupport on its own thread for every touch frame of every device.
private let frameCallback: MTFrameCallback = { device, fingers, count, timestamp, _ in
    Engine.shared.handleFrame(device: device, fingers: fingers, count: count, timestamp: timestamp)
    return 0
}

/// Sees every scroll event before apps do, so the mouse's own scroll can be blocked.
private let tapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        Engine.shared.reenableTap()
        return Unmanaged.passUnretained(event)
    }
    switch type {
    case .scrollWheel:
        return Engine.shared.shouldDrop(event) ? nil : Unmanaged.passUnretained(event)
    case .leftMouseDown, .rightMouseDown:
        Engine.shared.noteClick(event)  // a real button press
        Engine.shared.remapClick(event)
        return Unmanaged.passUnretained(event)
    case .leftMouseUp, .rightMouseUp:
        Engine.shared.remapClick(event)
        return Unmanaged.passUnretained(event)
    default:  // pointer moves and drags
        if Engine.shared.blockBodyMove(event) { return nil }
        Engine.shared.remapClick(event)  // a drag during a two-finger press is a right-drag
        return Unmanaged.passUnretained(event)
    }
}

final class Engine {
    static let shared = Engine()
    /// Stamped on every event MagicPad posts, so the filter never blocks our own scroll.
    static let marker: Int64 = 0x4D50_4144  // "MPAD"

    // Shared between threads. Guarded by `lock`.
    private let lock = NSLock()
    private var mouseKeys: Set<UInt> = []
    private var surface = SurfaceSize(widthMM: 51.52, heightMM: 90.56)
    private var lastMouseTouch = -Double.infinity
    private var lastTrackpadTouch = -Double.infinity
    private var enabledFlag = true
    private var settingsValue = Settings()
    private var mouseTouching = false
    private var mouseTouchBegan = -Double.infinity
    private var lastPhysicalClick = -Double.infinity
    private var pinOn = true
    private var pin = PointerPin()
    private var mouseFingers = 0
    private var remapper = ClickRemapper()

    // Used only on `queue`.
    private let queue = DispatchQueue(label: "magicpad.events", qos: .userInteractive)
    private var interpreter = TouchInterpreter(surface: SurfaceSize(widthMM: 51.52, heightMM: 90.56))
    private var momentum: Momentum?
    private var momentumTimer: DispatchSourceTimer?
    private var momentumStarted = false
    private var scrollRemainder = (x: 0.0, y: 0.0)
    private var clickCounter = ClickCounter(interval: NSEvent.doubleClickInterval)
    /// Wait this long before a tap clicks, so a real click that comes with it can cancel it.
    private let tapDelay = 0.06
    private let source: CGEventSource? = {
        let s = CGEventSource(stateID: .hidSystemState)
        s?.localEventsSuppressionInterval = 0  // never freeze the real mouse after we post
        return s
    }()

    // Used only on the main thread.
    private var deviceList: CFArray?
    private var startedDevices: [MTDeviceRef] = []
    private var deviceIDs: Set<UInt64> = []
    private var tap: CFMachPort?
    private let filter = ScrollFilter(window: 2.0)

    var logging = false
    /// Tells the menu whether a Magic Mouse is connected.
    var onMouseFound: ((Bool) -> Void)?

    var enabled: Bool {
        get { lock.withLock { enabledFlag } }
        set { lock.withLock { enabledFlag = newValue } }
    }

    /// Option B: ignore the mouse body moving.
    /// A press with two fingers on the mouse right-clicks.
    var twoFingerClick: Bool {
        get { lock.withLock { remapper.enabled } }
        set { lock.withLock { remapper.enabled = newValue } }
    }

    var ignoreBodyMove: Bool {
        get { lock.withLock { pinOn } }
        set {
            lock.withLock {
                if newValue && !pinOn { pin.forget() }
                pinOn = newValue
            }
        }
    }

    var settings: Settings {
        get { lock.withLock { settingsValue } }
        set { lock.withLock { settingsValue = newValue } }
    }

    // MARK: Devices (main thread)

    /// Finds touch devices and starts listening. Safe to call often: it only restarts when the set changed.
    func refreshDevices(force: Bool = false) {
        guard mt_load(), let list = mt_copy_devices() else {
            onMouseFound?(false)
            return
        }
        var devices: [MTDeviceRef] = []
        var ids: Set<UInt64> = []
        for i in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, i) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            devices.append(device)
            ids.insert(mt_device_id(device))
        }
        if ids == deviceIDs && !force { return }

        for device in startedDevices { mt_stop(device, frameCallback) }
        var mice: Set<UInt> = []
        var mouseSurface: SurfaceSize?
        for device in devices {
            if magicMouseFamilies.contains(mt_family(device)) {
                mice.insert(UInt(bitPattern: device))
                var w = 0.0, h = 0.0
                mt_surface_mm(device, &w, &h)
                if w > 0, h > 0 { mouseSurface = SurfaceSize(widthMM: w, heightMM: h) }
            }
            mt_start(device, frameCallback)  // trackpads too, only to notice when they are in use
        }
        lock.withLock {
            mouseKeys = mice
            if let mouseSurface { surface = mouseSurface }
        }
        deviceList = list  // keeps the device objects alive
        startedDevices = devices
        deviceIDs = ids
        if logging { print("devices: \(devices.count), magic mice: \(mice.count)") }
        onMouseFound?(!mice.isEmpty)
    }

    // MARK: Scroll blocking (main thread)

    /// Returns false until Accessibility permission is granted.
    @discardableResult
    func installTap() -> Bool {
        if tap != nil { return true }
        let mask = CGEventMask(1 << CGEventType.scrollWheel.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.mouseMoved.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseDragged.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseDragged.rawValue)
            | CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
            | CGEventMask(1 << CGEventType.rightMouseUp.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                           options: .defaultTap, eventsOfInterest: mask,
                                           callback: tapCallback, userInfo: nil) else { return false }
        let runLoopSource = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        return true
    }

    func reenableTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Returns true to block the event. Puts the pointer back when the mouse body moved it.
    func blockBodyMove(_ event: CGEvent) -> Bool {
        if event.getIntegerValueField(.eventSourceUserData) == Self.marker { return false }  // ours
        let now = ProcessInfo.processInfo.systemUptime
        let location = event.location
        let restore: CGPoint?? = lock.withLock {
            guard enabledFlag, pinOn else { return .none }  // feature off: let everything through
            if !PointerPin.isMouseBodyMove(isOurs: false, now: now, lastTrackpadTouch: lastTrackpadTouch) {
                pin.moved(to: location)  // the trackpad moved it: that is a good spot
                return .none
            }
            return .some(pin.restorePoint(current: location))
        }
        guard case let .some(target) = restore else { return false }
        if let target {
            CGWarpMouseCursorPosition(target)
            CGAssociateMouseAndMouseCursorPosition(1)  // no short freeze after the warp
        }
        return true  // apps never see the mouse body move
    }

    /// Two fingers on the mouse while it is pressed: make the press (and its drag and release) a right-click.
    func remapClick(_ event: CGEvent) {
        let type = event.type
        let isOurs = event.getIntegerValueField(.eventSourceUserData) == Self.marker
        let button: TapSide
        switch type {
        case .leftMouseDown, .leftMouseUp, .leftMouseDragged: button = .left
        case .rightMouseDown, .rightMouseUp, .rightMouseDragged: button = .right
        default: return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let result: TapSide = lock.withLock {
            switch type {
            case .leftMouseDown, .rightMouseDown:
                if isOurs { return button }  // our own tap clicks are already right
                // Fingers count only when MagicPad is on and the built-in trackpad is not in use.
                let trackpadInUse = now - lastTrackpadTouch < 0.15
                let fingers = enabledFlag && !trackpadInUse ? mouseFingers : 0
                return remapper.down(button, fingersOnMouse: fingers)
            case .leftMouseUp, .rightMouseUp:
                return isOurs ? button : remapper.up(button)
            default:
                return remapper.dragged(button)  // ours too: finger-slide drags follow the press
            }
        }
        guard result != button else { return }
        let newType: CGEventType
        switch type {
        case .leftMouseDown: newType = .rightMouseDown
        case .leftMouseUp: newType = .rightMouseUp
        default: newType = .rightMouseDragged
        }
        event.type = newType
        event.setIntegerValueField(.mouseEventButtonNumber, value: 1)
        if logging { print("   two-finger press -> right-click (\(newType.rawValue))") }
    }

    func noteClick(_ event: CGEvent) {
        guard event.getIntegerValueField(.eventSourceUserData) != Self.marker else { return }
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLock { lastPhysicalClick = now }
    }

    func shouldDrop(_ event: CGEvent) -> Bool {
        let (on, mouse, trackpad) = lock.withLock { (enabledFlag, lastMouseTouch, lastTrackpadTouch) }
        guard on else { return false }
        return filter.shouldDrop(
            isOurs: event.getIntegerValueField(.eventSourceUserData) == Self.marker,
            isContinuous: event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
            now: ProcessInfo.processInfo.systemUptime,
            lastMouseTouch: mouse, lastTrackpadTouch: trackpad)
    }

    // MARK: Touch frames (MultitouchSupport thread)

    fileprivate func handleFrame(device: MTDeviceRef?, fingers: UnsafeMutablePointer<MTFinger>?,
                                 count: Int32, timestamp: Double) {
        var touches: [Touch] = []
        if let fingers {
            for i in 0..<Int(count) {
                let f = fingers[i]
                if logging, isMouse(device) {
                    print(String(format: "  finger id=%d state=%d x=%.3f y=%.3f size=%.2f major=%.1f minor=%.1f",
                                 f.identifier, f.state, f.normalized.position.x, f.normalized.position.y,
                                 f.size, f.majorAxis, f.minorAxis))
                }
                if Touch.isContact(state: f.state) {
                    touches.append(Touch(id: f.identifier, x: Double(f.normalized.position.x),
                                         y: Double(f.normalized.position.y)))
                }
            }
        }
        let now = ProcessInfo.processInfo.systemUptime
        let key = UInt(bitPattern: device)
        let (mouse, on, current, size) = lock.withLock { () -> (Bool, Bool, Settings, SurfaceSize) in
            let mouse = mouseKeys.contains(key)
            if !touches.isEmpty {
                if mouse { lastMouseTouch = now } else { lastTrackpadTouch = now }
            }
            if mouse {
                if !touches.isEmpty && !mouseTouching { mouseTouchBegan = now }
                mouseTouching = !touches.isEmpty
                mouseFingers = touches.count
            }
            return (mouse, enabledFlag, settingsValue, surface)
        }
        guard mouse else { return }
        queue.async { self.handle(touches, at: timestamp, enabled: on, settings: current, surface: size) }
    }

    private func isMouse(_ device: MTDeviceRef?) -> Bool {
        lock.withLock { mouseKeys.contains(UInt(bitPattern: device)) }
    }

    // MARK: Turning touches into events (queue)

    private func handle(_ touches: [Touch], at time: Double, enabled: Bool, settings: Settings, surface: SurfaceSize) {
        // A touch during a glide only stops it: tell the interpreter, so it is not a tap.
        interpreter.glideActive = momentum != nil
        if !touches.isEmpty { stopMomentum() }
        interpreter.settings = settings
        interpreter.surface = surface
        let output = interpreter.process(touches, at: time)
        if logging, output != .none { print("-> \(output)") }
        guard enabled else { return }
        switch output {
        case .none:
            break
        case let .move(dx, dy):
            movePointer(dx: dx, dy: dy)
        case let .scroll(dx, dy, phase):
            postScroll(dx: dx, dy: dy, scrollPhase: phase == .began ? 1 : 2, momentumPhase: 0)
        case let .scrollEnded(vx, vy):
            postScroll(dx: 0, dy: 0, scrollPhase: 4, momentumPhase: 0)
            startMomentum(vx: vx, vy: vy)
        case let .tap(side):
            let began = lock.withLock { mouseTouchBegan }
            queue.asyncAfter(deadline: .now() + tapDelay) { self.tapClick(side, touchBegan: began) }
        }
    }

    private func tapClick(_ side: TapSide, touchBegan: Double) {
        let lastReal = lock.withLock { lastPhysicalClick }
        guard TapGuard.shouldClick(touchBegan: touchBegan, lastPhysicalClick: lastReal) else {
            if logging { print("   tap skipped: real click") }
            return
        }
        guard let here = CGEvent(source: nil)?.location else { return }
        let count = clickCounter.click(side, at: here, time: ProcessInfo.processInfo.systemUptime)
        let (down, up, button): (CGEventType, CGEventType, CGMouseButton) = side == .left
            ? (.leftMouseDown, .leftMouseUp, .left)
            : (.rightMouseDown, .rightMouseUp, .right)
        for type in [down, up] {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                      mouseCursorPosition: here, mouseButton: button) else { continue }
            event.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            event.post(tap: .cghidEventTap)
        }
        if logging { print("   tap click: \(side) x\(count)") }
    }

    private func movePointer(dx: Double, dy: Double) {
        guard let current = CGEvent(source: nil)?.location else { return }
        // With the pin on, start from the pinned spot, so a bump of the mouse body never adds up.
        let here = lock.withLock { pinOn ? (pin.position ?? current) : current }
        let target = ScreenClamp.clamp(CGPoint(x: here.x + dx, y: here.y + dy), from: here, screens: screens())
        let type: CGEventType
        let button: CGMouseButton
        if CGEventSource.buttonState(.combinedSessionState, button: .left) {
            (type, button) = (.leftMouseDragged, .left)  // clicking while sliding = drag
        } else if CGEventSource.buttonState(.combinedSessionState, button: .right) {
            (type, button) = (.rightMouseDragged, .right)
        } else {
            (type, button) = (.mouseMoved, .left)
        }
        guard let event = CGEvent(mouseEventSource: source, mouseType: type,
                                  mouseCursorPosition: target, mouseButton: button) else { return }
        event.setIntegerValueField(.mouseEventDeltaX, value: Int64((target.x - here.x).rounded()))
        event.setIntegerValueField(.mouseEventDeltaY, value: Int64((target.y - here.y).rounded()))
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.post(tap: .cghidEventTap)
        lock.withLock { pin.moved(to: target) }  // a finger put it here: the new good spot
    }

    private func screens() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return [] }
        return ids.prefix(Int(count)).map { CGDisplayBounds($0) }
    }

    /// scrollPhase: 1 began, 2 changed, 4 ended. momentumPhase: 1 begin, 2 continue, 3 end.
    private func postScroll(dx: Double, dy: Double, scrollPhase: Int64, momentumPhase: Int64) {
        scrollRemainder.x += dx
        scrollRemainder.y += dy
        let ix = scrollRemainder.x.rounded(.towardZero)
        let iy = scrollRemainder.y.rounded(.towardZero)
        scrollRemainder.x -= ix
        scrollRemainder.y -= iy
        guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                  wheel1: Int32(iy), wheel2: Int32(ix), wheel3: 0) else { return }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: scrollPhase)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentumPhase)
        event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
        event.post(tap: .cghidEventTap)
    }

    private func startMomentum(vx: Double, vy: Double) {
        stopMomentum()
        momentum = Momentum(vx: vx, vy: vy)
        momentumStarted = false
        let timer = DispatchSource.makeTimerSource(queue: queue)
        let step = 1.0 / 60.0
        timer.schedule(deadline: .now() + step, repeating: step)
        timer.setEventHandler { [weak self] in self?.glideStep(dt: step) }
        momentumTimer = timer
        timer.resume()
    }

    private func glideStep(dt: Double) {
        guard var m = momentum, let delta = m.step(dt: dt) else {
            stopMomentum()
            return
        }
        momentum = m
        postScroll(dx: delta.dx, dy: delta.dy, scrollPhase: 0, momentumPhase: momentumStarted ? 2 : 1)
        momentumStarted = true
    }

    private func stopMomentum() {
        momentumTimer?.cancel()
        momentumTimer = nil
        momentum = nil
        if momentumStarted {
            postScroll(dx: 0, dy: 0, scrollPhase: 0, momentumPhase: 3)
            momentumStarted = false
        }
    }
}
