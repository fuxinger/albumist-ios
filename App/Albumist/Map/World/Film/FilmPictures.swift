import CoreGraphics
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

@MainActor @Observable
final class FilmPictures {
    private(set) var large: [Int: UIImage] = [:]
    private(set) var soft: [Int: UIImage] = [:]
    private(set) var round: [Int: UIImage] = [:]
    private(set) var gallery: [Int: UIImage] = [:]
    private(set) var focus: [Int: UnitPoint] = [:]
    private(set) var missing: Set<Int> = []
    private(set) var second: [Int: UIImage] = [:]
    private(set) var whole: [Int: UIImage] = [:]
    private(set) var cutWindow: [Int: CGRect] = [:]
    /// Face-safe / panoramic staging choice and 2.5D depth maps for the currently resident stops (`Sprint C`).
    private(set) var presentation: [Int: FilmPhotoPresentation] = [:]
    private(set) var depthLarge: [Int: FilmDepthMap] = [:]
    private(set) var depthWhole: [Int: FilmDepthMap] = [:]
    private(set) var montage: [Int: [FilmMontageBeatAsset]] = [:]
    var coldLarge: UIImage?
    var coldFocus: UnitPoint?
    private(set) var coldFailed = false
    var coldTrio: [UIImage] = []
    var coldTrioFocus: [UnitPoint] = []
    /// The film runs: photos for its opening that arrive only now no longer change it (`startColdTrioLoadIfNeeded`).
    var hasOpened = false
    var fanExtras: [Int: [FilmDecodedPrint]] = [:]
    var finalePrints: [Int: UIImage] = [:]
    var leadAssetID: [Int: AssetID] = [:]
    /// The photos of the landings that take their time (`showcases`, `TripFlight.Visit.show`), taken apart (`startCutout`).
    var cutouts: [Int: FilmCutoutPictures] = [:]
    /// The photos that swing on their card in the fan (`startSwing`).
    var swings: [Int: FilmSwingPictures] = [:]

    @ObservationIgnored var showcases: [Int: FilmShowcaseWanted] = [:]
    @ObservationIgnored var cutoutLoads: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored var swingLoads: [Int: Task<Void, Never>] = [:]
    /// How long each photo asked for that took and what came of it, for the report and the Mac proof's log.
    @ObservationIgnored var swingAnswers: [Int: (seconds: Double, note: String)] = [:]
    @ObservationIgnored private(set) var hues: [Int: Double] = [:]
    @ObservationIgnored let pairs: [Int: PhotoPair]
    @ObservationIgnored let wholeFirst: Int?
    @ObservationIgnored let passing: Set<Int>
    @ObservationIgnored let highlightStop: Int?
    @ObservationIgnored let secondIDs: [Int: AssetID]
    @ObservationIgnored let givenSeconds: [Int: UIImage]
    @ObservationIgnored let givenMontage: [Int: [UIImage]]
    @ObservationIgnored let coldOpenID: AssetID?
    @ObservationIgnored let coldOpenTrioIDs: [AssetID]
    @ObservationIgnored let fanIDs: [[AssetID]]
    @ObservationIgnored let finaleIDs: [Int: AssetID]
    @ObservationIgnored let givenColdOpen: UIImage?
    @ObservationIgnored private var fallbackPreview: [Int: UIImage] = [:]
    @ObservationIgnored let readsTones: Bool
    @ObservationIgnored let enablesDepth: Bool
    @ObservationIgnored private var secondLoads: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var secondTokens: [Int: UInt64] = [:]
    @ObservationIgnored private var montageLoads: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var montageTokens: [Int: UInt64] = [:]
    @ObservationIgnored var fanLoads: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored var fanTokens: [Int: UInt64] = [:]
    @ObservationIgnored var fanAttempted: Set<Int> = []
    @ObservationIgnored var coldLoad: Task<Void, Never>?
    @ObservationIgnored var trioLoad: Task<Void, Never>?
    @ObservationIgnored var finaleLoad: Task<Void, Never>?
    @ObservationIgnored private var secondUnanswered: Set<Int> = []
    @ObservationIgnored private var unavailableSeconds: Set<Int> = []

    @ObservationIgnored let ids: [[AssetID]]
    nonisolated static let choices = 3
    @ObservationIgnored private var choice: [Int: Int] = [:]
    @ObservationIgnored let given: [UIImage?]?
    @ObservationIgnored let pixels: CGSize
    @ObservationIgnored var arrived: @MainActor (Int) -> Void = { _ in }
    @ObservationIgnored private var loads: [Int: Task<Void, Never>] = [:]
    @ObservationIgnored private var loadTokens: [Int: UInt64] = [:]
    @ObservationIgnored private var nextToken: UInt64 = 0
    @ObservationIgnored private(set) var asked = 0
    @ObservationIgnored private(set) var sharp = 0
    @ObservationIgnored private(set) var unanswered: Set<Int> = []

    nonisolated static let roundSide: CGFloat = 34
    nonisolated static let longestPrintPixels: CGFloat = 1_800
    nonisolated static let printPixelShare: CGFloat = 0.72
    nonisolated static let retryDelay: Duration = .milliseconds(200)

    init(ids: [[AssetID]], pixels: CGSize, given: [UIImage?]? = nil, pairs: [Int: PhotoPair] = [:],
         wholeFirst: Int? = nil, secondIDs: [Int: AssetID] = [:], givenSeconds: [Int: UIImage] = [:],
         passing: Set<Int> = [], readsTones: Bool = false, coldOpenID: AssetID? = nil,
         givenColdOpen: UIImage? = nil, enablesDepth: Bool = false, highlightStop: Int? = nil,
         givenMontage: [Int: [UIImage]] = [:], coldOpenTrioIDs: [AssetID] = [],
         fanIDs: [[AssetID]] = [], finaleIDs: [Int: AssetID] = [:]) {
        self.ids = ids
        self.readsTones = readsTones
        self.passing = passing
        self.pixels = pixels
        self.given = given
        self.pairs = pairs
        self.wholeFirst = wholeFirst
        self.secondIDs = secondIDs
        self.givenSeconds = givenSeconds
        self.coldOpenID = coldOpenID
        self.coldOpenTrioIDs = coldOpenTrioIDs
        self.fanIDs = fanIDs
        self.finaleIDs = finaleIDs
        self.givenColdOpen = givenColdOpen
        self.enablesDepth = enablesDepth
        self.highlightStop = highlightStop
        self.givenMontage = givenMontage
    }

    var hasDedicatedColdOpen: Bool { coldOpenID != nil || givenColdOpen != nil }

    var wholePixels: CGFloat {
        max(min(max(pixels.width, pixels.height) * Self.printPixelShare, Self.longestPrintPixels), 1)
    }

    func showsOtherThanBest(_ stop: Int) -> Bool { (choice[stop] ?? 0) > 0 || missing.contains(stop) }

    func issueBuildToken() -> UInt64 { issueToken() }

    private func issueToken() -> UInt64 {
        nextToken &+= 1
        return nextToken
    }

    private func nextCandidateIndex(for stop: Int, after index: Int) -> Int? {
        guard ids.indices.contains(stop) else { return nil }
        let forbidden = pairs[stop] != nil ? secondIDs[stop] : nil
        var candidate = index + 1
        while ids[stop].indices.contains(candidate) {
            if ids[stop][candidate] != forbidden { return candidate }
            candidate += 1
        }
        return nil
    }

    func loadColdOpenIfNeeded() {
        guard hasDedicatedColdOpen, coldLarge == nil, coldLoad == nil, !coldFailed else { return }
        let pixels = pixels
        if let image = givenColdOpen {
            coldLoad = Task { [weak self] in
                let cut = await FilmImagePipeline.shared.cut(image, screen: pixels, whole: nil, tone: false)
                guard !Task.isCancelled, let self else { return }
                self.coldLoad = nil
                if let cut {
                    self.coldLarge = cut.large
                    self.coldFocus = UnitPoint(x: cut.focus.x, y: cut.focus.y)
                } else {
                    self.coldFailed = true
                }
            }
            return
        }
        guard let id = coldOpenID else {
            coldFailed = true
            return
        }
        coldLoad = Task { [weak self] in
            let fetch = await ThumbnailCache.shared.cover(for: id, pixels: pixels)
            guard !Task.isCancelled, let self else { return }
            guard case .image(let image, _) = fetch else {
                self.coldLoad = nil
                self.coldFailed = true
                return
            }
            let cut = await FilmImagePipeline.shared.cut(image, screen: pixels, whole: nil, tone: false)
            guard !Task.isCancelled else { return }
            self.coldLoad = nil
            if let cut {
                self.coldLarge = cut.large
                self.coldFocus = UnitPoint(x: cut.focus.x, y: cut.focus.y)
            } else {
                self.coldFailed = true
            }
        }
    }

    func keep(_ stops: [Int]) {
        let count = max(ids.count, given?.count ?? 0)
        let wanted = Set(stops.filter { $0 >= 0 && $0 < count })
        keepCutouts(wanted)
        keepSwings(wanted)
        for stop in large.keys where !wanted.contains(stop) { large[stop] = nil; soft[stop] = nil; focus[stop] = nil }
        for stop in second.keys where !wanted.contains(stop) { second[stop] = nil }
        for stop in whole.keys where !wanted.contains(stop) { whole[stop] = nil; cutWindow[stop] = nil }
        for stop in presentation.keys where !wanted.contains(stop) { presentation[stop] = nil }
        for stop in depthLarge.keys where !wanted.contains(stop) { depthLarge[stop] = nil }
        for stop in depthWhole.keys where !wanted.contains(stop) { depthWhole[stop] = nil }
        for stop in montage.keys where !wanted.contains(stop) { montage[stop] = nil }
        for stop in fanExtras.keys where !wanted.contains(stop) { fanExtras[stop] = nil; fanAttempted.remove(stop) }
        for (stop, load) in fanLoads where !wanted.contains(stop) { load.cancel(); fanLoads[stop] = nil; fanTokens[stop] = nil }
        for (stop, load) in montageLoads where !wanted.contains(stop) { load.cancel(); montageLoads[stop] = nil; montageTokens[stop] = nil }
        for (stop, load) in loads where !wanted.contains(stop) { load.cancel(); loads[stop] = nil; loadTokens[stop] = nil }
        for (stop, load) in secondLoads where !wanted.contains(stop) { load.cancel(); secondLoads[stop] = nil; secondTokens[stop] = nil }
        for stop in wanted.sorted() where large[stop] == nil && loads[stop] == nil && !missing.contains(stop) { load(stop) }
        for stop in wanted.sorted() where pairs[stop] != nil && second[stop] == nil && secondLoads[stop] == nil
            && !unavailableSeconds.contains(stop) { fetchSecond(stop) }
        for stop in wanted.sorted() where stop == highlightStop && pairs[stop] == nil && !passing.contains(stop)
            && montage[stop] == nil && montageLoads[stop] == nil { fetchMontage(stop) }
        for stop in wanted.sorted() { startFanLoadIfNeeded(stop) }
    }

    func releaseFinished(keepingLarge keptStop: Int? = nil) {
        cancelTasks()
        keepCutouts([])
        endSwings()
        releaseColdOpen()
        for stop in large.keys where stop != keptStop { large[stop] = nil }
        soft.removeAll(); focus.removeAll(); second.removeAll()
        whole.removeAll(); cutWindow.removeAll(); presentation.removeAll()
        depthLarge.removeAll(); depthWhole.removeAll(); montage.removeAll()
        fanExtras.removeAll(); fanAttempted.removeAll(); fallbackPreview.removeAll()
    }

    func stopAll() {
        releaseFinished(keepingLarge: nil)
        finaleLoad?.cancel()
        finaleLoad = nil
        gallery.removeAll()
        finalePrints.removeAll()
    }

    private func cancelTasks() {
        for load in loads.values { load.cancel() }
        loads.removeAll(); loadTokens.removeAll()
        for load in secondLoads.values { load.cancel() }
        secondLoads.removeAll(); secondTokens.removeAll()
        for load in montageLoads.values { load.cancel() }
        montageLoads.removeAll(); montageTokens.removeAll()
        for load in fanLoads.values { load.cancel() }
        fanLoads.removeAll(); fanTokens.removeAll()
    }

    private func fetchMontage(_ stop: Int) {
        let extras = givenMontage[stop] ?? []
        let startIdx = (choice[stop] ?? 0) + 1
        let extraIDs = ( extras.isEmpty && given == nil && ids.indices.contains(stop) && startIdx < ids[stop].count )
            ? Array(ids[stop].dropFirst(startIdx).prefix(2)) : []
        guard !extras.isEmpty || !extraIDs.isEmpty else { return }
        let token = issueToken(), px = pixels, depth = enablesDepth
        montageTokens[stop] = token
        montageLoads[stop] = Task { [weak self] in
            let built = await Self.buildMontageAssets(givenImages: Array(extras.prefix(2)), assetIDs: extraIDs,
                                                      pixels: px, wantsDepth: depth)
            guard !Task.isCancelled, let self, self.montageTokens[stop] == token else { return }
            self.montageLoads[stop] = nil
            self.montageTokens[stop] = nil
            if !built.isEmpty { self.montage[stop] = built }
        }
    }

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
                    self.secondUnanswered.insert(stop)
                    try? await Task.sleep(for: Self.retryDelay)
                    guard !Task.isCancelled, self.secondTokens[stop] == token else { return }
                    self.secondLoads[stop] = nil
                    self.secondTokens[stop] = nil
                    self.fetchSecond(stop)
                } else {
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
            loads[stop] = Task { [weak self] in
                await self?.cut(image, stop: stop, assetID: nil, token: token, sharp: true)
            }
            return
        }
        let index = choice[stop] ?? 0
        guard ids.indices.contains(stop), ids[stop].indices.contains(index) else {
            if let preview = fallbackPreview.removeValue(forKey: stop) {
                let token = issueToken()
                loadTokens[stop] = token
                loads[stop] = Task { [weak self] in await self?.cut(preview, stop: stop, assetID: nil, token: token, sharp: false) }
            } else { missing.insert(stop) }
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
                    self.unanswered.insert(stop)
                    try? await Task.sleep(for: Self.retryDelay)
                    guard !Task.isCancelled, self.loadTokens[stop] == token else { return }
                } else {
                    self.choice[stop] = index + 1
                }
                self.loads[stop] = nil
                self.loadTokens[stop] = nil
                self.load(stop)
                return
            }
            let isSharp = ThumbnailRequest.isSharp(image, for: pixels)
            if !isSharp, let nextIdx = self.nextCandidateIndex(for: stop, after: index) {
                if self.fallbackPreview[stop] == nil { self.fallbackPreview[stop] = image }
                self.choice[stop] = nextIdx
                self.loads[stop] = nil; self.loadTokens[stop] = nil; self.load(stop)
                return
            }
            self.fallbackPreview[stop] = nil
            await self.cut(image, stop: stop, assetID: id, token: token, sharp: isSharp)
        }
    }

    private func cut(_ image: UIImage, stop: Int, assetID: AssetID?, token: UInt64, sharp isSharp: Bool) async {
        asked += 1
        if isSharp { sharp += 1 }
        let pixels = pixels
        let isPaired = pairs[stop] != nil
        let needsWhole = pairs[stop]?.form == .stacked || stop == wholeFirst || passing.contains(stop) || showcases[stop] != nil
        let swings = maySwing(stop)
        let cut = await FilmImagePipeline.shared.cut(
            image,
            screen: pixels,
            whole: needsWhole || swings ? wholePixels : nil,
            tone: readsTones,
            assetID: assetID,
            isPaired: isPaired,
            wantsDepth: enablesDepth && !passing.contains(stop)
        )
        guard !Task.isCancelled, loadTokens[stop] == token, let cut else { return }
        loads[stop] = nil
        loadTokens[stop] = nil
        if let assetID { leadAssetID[stop] = assetID }
        large[stop] = cut.large
        soft[stop] = cut.soft
        focus[stop] = UnitPoint(x: cut.focus.x, y: cut.focus.y)
        presentation[stop] = cut.presentation
        if let hue = cut.hue { hues[stop] = hue }
        let staysWhole = needsWhole || cut.presentation == .editorialPrint
        if let all = cut.whole, staysWhole {
            whole[stop] = all
            cutWindow[stop] = cut.window
        }
        depthLarge[stop] = cut.depthLarge
        depthWhole[stop] = cut.depthWhole
        if gallery[stop] == nil, let print = cut.gallery {
            gallery[stop] = print
        }
        if round[stop] == nil {
            round[stop] = cut.round
            arrived(stop)
        }
        startCutout(stop)
        // On its card lies the whole photo, or the part of it that fills the screen (`fanAsset`).
        if swings, let all = cut.whole { startSwing(stop, whole: all, window: cut.window, isWhole: staysWhole) }
    }
}
