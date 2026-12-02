import Testing
@testable import MagicPadCore

// Magic Mouse 2 surface, measured on this Mac: 51.52 mm wide, 90.56 mm long.
private let surface = SurfaceSize(widthMM: 51.52, heightMM: 90.56)
private let frame = 1.0 / 90.0  // the mouse reports about 90 frames a second

private func t(_ id: Int32, _ x: Double, _ y: Double) -> Touch { Touch(id: id, x: x, y: y) }

/// Feeds frames one after another and returns every output.
private func run(_ interp: inout TouchInterpreter, _ frames: [[Touch]]) -> [TouchOutput] {
    var time = 0.0
    return frames.map { touches in
        time += frame
        return interp.process(touches, at: time)
    }
}

private func totalMove(_ outs: [TouchOutput]) -> (dx: Double, dy: Double) {
    outs.reduce((0, 0)) { acc, out in
        if case let .move(dx, dy) = out { return (acc.0 + dx, acc.1 + dy) }
        return acc
    }
}

@Suite struct OneFingerMovesThePointer {
    @Test func firstTouchDoesNothing() {
        var i = TouchInterpreter(surface: surface)
        #expect(i.process([t(1, 0.5, 0.5)], at: 0) == .none)
    }

    @Test func slidingRightMovesPointerRight() {
        var i = TouchInterpreter(surface: surface)
        let frames = (0...20).map { [t(1, 0.3 + Double($0) * 0.01, 0.5)] }
        let move = totalMove(run(&i, frames))
        #expect(move.dx > 0)
        #expect(move.dy == 0)
    }

    @Test func slidingTowardTheFrontMovesPointerUp() {
        var i = TouchInterpreter(surface: surface)
        let frames = (0...20).map { [t(1, 0.5, 0.3 + Double($0) * 0.01)] }
        let move = totalMove(run(&i, frames))
        #expect(move.dy < 0)
        #expect(move.dx == 0)
    }

    @Test func flipYReversesUpAndDown() {
        var i = TouchInterpreter(surface: surface, settings: Settings(flipY: true))
        let frames = (0...20).map { [t(1, 0.5, 0.3 + Double($0) * 0.01)] }
        #expect(totalMove(run(&i, frames)).dy > 0)
    }

    @Test func smallWobbleWhileClickingIsIgnored() {
        var i = TouchInterpreter(surface: surface)
        // 0.005 of 51.52 mm is about 0.26 mm: a finger rolling during a click.
        let frames = [[t(1, 0.500, 0.5)], [t(1, 0.505, 0.5)], [t(1, 0.500, 0.5)], [t(1, 0.505, 0.502)]]
        #expect(run(&i, frames).allSatisfy { $0 == .none })
    }

    @Test func restingFingerAfterASlideSendsNothing() {
        var i = TouchInterpreter(surface: surface)
        _ = run(&i, (0...10).map { [t(1, 0.2 + Double($0) * 0.02, 0.5)] })
        #expect(i.process([t(1, 0.4, 0.5)], at: 5) == .none)
    }

    @Test func liftingAndTouchingElsewhereDoesNotJump() {
        var i = TouchInterpreter(surface: surface)
        _ = run(&i, (0...10).map { [t(1, 0.2 + Double($0) * 0.02, 0.5)] })
        _ = i.process([], at: 1.0)
        #expect(i.process([t(2, 0.9, 0.9)], at: 1.1) == .none)
    }

    @Test func fasterSlideCoversMorePixelsPerMillimetre() {
        // Same distance (0.4 of the width), done in 40 frames vs 8 frames.
        var slow = TouchInterpreter(surface: surface)
        var fast = TouchInterpreter(surface: surface)
        let slowMove = totalMove(run(&slow, (0...40).map { [t(1, 0.3 + Double($0) * 0.01, 0.5)] }))
        let fastMove = totalMove(run(&fast, (0...8).map { [t(1, 0.3 + Double($0) * 0.05, 0.5)] }))
        #expect(fastMove.dx > slowMove.dx * 1.3)
    }

    @Test func doublingPointerSpeedDoublesTheMove() {
        var normal = TouchInterpreter(surface: surface, settings: Settings(pointerSpeed: 1))
        var double = TouchInterpreter(surface: surface, settings: Settings(pointerSpeed: 2))
        let frames = (0...20).map { [t(1, 0.3 + Double($0) * 0.01, 0.5)] }
        let a = totalMove(run(&normal, frames)).dx
        let b = totalMove(run(&double, frames)).dx
        #expect(abs(b - 2 * a) < 0.001)
    }

    @Test func threeFingersDoNothing() {
        var i = TouchInterpreter(surface: surface)
        let frames = (0...10).map { n -> [Touch] in
            let x = 0.2 + Double(n) * 0.03
            return [t(1, x, 0.3), t(2, x, 0.5), t(3, x, 0.7)]
        }
        #expect(run(&i, frames).allSatisfy { $0 == .none })
    }
}

@Suite struct TwoFingersScroll {
    /// Two fingers side by side, both sliding by `step` in y each frame.
    private func twoFingerSlide(_ step: Double, frames n: Int = 20) -> [[Touch]] {
        (0...n).map { k in
            let y = 0.5 + Double(k) * step
            return [t(1, 0.4, y), t(2, 0.6, y)]
        }
    }

    @Test func slidingTowardYouScrollsContentDownWithNaturalScrolling() {
        var i = TouchInterpreter(surface: surface, settings: Settings(naturalScroll: true))
        let outs = run(&i, twoFingerSlide(-0.01))
        let scrolls = outs.compactMap { out -> (Double, ScrollPhase)? in
            if case let .scroll(_, dy, phase) = out { return (dy, phase) }
            return nil
        }
        #expect(!scrolls.isEmpty)
        #expect(scrolls.allSatisfy { $0.0 > 0 })
        #expect(scrolls.first?.1 == .began)
        #expect(scrolls.dropFirst().allSatisfy { $0.1 == .changed })
    }

    @Test func turningNaturalScrollingOffReversesIt() {
        var i = TouchInterpreter(surface: surface, settings: Settings(naturalScroll: false))
        let outs = run(&i, twoFingerSlide(-0.01))
        let dys = outs.compactMap { out -> Double? in
            if case let .scroll(_, dy, _) = out { return dy }
            return nil
        }
        #expect(!dys.isEmpty)
        #expect(dys.allSatisfy { $0 < 0 })
    }

    @Test func twoFingersNeverMoveThePointer() {
        var i = TouchInterpreter(surface: surface)
        let outs = run(&i, twoFingerSlide(-0.01))
        #expect(totalMove(outs) == (0, 0))
    }

    @Test func liftingAfterScrollingEndsTheScrollWithItsSpeed() {
        var i = TouchInterpreter(surface: surface)
        _ = run(&i, twoFingerSlide(-0.01))
        let end = i.process([], at: 10)
        guard case let .scrollEnded(vx, vy) = end else {
            Issue.record("expected scrollEnded, got \(end)")
            return
        }
        #expect(vy > 0)
        #expect(vx == 0)
    }

    @Test func addingASecondFingerDoesNotJumpThePointer() {
        var i = TouchInterpreter(surface: surface)
        _ = run(&i, (0...10).map { [t(1, 0.3 + Double($0) * 0.02, 0.5)] })
        #expect(i.process([t(1, 0.5, 0.5), t(2, 0.9, 0.9)], at: 5) == .none)
    }

    @Test func liftingWithoutHavingScrolledEndsNothing() {
        var i = TouchInterpreter(surface: surface)
        _ = i.process([t(1, 0.4, 0.5), t(2, 0.6, 0.5)], at: 0)
        // Held for a second, so it is a rest, not a two-finger tap.
        #expect(i.process([], at: 1.0) == .none)
    }
}

@Suite struct ContactStates {
    @Test func onlyMakeTouchAndTouchingCount() {
        // MultitouchSupport states: 3 = make touch, 4 = touching. Others are hover, lift, linger.
        #expect(Touch.isContact(state: 3))
        #expect(Touch.isContact(state: 4))
        for state: Int32 in [0, 1, 2, 5, 6, 7] { #expect(!Touch.isContact(state: state)) }
    }
}
