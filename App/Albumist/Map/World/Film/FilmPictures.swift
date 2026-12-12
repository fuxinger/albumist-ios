import CoreGraphics
import CoreImage
import ImageIO
import SwiftUI
import UIKit
import Vision
import AlbumistCore
import AlbumistMap

/// The photos of the trip film (`FilmPlayer`): each stop's best photo as large as the screen, cut to the screen's
/// shape around what the eye goes to first (Vision's attention, on the iPhone), and a small round one for its place on
/// the map. Only from what is on the iPhone (`ThumbnailCache.cover`, no download), only the current and the next
/// stop's large photo in memory (Fuchs 2.12.2026: "Natürlich auch hochauflösend").
@MainActor @Observable
final class FilmPictures {
    /// Large photos by stop, cut to the screen's shape.
    private(set) var large: [Int: UIImage] = [:]
    /// The same, small and soft: what shows around the photo while it grows over the map and goes back (`FilmBackdrop`).
    private(set) var soft: [Int: UIImage] = [:]
    /// The middle square of each large photo, small: the stop's round photo after its visit.
    private(set) var round: [Int: UIImage] = [:]
    /// Where the eye goes first in each large photo, as a share of its width and height: the photo comes slowly closer
    /// towards it while it fills the screen (Fable's idea 4: „4,5 s Vollbild, langsam zum Blickfang hin bewegt“).
    private(set) var focus: [Int: UnitPoint] = [:]
    /// Stops none of whose best photos is on the iPhone (or that have none): they show without one.
    private(set) var missing: Set<Int> = []
    /// Two photos at a stop (Fable's idea 5, `PhotoPair`): the second, whole, as large as its print needs ...
    private(set) var second: [Int: UIImage] = [:]
    /// ... and, two landscape photos one above the other, the first whole too (it shows whole above the second), with
    /// where its screen-sized cut (`large`) lies in it, in shares of its width and height.
    private(set) var whole: [Int: UIImage] = [:]
    private(set) var cutWindow: [Int: CGRect] = [:]
    /// Each stop's photo's tone (`FilmTone.hue`), kept once read: the line's glow takes it on in the flight to the stop
    /// (Fable's version 2, `FilmMap.tonesLine`).
    @ObservationIgnored private(set) var hues: [Int: Double] = [:]
    /// The stops with two photos, each one's second photo, and the second photos given instead (the Mac proof).
    @ObservationIgnored let pairs: [Int: PhotoPair]
    /// The stop whose photo stands whole first (Fable's version 2, Ort 1, `TripFlight.wholeFirst`): its whole photo too.
    @ObservationIgnored let wholeFirst: Int?
    /// The side places the film passes (probe „Streiflicht“, `TripFlight.passing`): their whole photo too, for the postcard.
    @ObservationIgnored let passing: Set<Int>
    @ObservationIgnored let secondIDs: [Int: AssetID]
    @ObservationIgnored let givenSeconds: [Int: UIImage]
    /// The line takes on the photos' tones (`FilmMap.tonesLine`, the new film only): only then is each photo's tone read.
    @ObservationIgnored let readsTones: Bool
    @ObservationIgnored private var secondLoads: [Int: Task<Void, Never>] = [:]
    /// Stops whose second photo Photos did not give in time: asked once more, like the first photo (`unanswered`).
    @ObservationIgnored private var secondUnanswered: Set<Int> = []
    /// Stops whose second photo did not come (no answer twice, or not on the iPhone): the stop keeps one photo in this
    /// film and is not asked for again every frame (a new film asks anew).
    @ObservationIgnored private var unavailableSeconds: Set<Int> = []

    /// Each stop's best photos, best first: when Photos no longer has one on the iPhone (deleted since the analysis, or
    /// not among the photos shared with the app), the next (second check 2.12.2026, K1: a grey surface instead).
    @ObservationIgnored let ids: [[AssetID]]
    /// How many photos a stop offers.
    nonisolated static let choices = 3
    /// Per stop, which of its photos is asked for.
    @ObservationIgnored private var choice: [Int: Int] = [:]
    /// Photos given instead of the library's (the Mac proof and previews), by stop.
    @ObservationIgnored let given: [UIImage?]?
    /// The screen in pixels.
    @ObservationIgnored let pixels: CGSize
    /// A round photo came: its stop's marker on the map shows it (`FilmMap.photoArrived`).
    @ObservationIgnored var arrived: @MainActor (Int) -> Void = { _ in }
    @ObservationIgnored private var loads: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private(set) var asked = 0
    @ObservationIgnored private(set) var sharp = 0
    /// Stops whose photo Photos did not give in time (`CoverFetch.noAnswer`): asked once more, then the stop's next best
    /// photo (second check 2.12.2026, M1: counted nowhere before, and never asked again for the stop playing).
    @ObservationIgnored private(set) var unanswered: Set<Int> = []

    /// The round photo's side on the map, in points.
    nonisolated static let roundSide: CGFloat = 34

    init(ids: [[AssetID]], pixels: CGSize, given: [UIImage?]? = nil, pairs: [Int: PhotoPair] = [:], wholeFirst: Int? = nil,
         secondIDs: [Int: AssetID] = [:], givenSeconds: [Int: UIImage] = [:], passing: Set<Int> = [], readsTones: Bool = false) {
        self.ids = ids
        self.readsTones = readsTones
        self.passing = passing
        self.pixels = pixels
        self.given = given
        self.pairs = pairs
        self.wholeFirst = wholeFirst
        self.secondIDs = secondIDs
        self.givenSeconds = givenSeconds
    }

    /// The longest side, in pixels, of a photo shown whole: a print, or the first photo of two above each other, which
    /// starts on the whole screen.
    var wholePixels: CGFloat { max(pixels.width, pixels.height) }

    /// The stop shows another photo than its best (that one is not on the iPhone): it may be the pair's second, so the
    /// stop keeps one photo.
    func showsOtherThanBest(_ stop: Int) -> Bool { (choice[stop] ?? 0) > 0 || missing.contains(stop) }

    /// Loads the large photos of `stops` that are not there yet; lets go of every other one.
    func keep(_ stops: [Int]) {
        let wanted = Set(stops.filter { ids.indices.contains($0) })
        for stop in large.keys where !wanted.contains(stop) { large[stop] = nil }
        for stop in soft.keys where !wanted.contains(stop) { soft[stop] = nil }
        for stop in focus.keys where !wanted.contains(stop) { focus[stop] = nil }
        for stop in second.keys where !wanted.contains(stop) { second[stop] = nil }
        for stop in whole.keys where !wanted.contains(stop) { whole[stop] = nil }
        for (stop, load) in loads where !wanted.contains(stop) {
            load.cancel()
            loads[stop] = nil
        }
        for (stop, load) in secondLoads where !wanted.contains(stop) {
            load.cancel()
            secondLoads[stop] = nil
        }
        for stop in wanted.sorted() where large[stop] == nil && loads[stop] == nil && !missing.contains(stop) { load(stop) }
        for stop in wanted.sorted() where pairs[stop] != nil && second[stop] == nil && secondLoads[stop] == nil
            && !unavailableSeconds.contains(stop) { fetchSecond(stop) }
    }

    func stopAll() {
        for load in loads.values { load.cancel() }
        loads.removeAll()
        for load in secondLoads.values { load.cancel() }
        secondLoads.removeAll()
    }

    /// The second photo of a pair: given (the Mac proof), else from the iPhone only, like the first. One that does not
    /// come leaves the stop with one photo (`FilmPlayer`).
    private func fetchSecond(_ stop: Int) {
        let longest = wholePixels
        if let image = givenSeconds[stop] {
            secondLoads[stop] = Task { [weak self] in
                let drawn = await Task.detached(priority: .userInitiated) { FilmPictureCut.whole(image, longest: longest) }.value
                guard !Task.isCancelled, let self else { return }
                self.secondLoads[stop] = nil
                self.second[stop] = drawn
            }
            return
        }
        guard let id = secondIDs[stop] else {
            unavailableSeconds.insert(stop)
            return
        }
        secondLoads[stop] = Task { [weak self] in
            let fetch = await ThumbnailCache.shared.cover(for: id, pixels: CGSize(width: longest, height: longest))
            guard !Task.isCancelled, let self else { return }
            guard case .image(let image, _) = fetch else {
                self.secondLoads[stop] = nil
                if case .noAnswer = fetch, !self.secondUnanswered.contains(stop) {
                    // Photos was busy: asked once more.
                    self.secondUnanswered.insert(stop)
                    self.fetchSecond(stop)
                } else {
                    // Not on the iPhone, or no answer twice: one photo at this stop in this film.
                    self.unavailableSeconds.insert(stop)
                }
                return
            }
            let drawn = await Task.detached(priority: .userInitiated) { FilmPictureCut.whole(image, longest: longest) }.value
            guard !Task.isCancelled else { return }
            self.secondLoads[stop] = nil
            self.second[stop] = drawn
        }
    }

    private func load(_ stop: Int) {
        let pixels = pixels
        if let given {
            guard given.indices.contains(stop), let image = given[stop] else {
                missing.insert(stop)
                return
            }
            loads[stop] = Task { [weak self] in await self?.cut(image, stop: stop, sharp: true) }
            return
        }
        let index = choice[stop] ?? 0
        guard ids.indices.contains(stop), ids[stop].indices.contains(index) else {
            missing.insert(stop)
            return
        }
        let id = ids[stop][index]
        loads[stop] = Task { [weak self] in
            let fetch = await ThumbnailCache.shared.cover(for: id, pixels: pixels)
            guard !Task.isCancelled, let self else { return }
            guard case .image(let image, _) = fetch else {
                self.loads[stop] = nil
                if case .noAnswer = fetch, !self.unanswered.contains(stop) {
                    // Photos was busy: asked once more.
                    self.unanswered.insert(stop)
                } else {
                    // Not on the iPhone, or no answer twice: the stop's next best photo.
                    self.choice[stop] = index + 1
                }
                self.load(stop)
                return
            }
            await self.cut(image, stop: stop, sharp: ThumbnailRequest.isSharp(image, for: pixels))
        }
    }

    private func cut(_ image: UIImage, stop: Int, sharp isSharp: Bool) async {
        asked += 1
        if isSharp { sharp += 1 }
        let pixels = pixels
        let longest: CGFloat? = pairs[stop]?.form == .stacked || stop == wholeFirst || passing.contains(stop) ? wholePixels : nil
        let tone = readsTones
        let cut = await Task.detached(priority: .userInitiated) {
            await FilmPictureCut.make(image, screen: pixels, whole: longest, tone: tone)
        }.value
        loads[stop] = nil
        guard !Task.isCancelled else { return }
        large[stop] = cut.large
        soft[stop] = cut.soft
        focus[stop] = UnitPoint(x: cut.focus.x, y: cut.focus.y)
        if let hue = cut.hue { hues[stop] = hue }
        if let all = cut.whole {
            whole[stop] = all
            cutWindow[stop] = cut.window
        }
        if round[stop] == nil {
            round[stop] = cut.round
            arrived(stop)
        }
    }
}

/// Cuts a photo to the screen's shape around what the eye goes to first (Apple's attention-based saliency, on the
/// iPhone): a portrait screen shows only the middle third of a landscape photo, and the castle or the face must be in
/// it (the second film's Seceda photo was moved by hand for that, Fable's round 2).
enum FilmPictureCut {
    struct Cut: @unchecked Sendable {
        let large: UIImage
        let round: UIImage
        let soft: UIImage?
        /// Where the eye goes first in `large`, as a share of its width and height from the top left.
        var focus = CGPoint(x: 0.5, y: 0.5)
        /// The whole photo, when asked for (`make(_:screen:whole:)`), and where `large` lies in it, in shares of its width
        /// and height.
        var whole: UIImage?
        var window = CGRect(x: 0, y: 0, width: 1, height: 1)
        /// The photo's tone as it shows (`hue(_:)`), when asked for.
        var hue: Double?
    }

    nonisolated static func make(_ image: UIImage, screen: CGSize, whole longest: CGFloat? = nil, tone: Bool = false) async -> Cut {
        let size = image.size
        guard size.width >= 1, size.height >= 1, screen.width >= 1, screen.height >= 1 else {
            return Cut(large: image, round: image, soft: nil)
        }
        let focus = await attention(image) ?? CGPoint(x: 0.5, y: 0.45)
        let crop = window(image: size, screen: screen, focus: focus)
        // At most the screen's pixels (an image smaller than the screen keeps its own).
        let factor = min(screen.width / crop.width, screen.height / crop.height, image.scale)
        let target = CGSize(width: max(1, (crop.width * factor).rounded()), height: max(1, (crop.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let large = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(x: -crop.minX * factor, y: -crop.minY * factor, width: size.width * factor, height: size.height * factor))
        }
        let side = Double(FilmPictures.roundSide) * 3
        let square = min(target.width, target.height)
        let roundFactor = side / square
        let round = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            large.draw(in: CGRect(x: -(target.width - square) / 2 * roundFactor, y: -(target.height - square) / 2 * roundFactor,
                                  width: target.width * roundFactor, height: target.height * roundFactor))
        }
        let inCut = CGPoint(x: min(max((focus.x * size.width - crop.minX) / crop.width, 0), 1),
                            y: min(max((focus.y * size.height - crop.minY) / crop.height, 0), 1))
        let all = longest.map { whole(image, longest: $0) }
        let window = CGRect(x: crop.minX / size.width, y: crop.minY / size.height, width: crop.width / size.width,
                            height: crop.height / size.height)
        return Cut(large: large.preparingForDisplay() ?? large, round: round, soft: soft(large), focus: inCut, whole: all, window: window,
                   hue: tone ? hue(large) : nil)
    }

    /// The photo's tone (`FilmTone.hue`), read from it drawn 24 pixels a side (its shape does not matter for a tone).
    nonisolated static func hue(_ image: UIImage) -> Double? {
        guard let cgImage = image.cgImage else { return nil }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return drawn ? FilmTone.hue(rgba: pixels) : nil
    }

    /// The whole photo, upright, its longest side at most `longest` pixels (a smaller one keeps its own size).
    nonisolated static func whole(_ image: UIImage, longest: CGFloat) -> UIImage {
        let size = image.size
        guard size.width >= 1, size.height >= 1 else { return image }
        let factor = min(longest / max(size.width * image.scale, size.height * image.scale), 1) * image.scale
        let target = CGSize(width: max(1, (size.width * factor).rounded()), height: max(1, (size.height * factor).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let drawn = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        return drawn.preparingForDisplay() ?? drawn
    }

    /// The photo as a soft wash of its own colours, about a hundred pixels tall: shown over the whole screen it is
    /// blurred enough that no edge of it shows (the fifth recording, M3: the map went black around the growing photo,
    /// five times a film, "wie ein Blitz"). A little darker than the photo, by `softening` stops of light: every colour
    /// keeps its share (the eighth recording: a brightness of -0.1 took a tenth of white off every colour in Core
    /// Image's linear light, and the lower third around a meadow photo went black, as a model of it showed to a few
    /// levels).
    nonisolated static func soft(_ image: UIImage) -> UIImage? {
        guard let cgImage = image.cgImage, cgImage.width > 0, cgImage.height > 0 else { return nil }
        let scale = 112 / CGFloat(max(cgImage.width, cgImage.height))
        let small = CIImage(cgImage: cgImage).transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let extent = small.extent.integral
        let soft = small.clampedToExtent()
            .applyingGaussianBlur(sigma: 7)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.1])
            .applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: softening])
            .cropped(to: extent)
        guard let output = softContext.value.createCGImage(soft, from: extent) else { return nil }
        return UIImage(cgImage: output)
    }

    private struct SharedContext: @unchecked Sendable {
        let value = CIContext(options: [.cacheIntermediates: false])
    }

    private nonisolated static let softContext = SharedContext()

    /// How many stops of light the wash is darker than its photo: a little under a fifth less light.
    static let softening = -0.3

    /// The part of an image of `size` (points of the image, as drawn) with the screen's shape, as large as it fits,
    /// its middle as near to `focus` (a share of the width and the height from the top left) as the edges allow.
    nonisolated static func window(image size: CGSize, screen: CGSize, focus: CGPoint) -> CGRect {
        let aspect = screen.width / screen.height
        var width = size.width, height = size.height
        if width / height > aspect { width = height * aspect } else { height = width / aspect }
        let x = min(max(focus.x * size.width - width / 2, 0), size.width - width)
        let y = min(max(focus.y * size.height - height / 2, 0), size.height - height)
        return CGRect(x: x, y: y, width: width, height: height)
    }

    /// Where the eye goes first, as a share of the width and the height from the top left: the middle of Vision's
    /// most salient areas, weighted by how sure it is. Nil when Vision finds nothing.
    nonisolated static func attention(_ image: UIImage) async -> CGPoint? {
        // Vision looks at a small copy, drawn upright (the photo's orientation applied).
        let longest: CGFloat = 512
        let scale = min(longest / max(image.size.width, image.size.height), 1)
        let small = CGSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: small, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: small)) }
        guard let cgImage = upright.cgImage,
              let observation = try? await GenerateAttentionBasedSaliencyImageRequest().perform(on: cgImage, orientation: .up)
        else { return nil }
        var x = 0.0, y = 0.0, weight = 0.0
        for object in observation.salientObjects {
            let box = object.boundingBox.cgRect
            let w = Double(max(object.confidence, 0.05)) * Double(box.width * box.height)
            x += Double(box.midX) * w
            // Vision counts from the bottom.
            y += Double(1 - box.midY) * w
            weight += w
        }
        guard weight > 0 else { return nil }
        return CGPoint(x: x / weight, y: y / weight)
    }
}
