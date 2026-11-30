import Testing
@testable import AlbumistMap

/// The photo story of the map with VoiceOver (senior review 4, V-01): nothing moves on or closes
/// by itself, and VoiceOver's "next" on the last photo stays there.
@Suite("Photo story steps")
struct PhotoStoryStepTests {
    @Test func aTapMovesOnAndClosesAfterTheLastPhoto() {
        #expect(PhotoStoryStep.forward(from: 0, count: 3, closesAtEnd: true) == .show(1))
        #expect(PhotoStoryStep.forward(from: 1, count: 3, closesAtEnd: true) == .show(2))
        #expect(PhotoStoryStep.forward(from: 2, count: 3, closesAtEnd: true) == .close)
        #expect(PhotoStoryStep.forward(from: 0, count: 0, closesAtEnd: true) == .close)
    }

    @Test func voiceOversNextNeverClosesTheStory() {
        #expect(PhotoStoryStep.forward(from: 0, count: 3, closesAtEnd: false) == .show(1))
        #expect(PhotoStoryStep.forward(from: 2, count: 3, closesAtEnd: false) == .stay)
        #expect(PhotoStoryStep.forward(from: 0, count: 1, closesAtEnd: false) == .stay)
        #expect(PhotoStoryStep.forward(from: 0, count: 0, closesAtEnd: false) == .stay)
    }

    @Test func backStopsAtTheFirstPhoto() {
        #expect(PhotoStoryStep.back(from: 2, count: 3) == .show(1))
        #expect(PhotoStoryStep.back(from: 1, count: 3) == .show(0))
        #expect(PhotoStoryStep.back(from: 0, count: 3) == .stay)
        #expect(PhotoStoryStep.back(from: 0, count: 0) == .stay)
    }

    @Test func onlyASeenStoryMovesOnByItself() {
        #expect(PhotoStoryStep.movesOnByItself(reduceMotion: false, voiceOver: false, pages: 3))
        #expect(!PhotoStoryStep.movesOnByItself(reduceMotion: false, voiceOver: true, pages: 3))
        #expect(!PhotoStoryStep.movesOnByItself(reduceMotion: true, voiceOver: false, pages: 3))
        #expect(!PhotoStoryStep.movesOnByItself(reduceMotion: false, voiceOver: false, pages: 0))
    }
}
