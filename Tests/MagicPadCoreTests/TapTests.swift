import CoreGraphics
import Testing
@testable import MagicPadCore

private let surface = SurfaceSize(widthMM: 51.52, heightMM: 90.56)
private func t(_ id: Int32, _ x: Double, _ y: Double) -> Touch { Touch(id: id, x: x, y: y) }

@Suite struct TapToClick {
    @Test func quickTapOnTheLeftHalfIsALeftClick() {
        var i = TouchInterpreter(surface: surface)
        _ = i.process([t(1, 0.3, 0.6)], at: 0.00)
        _ = i.process([t(1, 0.3, 0.6)], at: 0.05)
        #expect(i.process([], at: 0.10) == .tap(.left))
    }

    @Test func quickTapOnTheRightHalfIsALeftClickByDefault() {
        var i = TouchInterpreter(surface: surface)
        _ = i.process([t(1, 0.7, 0.6)], at: 0.00)
        #expect(i.process([], at: 0.10) == .tap(.left))
    }

    @Test func rightHalfRightClickStillWorksWhenSwitchedOn() {
        var i = TouchInterpreter(surface: surface, settings: Settings(rightHalfClick: true))
        _ = i.process([t(1, 0.7, 0.6)], at: 0.00)
        #expect(i.process([], at: 0.10) == .tap(.right))
    }

    @Test func tapToClickOffMeansNoClick() {
        var i = TouchInterpreter(surface: surface, settings: Settings(tapToClick: false))
        _ = i.process([t(1, 0.3, 0.6)], at: 0.00)
        #expect(i.process([], at: 0.10) == .none)
    }

    @Test func holdingTooLongIsNotATap() {
        var i = TouchInterpreter(surface: surface)
        _ = i.process([t(1, 0.3, 0.6)], at: 0.0)
        _ = i.process([t(1, 0.3, 0.6)], at: 0.2)
        #expect(i.process([], at: 0.5) == .none)
    }

    @Test func slidingIsNotATap() {
        var i = TouchInterpreter(surface: surface)
        _ = i.process([t(1, 0.30, 0.6)], at: 0.00)
        _ = i.process([t(1, 0.35, 0.6)], at: 0.05)  // about 2.6 mm: past the dead zone
        #expect(i.process([], at: 0.10) == .none)
    }

    @Test func twoFingerTapIsARightClickWhenSwitchedOn() {
        // Fingers land and lift a moment apart, as real fingers do.
        var i = TouchInterpreter(surface: surface, settings: Settings(twoFingerTapRightClick: true))
        _ = i.process([t(1, 0.3, 0.6)], at: 0.00)
        _ = i.process([t(1, 0.3, 0.6), t(2, 0.6, 0.6)], at: 0.03)
        _ = i.process([t(1, 0.3, 0.6)], at: 0.06)
        #expect(i.process([], at: 0.09) == .tap(.right))
    }

    @Test func twoFingersLandingTogetherIsARightClickWhenSwitchedOn() {
        var i = TouchInterpreter(surface: surface, settings: Settings(twoFingerTapRightClick: true))
        _ = i.process([t(1, 0.3, 0.6), t(2, 0.6, 0.6)], at: 0.00)
        #expect(i.process([], at: 0.12) == .tap(.right))
    }

    @Test func twoFingerTapDoesNothingByDefault() {
        // Two fingers touch to stop a glide; that must not right-click. Right-click is a two-finger press.
        var i = TouchInterpreter(surface: surface)
        _ = i.process([t(1, 0.3, 0.6), t(2, 0.6, 0.6)], at: 0.00)
        #expect(i.process([], at: 0.12) == .none)
    }

    @Test func twoFingersHeldTooLongIsNotATap() {
        var i = TouchInterpreter(surface: surface, settings: Settings(twoFingerTapRightClick: true))
        _ = i.process([t(1, 0.3, 0.6), t(2, 0.6, 0.6)], at: 0.0)
        #expect(i.process([], at: 0.6) == .none)
    }

    @Test func twoFingerScrollIsNotATap() {
        var i = TouchInterpreter(surface: surface)
        for k in 0...10 {
            let y = 0.5 - Double(k) * 0.01
            _ = i.process([t(1, 0.4, y), t(2, 0.6, y)], at: Double(k) * 0.01)
        }
        guard case .scrollEnded = i.process([], at: 0.12) else {
            Issue.record("expected the scroll to end, not a tap")
            return
        }
    }

    @Test func threeFingerTapDoesNothing() {
        var i = TouchInterpreter(surface: surface, settings: Settings(twoFingerTapRightClick: true))
        _ = i.process([t(1, 0.3, 0.6), t(2, 0.5, 0.6), t(3, 0.7, 0.6)], at: 0.00)
        #expect(i.process([], at: 0.10) == .none)
    }

    @Test func tapSideIsWhereTheFingerLanded() {
        var i = TouchInterpreter(surface: surface)
        _ = i.process([t(1, 0.49, 0.6)], at: 0.00)
        _ = i.process([t(1, 0.505, 0.6)], at: 0.05)  // tiny roll across the middle
        #expect(i.process([], at: 0.10) == .tap(.left))
    }
}

@Suite struct StoppingAGlide {
    @Test func touchThatStopsAGlideDoesNotClick() {
        var i = TouchInterpreter(surface: surface)
        i.glideActive = true
        _ = i.process([t(1, 0.3, 0.6)], at: 0.00)
        i.glideActive = false  // the touch stopped the glide
        #expect(i.process([], at: 0.10) == .none)
    }

    @Test func nextTapAfterTheGlideClicksAgain() {
        var i = TouchInterpreter(surface: surface)
        i.glideActive = true
        _ = i.process([t(1, 0.3, 0.6)], at: 0.00)
        i.glideActive = false
        _ = i.process([], at: 0.10)
        _ = i.process([t(1, 0.3, 0.6)], at: 0.50)
        #expect(i.process([], at: 0.60) == .tap(.left))
    }
}

@Suite struct TapVersusRealClick {
    @Test func tapWithNoRealClickClicks() {
        #expect(TapGuard.shouldClick(touchBegan: 10.0, lastPhysicalClick: 5.0))
    }

    @Test func realClickDuringTheTouchCancelsTheTap() {
        #expect(!TapGuard.shouldClick(touchBegan: 10.0, lastPhysicalClick: 10.06))
    }

    @Test func realClickJustBeforeTheFingerRegisteredCancelsTheTap() {
        #expect(!TapGuard.shouldClick(touchBegan: 10.0, lastPhysicalClick: 9.97))
    }
}

@Suite struct DoubleClicks {
    let here = CGPoint(x: 100, y: 100)

    @Test func firstTapIsASingleClick() {
        var c = ClickCounter(interval: 0.5)
        #expect(c.click(.left, at: here, time: 1.0) == 1)
    }

    @Test func secondQuickTapIsADoubleClick() {
        var c = ClickCounter(interval: 0.5)
        _ = c.click(.left, at: here, time: 1.0)
        #expect(c.click(.left, at: here, time: 1.3) == 2)
    }

    @Test func slowSecondTapStartsAgain() {
        var c = ClickCounter(interval: 0.5)
        _ = c.click(.left, at: here, time: 1.0)
        #expect(c.click(.left, at: here, time: 1.8) == 1)
    }

    @Test func tapFarAwayStartsAgain() {
        var c = ClickCounter(interval: 0.5)
        _ = c.click(.left, at: here, time: 1.0)
        #expect(c.click(.left, at: CGPoint(x: 160, y: 100), time: 1.2) == 1)
    }

    @Test func otherSideStartsAgain() {
        var c = ClickCounter(interval: 0.5)
        _ = c.click(.left, at: here, time: 1.0)
        #expect(c.click(.right, at: here, time: 1.2) == 1)
    }
}
