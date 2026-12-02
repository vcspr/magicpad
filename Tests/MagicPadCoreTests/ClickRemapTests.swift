import Testing
@testable import MagicPadCore

@Suite struct TwoFingerClickIsARightClick {
    @Test func oneFingerPressStaysALeftClick() {
        var r = ClickRemapper()
        #expect(r.down(.left, fingersOnMouse: 1) == .left)
        #expect(r.up(.left) == .left)
    }

    @Test func twoFingerPressBecomesARightClick() {
        var r = ClickRemapper()
        #expect(r.down(.left, fingersOnMouse: 2) == .right)
        #expect(r.dragged(.left) == .right)
        #expect(r.up(.left) == .right)
    }

    @Test func liftingAFingerWhileHeldKeepsItARightClick() {
        var r = ClickRemapper()
        _ = r.down(.left, fingersOnMouse: 2)
        // The press is decided once, at the moment it starts.
        #expect(r.up(.left) == .right)
        #expect(r.down(.left, fingersOnMouse: 1) == .left)
    }

    @Test func switchedOffLeavesClicksAlone() {
        var r = ClickRemapper(enabled: false)
        #expect(r.down(.left, fingersOnMouse: 2) == .left)
        #expect(r.up(.left) == .left)
    }

    @Test func aRightClickFromMacOSStaysARightClick() {
        var r = ClickRemapper()
        #expect(r.down(.right, fingersOnMouse: 1) == .right)
        #expect(r.up(.right) == .right)
    }

    @Test func noFingersSeenStaysALeftClick() {
        var r = ClickRemapper()
        #expect(r.down(.left, fingersOnMouse: 0) == .left)
    }
}
