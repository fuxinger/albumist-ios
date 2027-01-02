#if ALBUMIST_OWNER
import AVFoundation
import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// The new start page as it moves (A299): the app draws one picture after the other, and they become a small film for the person who decides about it.
/// The beats are turned by hand, so it moves as on an iPhone however slowly a Mac draws. One film for each run: a log carries no more.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn))
    func theFirstOpeningMoves() async throws { try await VoyageProbe.openingMoves(isSecondHalf: false) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theFirstOpeningMovesOn() async throws { try await VoyageProbe.openingMoves(isSecondHalf: true) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func theNewStartPageMoves() async throws { try await VoyageProbe.pageMoves(isEarth: false) }

    @Test(.enabled(if: FilmProofGate.isOn))
    func thePhotoSinksToTheEarth() async throws { try await VoyageProbe.pageMoves(isEarth: true) }
}

/// The pictures of a window one after the other, as an MP4.
@MainActor
final class VoyageReel {
    static let beats = 30
    private let window: UIWindow
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let sheets: AVAssetWriterInputPixelBufferAdaptor
    private let size: CGSize
    private(set) var count = 0
    private(set) var beat = 0
    /// Where fingers lie on the screen: the film shows each as a soft light spot, as a recording of an iPhone's screen does.
    var fingers: [CGPoint] = []
    var finger: CGPoint? {
        get { fingers.first }
        set { fingers = newValue.map { [$0] } ?? [] }
    }
    private let began = CACurrentMediaTime()
    private var longest = 0.0

    /// `megabits` a second: a log carries about 8.5 megabytes of it (3,000 lines).
    init(of window: UIWindow, megabits: Double) throws {
        func even(_ length: CGFloat) -> CGFloat { (length * 0.75).rounded() * 2 }
        (self.window, size) = (window, CGSize(width: even(window.bounds.width), height: even(window.bounds.height)))
        writer = try AVAssetWriter(outputURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4"), fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: Int(megabits * 1_000_000), AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoExpectedSourceFrameRateKey: Self.beats, AVVideoAllowFrameReorderingKey: false, AVVideoMaxKeyFrameIntervalKey: 8 * Self.beats
            ] as [String: Any]
        ])
        input.expectsMediaDataInRealTime = false
        sheets = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)
        ])
        writer.add(input)
        try #require(writer.startWriting(), "no film: \(String(describing: writer.error))")
        writer.startSession(atSourceTime: .zero)
    }

    /// So many seconds of what moves by itself and, with `hand`, of what a finger does: it hears how far of them have gone, 0 to 1.
    func runs(_ seconds: Double, hand: (Double) -> Void = { _ in }) async throws {
        let all = max(Int((seconds * Double(Self.beats)).rounded()), 1)
        for beat in 1...all {
            hand(Double(beat) / Double(all))
            try await takes()
        }
    }

    /// One beat on, without a picture.
    func passes() async throws {
        // What the finger moved is told to the page first.
        try await Task.sleep(for: .milliseconds(3))
        beat += 1
        let time = Double(beat) / Double(Self.beats)
        for live in ScreenTree.views(in: window, of: VoyageEarthLive.self) { live.beats(at: time) }
        for silk in ScreenTree.views(in: window, of: SilkView.self) { silk.beats(at: time) }
        try await Task.sleep(for: .milliseconds(3))
    }

    /// One beat on, and its picture.
    func takes() async throws {
        try await passes()
        let picture = try #require(try await VoyageProbe.shot(window).cgImage)
        try await waits()
        var made: CVPixelBuffer?
        try CVPixelBufferPoolCreatePixelBuffer(nil, #require(sheets.pixelBufferPool), &made)
        let sheet = try #require(made)
        CVPixelBufferLockBaseAddress(sheet, [])
        let form = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let pen = CGContext(data: CVPixelBufferGetBaseAddress(sheet), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(sheet), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: form)
        pen?.interpolationQuality = .high
        pen?.draw(picture, in: CGRect(origin: .zero, size: size))
        for finger in fingers {
            guard let pen else { break }
            let scale = size.width / window.bounds.width, spot = CGPoint(x: finger.x * scale, y: size.height - finger.y * scale)
            for (radius, light) in [(19.0, 0.16), (15.0, 0.3)] {
                pen.setFillColor(gray: 1, alpha: light)
                pen.fillEllipse(in: CGRect(x: spot.x, y: spot.y, width: 0, height: 0).insetBy(dx: -radius * scale, dy: -radius * scale))
            }
        }
        CVPixelBufferUnlockBaseAddress(sheet, [])
        try #require(sheets.append(sheet, withPresentationTime: CMTime(value: CMTimeValue(count), timescale: CMTimeScale(Self.beats))))
        count += 1
    }

    /// A Mac writes the film beside all else it does there: while the app looks through its photos it took no picture for up to 53 seconds (runs
    /// 53235300550, 53238238291).
    private func waits() async throws {
        let from = CACurrentMediaTime()
        while !input.isReadyForMoreMediaData {
            let isStuck = writer.status != .writing || CACurrentMediaTime() - from > 180
            try #require(!isStuck, "no film after \(count) pictures: \(writer.status.rawValue) \(String(describing: writer.error))")
            try await Task.sleep(for: .milliseconds(10))
        }
        longest = max(longest, CACurrentMediaTime() - from)
    }

    /// Prints it into the log, as the pictures are.
    func ends(as name: String) async throws {
        input.markAsFinished()
        await withCheckedContinuation { done in writer.finishWriting { done.resume() } }
        try #require(writer.status == .completed, "no film: \(String(describing: writer.error))")
        let film = try Data(contentsOf: writer.outputURL)
        try? FileManager.default.removeItem(at: writer.outputURL)
        let took = "in \(CACurrentMediaTime() - began) s, waited \(longest) s at most"
        print("VOYAGE_FACT the film \(name): \(count) pictures of \(size) \(took), \(film.count / 1_000) KB")
        AtlasRenderingTests.emit(name, film)
    }
}

extension VoyageProbe {
    /// A film is watched in German only. The English pass before it shows that it begins: both in full take more than the 41 minutes of a proof.
    private static func isShown(_ reel: VoyageReel) async throws -> Bool {
        if tongue == "voyage-de" { return true }
        try await reel.runs(1)
        try await reel.ends(as: "\(tongue)-begins.mp4")
        return false
    }

    /// The start page as one opens the app: the photo comes, three trips back, and one from far away that the thread fetches. `isEarth`: from the newest
    /// trip down to the earth, whose thread has its loose end there.
    static func pageMoves(isEarth: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let seven = trips.filter { $0.value.photo != nil && $0.key != "florenz" }, model = try model(in: folder, of: seven)
        givesFilms(model)
        givesTiles(model, of: seven, to: "paris", from: ["start-paris", "paris"])
        SilkView.isTurnedByHand = true
        let window = try open(VoyageRoot(photos: FreePhotos(trips: seven), front: front(.usual)), model)
        defer { closes(window, folder) }
        try #require(await until(60) { object("voyage.open", in: window) != nil }, "the page did not draw: \(known(window))")
        #expect(await photosAreThere(model, in: window, of: seven), "a photo is missing")
        let step = window.bounds.width + VoyageRoom.gap, height = window.bounds.height
        let views = ScreenTree.views(in: window, of: UIScrollView.self)
        let strip = try #require(views.max { $0.contentSize.width < $1.contentSize.width })
        let pull = try #require(views.filter { $0.bounds.height > height - 1 }.max { $0.contentSize.height < $1.contentSize.height })
        let reel = try VoyageReel(of: window, megabits: isEarth ? 3.4 : 2.7)
        guard try await isShown(reel) else { return }
        if isEarth {
            // Its photo has come, and the page rests.
            for _ in 0..<90 { try await reel.passes() }
            try await reel.runs(1)
            #expect(await until(20) { ScreenTree.views(in: window, of: VoyageEarthLive.self).first?.earth.still != nil }, "the earth was not drawn")
            try await twoFingers(on: pull, reel)
            do { try await takesTheEarth(in: window, reel) } catch { Issue.record(error, "the earth") }
            return try await reel.ends(as: "\(tongue)-earth.mp4")
        }
        try await reel.runs(3)
        // The page rests, and a light runs through the thread.
        VoyageStrip.latest?.breathes()
        try await reel.runs(4.6)
        // SwiftUI hears of a finger by its touches only, not when a test moves the photos: the arrow goes there first, and the next ones come while the
        // film stands still.
        func goesBack() async throws {
            let to = strip.contentOffset.x - step
            try await tap("voyage.older", in: window) { abs(strip.contentOffset.x - to) < 1 }
            try await Task.sleep(for: .milliseconds(700))
        }
        for _ in 0..<3 {
            let from = strip.contentOffset.x
            try await goesBack()
            #expect(await photosAreThere(model, in: window, of: seven), "a photo is missing")
            strip.contentOffset.x = from
            // The finger draws it a good half of the way and lets go.
            try await reel.runs(1) { share in
                let way = step * VoyageGlobe.smooth(share, 0, 1)
                reel.finger = way < step * 0.55 ? CGPoint(x: 40 + way, y: height * 0.54) : nil
                VoyageStrip.latest?.touch = reel.finger
                strip.contentOffset.x = from - way
            }
            try await reel.runs(1.3)
        }
        // Whatever fails there, the film comes.
        do { try await asks(for: "Paris", in: window, strip, reel) } catch { Issue.record(error, "the search") }
        try await reel.ends(as: "\(tongue)-page.mp4")
    }

    /// Two fingers take the photo and come together: it sinks to the earth under them, as large as they are apart, and let go it lands there.
    private static func twoFingers(on pull: UIScrollView, _ reel: VoyageReel) async throws {
        let wide = Double(pull.bounds.width), high = Double(pull.bounds.height), pinch = VoyagePinch(height: high), least = 0.40
        let out = pinch.lets(go: least, speed: 0)
        func fingers(_ scale: Double) -> [CGPoint] {
            [1.0, -1.0].map { (side: Double) -> CGPoint in
                let far: Double = scale * side, x: Double = wide * (0.5 + 0.31 * far), y: Double = high * (0.47 - 0.10 * far)
                return CGPoint(x: x, y: y)
            }
        }
        reel.fingers = fingers(1)
        try await reel.runs(0.25)
        try await reel.runs(1.5) { share in
            let scale = 1 - (1 - least) * VoyageGlobe.smooth(share, 0, 1)
            reel.fingers = fingers(scale)
            pull.contentOffset.y = pinch.way(at: scale)
        }
        reel.fingers = []
        try await reel.runs(2.8) { share in
            let time = share * 2.8
            pull.contentOffset.y = out.isOver(after: time) ? out.to : out.way(after: time)
        }
    }

    /// A finger takes the earth, and what stands under it makes room; it turns and runs out. Then the thread's loose end lifts off and hangs over it, and
    /// left alone the earth turns back to the trip, and the words come again.
    private static func takesTheEarth(in window: UIWindow, _ reel: VoyageReel) async throws {
        let live = try #require(ScreenTree.views(in: window, of: VoyageEarthLive.self).first, "no earth"), size = window.bounds.size
        try #require(live.earth.canBeTaken, "nothing to turn it with")
        func finger(_ share: Double) -> CGPoint {
            CGPoint(x: size.width * (0.72 - 0.5 * VoyageGlobe.smooth(share, 0, 1)), y: size.height * (0.36 + 0.10 * VoyageGlobe.smooth(share, 0.1, 1)))
        }
        live.isTaken(at: finger(0))
        try await reel.runs(1.8) { share in
            reel.finger = finger(share * 0.9)
            live.isMoved(to: finger(share * 0.9))
        }
        reel.finger = nil
        live.isLeft()
        try await reel.runs(1.2)
        #expect(live.earth.alone > 0.95, "the words did not make room")
        try await reel.runs(4)
        #expect(live.earth.looseEnd == 1, "the thread's loose end hangs out by \(live.earth.looseEnd)")
        // It hangs there for some seconds from when the earth stands still, and then the earth goes back.
        try await reel.runs(4)
        for _ in 0..<20 where !live.earth.isStill { try await reel.runs(0.25) }
        #expect(live.earth.isStill, "it does not go back")
        try await reel.runs(0.6)
    }

    /// „Zeig mir Paris“: behind the magnifier the thread one writes on hangs loose and tightens, the trip is found and tapped, and the thread brings its
    /// photo. The system's own ways from page to page go by while the film stands still: it takes longer for a picture than they do.
    private static func asks(for name: String, in window: UIWindow, _ strip: UIScrollView, _ reel: VoyageReel) async throws {
        try await tap("voyage.search", in: window) { object("voyage.search.field", in: window) != nil }
        try await Task.sleep(for: .seconds(1.2))
        try await reel.runs(1)
        let field = try #require(ScreenTree.views(in: window, of: UITextField.self).first, "no field")
        #expect(field.becomeFirstResponder())
        // The first keyboard of a Mac takes its time.
        try await Task.sleep(for: .seconds(3))
        try await reel.runs(1)
        for letter in name {
            field.insertText(String(letter))
            try await Task.sleep(for: .milliseconds(150))
            try await reel.runs(0.2)
        }
        try #require(await until(20) { object("voyage.search.trip", in: window) != nil }, "„\(name)“ finds no trip: \(known(window))")
        try await Task.sleep(for: .seconds(1.2))
        try await reel.runs(1.2)
        #expect(object("voyage.search.trip", in: window)?.accessibilityActivate() == true, "the trip took no tap")
        let half = (window.bounds.width + VoyageRoom.gap) / 2, isThere = await until(20) { pages(in: window) == 1 && strip.contentOffset.x < half }
        try #require(isThere, "the page is not there: \(pages(in: window)) pages at \(strip.contentOffset.x)")
        // Its photo is worked out while the film stands still.
        let silk = try #require(ScreenTree.views(in: window, of: SilkView.self).first { $0.floor != nil })
        try #require(await until(60) { !silk.now.prints.isEmpty }, "the photo from far away is missing")
        try await reel.runs(3)
    }

    /// The first opening from its first sentence to the start page, in two halves: a log carries only so many megabytes, and fine silk in the dark needs
    /// them. The second half begins at the same rest at which the first one ends.
    static func openingMoves(isSecondHalf: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("voyage-\(UUID().uuidString)", isDirectory: true)
        let model = try telling(in: folder)
        givesFilms(model)
        VoyageSwitch.shared.beginsAgain()
        SilkView.isTurnedByHand = true
        VoyageStory.patience = 100
        let window = try open(VoyageRoot(photos: FreePhotos(trips: told), front: front(.usual)), model)
        defer {
            VoyageStory.patience = 16
            VoyageSwitch.shared.beginningWasSeen()
            closes(window, folder)
        }
        try #require(await until(60) { VoyageStory.playing != nil }, "the opening does not begin: \(known(window))")
        let story = try #require(VoyageStory.playing), reel = try VoyageReel(of: window, megabits: 2.2)
        guard try await isShown(reel) else { return }
        func goesOn(_ isShown: Bool) async throws { if isShown { try await reel.takes() } else { try await reel.passes() } }
        // Its words; on an iPhone the photos are ready by then, here the film waits for them.
        while story.phase == .words, story.time < VoyageFilm.words { try await goesOn(!isSecondHalf) }
        try #require(await until(150) { story.score != nil || story.phase == .over }, "no photos came")
        let score = try #require(story.score), rest = try #require(score.scenes.dropFirst(2).first).stands + 0.9
        print("VOYAGE_FACT the opening: \(score.arrives) s, \(score.scenes.map { "\($0.kind) \($0.photo.id) \(String(format: "%.1f", $0.from))" })")
        while VoyageStory.playing != nil, reel.beat < 2_000 {
            let isBefore = story.phase == .words || story.time < rest
            if !isBefore, !isSecondHalf { break }
            try await goesOn(isBefore != isSecondHalf)
        }
        if isSecondHalf { try await reel.runs(1.5) }
        try await reel.ends(as: "\(tongue)-opening\(isSecondHalf ? "2" : "1").mp4")
    }

    private static func closes(_ window: UIWindow, _ folder: URL) {
        SilkView.isTurnedByHand = false
        window.isHidden = true
        window.rootViewController = nil
        try? FileManager.default.removeItem(at: folder)
    }
}
#endif
