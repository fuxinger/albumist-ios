import CoreGraphics
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The photos of the trip film (`FilmPlayer`): each stop's best photo as large as the screen, cut to the screen's
/// shape around what the eye goes to first (Vision's attention, on the iPhone), and a small round one for its place on
/// the map. Only from what is on the iPhone (`ThumbnailCache.cover`, no download), only the current and upcoming
/// stops' large photos in memory (Fuchs 2.12.2026: "Natürlich auch hochauflösend").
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
    @ObservationIgnored private var secondTokens: [Int: UInt64] = [:]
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
    @ObservationIgnored private var loadTokens: [Int: UInt64] = [:]
    @ObservationIgnored private var nextToken: UInt64 = 0
    @ObservationIgnored private(set) var asked = 0
    @ObservationIgnored private(set) var sharp = 0
    /// Stops whose photo Photos did not give in time (`CoverFetch.noAnswer`): asked once more, then the stop's next best
    /// photo (second check 2.12.2026, M1: counted nowhere before, and never asked again for the stop playing).
    @ObservationIgnored private(set) var unanswered: Set<Int> = []

    /// The round photo's side on the map, in points.
    nonisolated static let roundSide: CGFloat = 34
    /// Cap for sub-screen print, stacked-pair, and postcard bitmaps (`wholePixels`), and backoff before retrying a busy
    /// `PHImageManager` request (`CoverFetch.noAnswer`).
    nonisolated static let longestPrintPixels: CGFloat = 1_800
    nonisolated static let printPixelShare: CGFloat = 0.72
    nonisolated static let retryDelay: Duration = .milliseconds(200)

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

    /// The longest side, in pixels, of a photo shown whole as a print, stacked-pair print, or postcard: capped so full
    /// screen-height textures are never retained for sub-screen prints.
    var wholePixels: CGFloat {
        max(min(max(pixels.width, pixels.height) * Self.printPixelShare, Self.longestPrintPixels), 1)
    }

    /// The stop shows another photo than its best (that one is not on the iPhone): it may be the pair's second, so the
    /// stop keeps one photo.
    func showsOtherThanBest(_ stop: Int) -> Bool { (choice[stop] ?? 0) > 0 || missing.contains(stop) }

    private func issueToken() -> UInt64 {
        nextToken &+= 1
        return nextToken
    }

    /// Loads the large photos of `stops` that are not there yet; lets go of every other one.
    func keep(_ stops: [Int]) {
        let count = max(ids.count, given?.count ?? 0)
        let wanted = Set(stops.filter { $0 >= 0 && $0 < count })
        for stop in large.keys where !wanted.contains(stop) { large[stop] = nil }
        for stop in soft.keys where !wanted.contains(stop) { soft[stop] = nil }
        for stop in focus.keys where !wanted.contains(stop) { focus[stop] = nil }
        for stop in second.keys where !wanted.contains(stop) { second[stop] = nil }
        for stop in whole.keys where !wanted.contains(stop) { whole[stop] = nil }
        for stop in cutWindow.keys where !wanted.contains(stop) { cutWindow[stop] = nil }
        for (stop, load) in loads where !wanted.contains(stop) {
            load.cancel()
            loads[stop] = nil
            loadTokens[stop] = nil
        }
        for (stop, load) in secondLoads where !wanted.contains(stop) {
            load.cancel()
            secondLoads[stop] = nil
            secondTokens[stop] = nil
        }
        for stop in wanted.sorted() where large[stop] == nil && loads[stop] == nil && !missing.contains(stop) { load(stop) }
        for stop in wanted.sorted() where pairs[stop] != nil && second[stop] == nil && secondLoads[stop] == nil
            && !unavailableSeconds.contains(stop) { fetchSecond(stop) }
    }

    /// Cancels all in-flight tasks and releases decoded full-screen/print bitmaps once playback finishes, keeping `round`
    /// thumbnails for markers/lineup and optionally `keptStop`'s `large` image for `FilmFinalPhotoLayer`.
    func releaseFinished(keepingLarge keptStop: Int? = nil) {
        cancelTasks()
        for stop in large.keys where stop != keptStop { large[stop] = nil }
        soft.removeAll()
        focus.removeAll()
        second.removeAll()
        whole.removeAll()
        cutWindow.removeAll()
    }

    func stopAll() {
        releaseFinished(keepingLarge: nil)
    }

    private func cancelTasks() {
        for load in loads.values { load.cancel() }
        loads.removeAll()
        loadTokens.removeAll()
        for load in secondLoads.values { load.cancel() }
        secondLoads.removeAll()
        secondTokens.removeAll()
    }

    /// The second photo of a pair: given (the Mac proof), else from the iPhone only, like the first. One that does not
    /// come leaves the stop with one photo (`FilmPlayer`).
    private func fetchSecond(_ stop: Int) {
        let longest = wholePixels
        let token = issueToken()
        secondTokens[stop] = token
        if let image = givenSeconds[stop] {
            secondLoads[stop] = Task { [weak self] in
                let drawn = await FilmImagePipeline.shared.whole(image, longest: longest)
                guard !Task.isCancelled, let self, self.secondTokens[stop] == token else { return }
                self.secondLoads[stop] = nil
                self.secondTokens[stop] = nil
                if let drawn { self.second[stop] = drawn }
            }
            return
        }
        guard let id = secondIDs[stop] else {
            secondTokens[stop] = nil
            unavailableSeconds.insert(stop)
            return
        }
        secondLoads[stop] = Task { [weak self] in
            let fetch = await ThumbnailCache.shared.cover(for: id, pixels: CGSize(width: longest, height: longest))
            guard !Task.isCancelled, let self, self.secondTokens[stop] == token else { return }
            guard case .image(let image, _) = fetch else {
                if case .noAnswer = fetch, !self.secondUnanswered.contains(stop) {
                    // Photos was busy: back off briefly before asking once more.
                    self.secondUnanswered.insert(stop)
                    try? await Task.sleep(for: Self.retryDelay)
                    guard !Task.isCancelled, self.secondTokens[stop] == token else { return }
                    self.secondLoads[stop] = nil
                    self.secondTokens[stop] = nil
                    self.fetchSecond(stop)
                } else {
                    // Not on the iPhone, or no answer twice: one photo at this stop in this film.
                    self.secondLoads[stop] = nil
                    self.secondTokens[stop] = nil
                    self.unavailableSeconds.insert(stop)
                }
                return
            }
            let drawn = await FilmImagePipeline.shared.whole(image, longest: longest)
            guard !Task.isCancelled, self.secondTokens[stop] == token else { return }
            self.secondLoads[stop] = nil
            self.secondTokens[stop] = nil
            if let drawn { self.second[stop] = drawn }
        }
    }

    private func load(_ stop: Int) {
        let pixels = pixels
        if let given {
            guard given.indices.contains(stop), let image = given[stop] else {
                missing.insert(stop)
                return
            }
            let token = issueToken()
            loadTokens[stop] = token
            loads[stop] = Task { [weak self] in await self?.cut(image, stop: stop, token: token, sharp: true) }
            return
        }
        let index = choice[stop] ?? 0
        guard ids.indices.contains(stop), ids[stop].indices.contains(index) else {
            missing.insert(stop)
            return
        }
        let id = ids[stop][index]
        let token = issueToken()
        loadTokens[stop] = token
        loads[stop] = Task { [weak self] in
            let fetch = await ThumbnailCache.shared.cover(for: id, pixels: pixels)
            guard !Task.isCancelled, let self, self.loadTokens[stop] == token else { return }
            guard case .image(let image, _) = fetch else {
                if case .noAnswer = fetch, !self.unanswered.contains(stop) {
                    // Photos was busy: back off briefly before asking once more.
                    self.unanswered.insert(stop)
                    try? await Task.sleep(for: Self.retryDelay)
                    guard !Task.isCancelled, self.loadTokens[stop] == token else { return }
                } else {
                    // Not on the iPhone, or no answer twice: the stop's next best photo.
                    self.choice[stop] = index + 1
                }
                self.loads[stop] = nil
                self.loadTokens[stop] = nil
                self.load(stop)
                return
            }
            await self.cut(image, stop: stop, token: token, sharp: ThumbnailRequest.isSharp(image, for: pixels))
        }
    }

    private func cut(_ image: UIImage, stop: Int, token: UInt64, sharp isSharp: Bool) async {
        asked += 1
        if isSharp { sharp += 1 }
        let pixels = pixels
        let longest: CGFloat? = pairs[stop]?.form == .stacked || stop == wholeFirst || passing.contains(stop) ? wholePixels : nil
        let tone = readsTones
        let cut = await FilmImagePipeline.shared.cut(image, screen: pixels, whole: longest, tone: tone)
        guard !Task.isCancelled, loadTokens[stop] == token, let cut else { return }
        loads[stop] = nil
        loadTokens[stop] = nil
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
