import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The album begins with the start page's large photo, which becomes the picture on its cover (A204, `TravelBookCover`).
@Suite("Reisealbum: from the start page's photo")
struct TravelBookCoverTests {
    typealias Stage = TravelBookCover.Stage

    static let pro = Stage(width: 402, height: 874), small = Stage(width: 375, height: 667)
    /// Also the largest iPhone, the 17e and an iPhone held across.
    static let stages = [pro, small, Stage(width: 440, height: 956), Stage(width: 390, height: 844), Stage(width: 874, height: 402)]

    /// The photo's corners in the book: upper left, upper right, lower left, lower right.
    static func corners(leaves: Int) -> [Vector3] {
        let middle = (TravelBook.pageWidth + TravelBook.coverOver) / 2, y = TravelBook.closed(leaves) + TravelBook.coverThick
        return [TravelBookCover.top, TravelBookCover.top + TravelBookCover.height].flatMap { z in
            [-1.0, 1].map { Vector3(x: middle + $0 * TravelBookCover.width / 2, y: y, z: z) }
        }
    }

    static func view(_ opening: TravelBookOpening, at time: Double = 0) -> TravelBookView {
        opening.frame(at: time, clock: TravelBookClock(score: opening.score), aspect: 402.0 / 874).view
    }

    /// The path counts the distance by its logarithm.
    static func isSame(_ a: TravelBookView, _ b: TravelBookView) -> Bool {
        abs(a.distance - b.distance) < 1e-6 && a.tilt == b.tilt && a.turn == b.turn && a.x == b.x && a.z == b.z && a.y == b.y && a.lens == b.lens
            && a.below == b.below
    }

    @Test("The first picture lies point for point on the stage: every corner of the photo within a hundredth of a point", arguments: stages, 1...3)
    func beginsOnTheStage(stage: Stage, leaves: Int) throws {
        let view = stage.view(leaves: leaves), high = stage.photoHeight
        let wanted = [(0, 0), (stage.width, 0), (0, high), (stage.width, high)]
        for (corner, place) in zip(Self.corners(leaves: leaves), wanted) {
            let shown = try #require(view.shown(corner, width: stage.width, height: stage.height))
            #expect(abs(shown.x - place.0) < 0.01 && abs(shown.y - place.1) < 0.01, "\(shown) instead of \(place)")
        }
    }

    @Test("The photo's picture has a point for each of the screen's: at most one row over the photo's lower edge, never one too few",
          arguments: [(1_206, 1_506), (750, 937), (1_170, 1_462), (1_320, 1_649), (1_260, 1_574)])
    func rows(columns: Int, rows: Int) {
        let photo = TravelBookCover.Photo(columns: columns)
        #expect(photo.columns == columns && photo.rows == rows, "\(photo)")
        #expect(photo.tall > TravelBookCover.height - 0.02 && photo.tall < TravelBookCover.height + TravelBookCover.width / Double(columns))
    }

    @Test("The accepted draft's camera over the photo, on the iPhone 18 Pro and the SE")
    func draftCamera() {
        #expect(abs(Self.pro.view(leaves: 3).distance - 1_132.76) < 0.01 && abs(Self.pro.view(leaves: 3).z - 100.83) < 0.01)
        #expect(abs(Self.small.view(leaves: 3).distance - 926.72) < 0.01 && abs(Self.small.view(leaves: 3).z - 21.73) < 0.01)
        #expect(abs(Self.pro.photoHeight - 502) < 0.05, "the stage is 502 points high")
    }

    @Test("The first picture is the photo alone: no edge, no dark rim, no blur, no cloud, not darker at first",
          arguments: [TravelBookScore.Version.long, .short], [pro, small])
    func firstPicture(version: TravelBookScore.Version, stage: Stage) throws {
        let opening = TravelBookPictureTests.opening(version, landing: .middle, stage: stage)
        let clock = TravelBookClock(score: opening.score)
        let frame = opening.frame(at: 0, clock: clock, aspect: stage.width / stage.height)
        #expect(Self.isSame(frame.view, stage.view(leaves: opening.score.leaves)), "\(frame.view)")
        let photo = try #require(opening.photo)
        #expect(frame.values.cover == SIMD4(1, 0, 1, Float(photo.tall)))
        #expect(frame.veil.tone.x == 0 && frame.veil.tone.y == 1 && frame.veil.focus.x == 0 && frame.veil.clouds.x == 0)
    }

    @Test("Once it has come from the stage, the cover looks as on an album that simply lies there", arguments: [TravelBookScore.Version.long, .short])
    func sameCover(version: TravelBookScore.Version) throws {
        var opening = TravelBookPictureTests.opening(version, landing: .middle, stage: Self.pro)
        let clock = TravelBookClock(score: opening.score), arrived = opening.score.opens.lowerBound, photo = try #require(opening.photo)
        #expect(opening.frame(at: arrived, clock: clock, aspect: 0.46).values.cover == TravelBookCover.look(photo))
        #expect(TravelBookCover.look(photo) == SIMD4(1, 1, Float(TravelBookCover.shines), Float(photo.tall)))
        // Without a photo it is today's cover, wherever the film was started.
        opening.photo = nil
        #expect(opening.frame(at: 0, clock: clock, aspect: 0.46).values.cover == SIMD4())
        #expect(TravelBookPictureTests.opening(version, landing: .middle).frame(at: 0, clock: clock, aspect: 0.46).values.cover == SIMD4())
    }

    @Test("From the stage every picture is whole too, and the camera rises without a jump", arguments: [TravelBookScore.Version.long, .short], stages)
    func rises(version: TravelBookScore.Version, stage: Stage) {
        let opening = TravelBookPictureTests.opening(version, landing: TravelBookPictureTests.landings[0], stage: stage)
        let fastest = TravelBookPictureTests.play(opening)
        #expect(fastest.much < 14, "\(fastest)")
        // Until the cover opens it only ever moves away from the photo.
        var reach = 0.0
        for step in 0...Int(opening.score.opens.lowerBound * 60) {
            let view = Self.view(opening, at: Double(step) / 60)
            #expect(view.reach >= reach && (0...46).contains(view.tilt), "at \(Double(step) / 60) s")
            reach = view.reach
        }
    }

    @Test("The way from the stage takes the time in which the album only lies there: the long version is no longer than before")
    func sameLength() throws {
        let before = TravelBookScore(version: .long, leaves: 3), now = TravelBookScore(version: .long, leaves: 3, fromStage: true)
        #expect(now.opens == before.opens && now.turns == before.turns && now.end == before.end)
        let arrived = try #require(now.way(1.9))
        #expect(now.way(0) == 0 && abs(arrived - 1.9) < 1e-9 && before.way(1) == nil)
    }

    @Test("The second time the way is 1.7 times as fast, so the short version gets a good half second longer")
    func fasterWay() throws {
        let before = TravelBookScore(version: .short, leaves: 3), now = TravelBookScore(version: .short, leaves: 3, fromStage: true)
        #expect(abs(now.opens.lowerBound - 1.9 / 1.7) < 1e-9 && abs(now.end - before.end - 0.6176) < 0.001, "\(now.end - before.end)")
        let way = try #require(now.way(1))
        #expect(abs(way - 1.7) < 1e-9)
    }

    @Test("Nothing slow is made while the camera rises from the stage")
    func calmOnTheWay() {
        let score = TravelBookScore(version: .long, leaves: 3, fromStage: true)
        for time in stride(from: 0.0, to: score.opens.upperBound, by: 0.1) {
            #expect(abs(time + score.calm(after: time) - score.opens.upperBound) < 1e-9, "\(time)")
        }
    }

    @Test("A stage alone does not change an album that begins elsewhere, nor does a new landing forget the stage")
    func onlyFromTheStage() {
        let elsewhere = TravelBookScore(version: .long, leaves: 3), from = TravelBookScore(version: .long, leaves: 3, fromStage: true)
        #expect(Self.view(TravelBookOpening(score: elsewhere, stage: Self.pro)) == Self.view(TravelBookOpening(score: elsewhere)))
        var opening = TravelBookOpening(score: from, stage: Self.pro)
        opening.landing = TravelBookPictureTests.landings[1]
        #expect(Self.isSame(Self.view(opening), Self.pro.view(leaves: 3)))
    }
}
