import Testing
@testable import AlbumistCore

/// A photo's light in the photo view beside its Live Photo's motion (A194).
@Suite("A photo's light opens up")
struct PhotoOpeningTests {
    @Test func anOrdinaryPhotoOpensAsSoonAsItIsKnown() {
        var opening = PhotoOpening()
        #expect(!opening.isOpen)
        opening.noMotionComes()
        #expect(opening.isOpen)
    }

    @Test func aLivePhotoOpensAfterItsMotion() {
        var opening = PhotoOpening()
        opening.motion(plays: true)
        #expect(!opening.isOpen)
        // The longest wait is over while it still moves.
        opening.noMotionComes()
        #expect(!opening.isOpen)
        opening.motion(plays: false)
        #expect(opening.isOpen)
        // A long press plays all of it.
        opening.motion(plays: true)
        #expect(!opening.isOpen)
        opening.motion(plays: false)
        #expect(opening.isOpen)
    }

    /// The motion asked for did not begin in time, then begins after all: the light steps back.
    @Test func aLateMotionTurnsTheLightDownAgain() {
        var opening = PhotoOpening()
        opening.noMotionComes()
        opening.motion(plays: true)
        #expect(!opening.isOpen)
    }
}
