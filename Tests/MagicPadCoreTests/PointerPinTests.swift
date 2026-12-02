import CoreGraphics
import Testing
@testable import MagicPadCore

@Suite struct TellingMovesApart {
    @Test func ourOwnMoveIsNotTheMouseBody() {
        #expect(!PointerPin.isMouseBodyMove(isOurs: true, now: 10, lastTrackpadTouch: -1))
    }

    @Test func moveWhileTheTrackpadIsTouchedIsTheTrackpad() {
        #expect(!PointerPin.isMouseBodyMove(isOurs: false, now: 10, lastTrackpadTouch: 9.95))
    }

    @Test func moveWithTheTrackpadUntouchedIsTheMouseBody() {
        #expect(PointerPin.isMouseBodyMove(isOurs: false, now: 10, lastTrackpadTouch: 8))
    }
}

@Suite struct PinningThePointer {
    @Test func withNoKnownSpotItRemembersWhereThePointerIs() {
        var pin = PointerPin()
        #expect(pin.restorePoint(current: CGPoint(x: 50, y: 60)) == nil)
        #expect(pin.position == CGPoint(x: 50, y: 60))
    }

    @Test func mouseBodyMoveGoesBackToTheLastGoodSpot() {
        var pin = PointerPin()
        pin.moved(to: CGPoint(x: 100, y: 100))
        #expect(pin.restorePoint(current: CGPoint(x: 130, y: 90)) == CGPoint(x: 100, y: 100))
    }

    @Test func goodMovesUpdateTheSpot() {
        var pin = PointerPin()
        pin.moved(to: CGPoint(x: 100, y: 100))
        pin.moved(to: CGPoint(x: 140, y: 120))
        #expect(pin.restorePoint(current: CGPoint(x: 0, y: 0)) == CGPoint(x: 140, y: 120))
    }

    @Test func forgettingTheSpotStartsFresh() {
        var pin = PointerPin()
        pin.moved(to: CGPoint(x: 100, y: 100))
        pin.forget()
        #expect(pin.restorePoint(current: CGPoint(x: 7, y: 8)) == nil)
    }
}
