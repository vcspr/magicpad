import CoreGraphics
import Testing
@testable import MagicPadCore

@Suite struct Glide {
    @Test func glideSlowsDownAndStops() {
        var m = Momentum(vx: 0, vy: 2000)
        var steps: [Double] = []
        while let d = m.step(dt: 1.0 / 60.0) { steps.append(d.dy) }
        #expect(steps.count > 5)
        #expect(steps.count < 600)
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 > $1 })
        #expect(steps.allSatisfy { $0 > 0 })
    }

    @Test func slowLiftHasNoGlide() {
        var m = Momentum(vx: 10, vy: 10)
        #expect(m.step(dt: 1.0 / 60.0) == nil)
    }
}

@Suite struct BlockingTheMouseOwnScroll {
    let f = ScrollFilter(window: 2.0)

    @Test func keepsOurOwnScrollEvents() {
        #expect(!f.shouldDrop(isOurs: true, isContinuous: true, now: 10, lastMouseTouch: 10, lastTrackpadTouch: 0))
    }

    @Test func keepsClickyScrollWheels() {
        #expect(!f.shouldDrop(isOurs: false, isContinuous: false, now: 10, lastMouseTouch: 10, lastTrackpadTouch: 0))
    }

    @Test func dropsMouseScrollWhileFingerIsOnTheMouse() {
        #expect(f.shouldDrop(isOurs: false, isContinuous: true, now: 10, lastMouseTouch: 10, lastTrackpadTouch: 0))
    }

    @Test func dropsTheMouseGlideJustAfterLifting() {
        #expect(f.shouldDrop(isOurs: false, isContinuous: true, now: 11.5, lastMouseTouch: 10, lastTrackpadTouch: 0))
    }

    @Test func keepsScrollLongAfterTheMouseWasTouched() {
        #expect(!f.shouldDrop(isOurs: false, isContinuous: true, now: 13, lastMouseTouch: 10, lastTrackpadTouch: 0))
    }

    @Test func keepsTheBuiltInTrackpadScroll() {
        #expect(!f.shouldDrop(isOurs: false, isContinuous: true, now: 10.5, lastMouseTouch: 10, lastTrackpadTouch: 10.4))
    }
}

@Suite struct StayingOnScreen {
    let main = CGRect(x: 0, y: 0, width: 1728, height: 1117)
    let side = CGRect(x: 1728, y: -200, width: 2560, height: 1440)

    @Test func pointInsideAScreenIsKept() {
        let p = ScreenClamp.clamp(CGPoint(x: 500, y: 500), from: CGPoint(x: 490, y: 490), screens: [main, side])
        #expect(p == CGPoint(x: 500, y: 500))
    }

    @Test func movingIntoTheSecondScreenIsAllowed() {
        let p = ScreenClamp.clamp(CGPoint(x: 1800, y: 100), from: CGPoint(x: 1700, y: 100), screens: [main, side])
        #expect(p == CGPoint(x: 1800, y: 100))
    }

    @Test func pushingPastTheEdgeStopsAtTheEdge() {
        let p = ScreenClamp.clamp(CGPoint(x: -50, y: 2000), from: CGPoint(x: 10, y: 1100), screens: [main, side])
        #expect(p.x == 0)
        #expect(p.y == main.maxY - 1)
    }
}
