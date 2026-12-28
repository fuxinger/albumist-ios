import CoreGraphics
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

struct FilmDecodedPrint: @unchecked Sendable {
    let id: AssetID?
    let image: UIImage
    let focus: UnitPoint
    let aspect: Double
}

extension FilmPictures {
    static let fanPrintPixelCap: CGFloat = 1_280
    /// How long the film's start waits for its first photos at most (`preloadInitialBuffer`).
    #if DEBUG
    /// The Mac proof waits longer: the simulator had only one of the opening's three photos ready in this time, so the
    /// recording did not show the opening an iPhone shows (22.12.2026).
    static var openingWait: Duration = .milliseconds(1_400)
    #else
    static let openingWait: Duration = .milliseconds(1_400)
    #endif

    /// The photo the film's end shows of `stop`, for the album that closes it (`TravelBookFarewellPlayer.Title`).
    func closingPhoto(of stop: Int) -> AssetID? { finalePrints[stop] == nil ? leadAssetID[stop] : finaleIDs[stop] }

    /// Filtered fan companion prints for `stop`, dynamically excluding `leadAssetID[stop]` so a fallback change of the
    /// lead photo (`choice[stop]`) can never show the same photo twice in one stop fan (`M4`).
    func resolvedFanExtras(for stop: Int) -> [FilmDecodedPrint] {
        guard let raw = fanExtras[stop], !raw.isEmpty else { return [] }
        let leadID = leadAssetID[stop]
        return raw.filter { item in
            guard let itemID = item.id, let leadID else { return true }
            return itemID != leadID
        }
    }

    func fanPhotoCount(for stop: Int) -> Int {
        guard !passing.contains(stop), wholeFirst != stop else { return 0 }
        let leadCount = (whole[stop] != nil || large[stop] != nil) ? 1 : 0
        guard leadCount > 0 else { return 0 }
        return leadCount + resolvedFanExtras(for: stop).count
    }

    func fanAspects(for stop: Int) -> [Double] {
        var list: [Double] = []
        if let lead = whole[stop] ?? large[stop] {
            list.append(Double(lead.size.width / max(lead.size.height, 1)))
        }
        list.append(contentsOf: resolvedFanExtras(for: stop).map(\.aspect))
        return list
    }

    func fanAsset(_ index: Int, for stop: Int) -> (image: UIImage?, focus: UnitPoint) {
        if index == 0 {
            if let w = whole[stop] {
                let cut = cutWindow[stop] ?? CGRect(x: 0, y: 0, width: 1, height: 1)
                let f = focus[stop] ?? .center
                return (w, UnitPoint(x: cut.minX + f.x * cut.width, y: cut.minY + f.y * cut.height))
            }
            return (large[stop], focus[stop] ?? .center)
        }
        let extras = resolvedFanExtras(for: stop)
        if extras.indices.contains(index - 1) {
            let item = extras[index - 1]
            return (item.image, item.focus)
        }
        return (large[stop], focus[stop] ?? .center)
    }

    /// The photos the fan of `stop` chooses from: the plan's, else the stop's own, with the second of its pair.
    nonisolated static func fanCandidates(_ stop: Int, fans: [[AssetID]], ids: [[AssetID]], seconds: [Int: AssetID]) -> [AssetID] {
        let pool = fans.indices.contains(stop) ? fans[stop] : (ids.indices.contains(stop) ? ids[stop] : [])
        var candidates = Array(pool.prefix(4))
        if let second = seconds[stop], !candidates.contains(second) { candidates.insert(second, at: min(1, candidates.count)) }
        return candidates
    }

    /// The pictures given for the fan of `stop` beside its first one, where the film has no photos of its own (the Mac proof).
    nonisolated static func givenFanExtras(_ stop: Int, seconds: [Int: UIImage], montage: [Int: [UIImage]]) -> [UIImage] {
        [seconds[stop]].compactMap { $0 } + (montage[stop] ?? []).prefix(2)
    }

    /// Tracked, single-flight fan-companion loader for `stop` (`M2`): cancelled automatically when `stop` leaves `keep`
    /// or when the film stops.
    func startFanLoadIfNeeded(_ stop: Int) {
        guard !passing.contains(stop), wholeFirst != stop,
              fanExtras[stop] == nil, fanLoads[stop] == nil, !fanAttempted.contains(stop)
        else { return }

        let cap = min(wholePixels, Self.fanPrintPixelCap)
        let candidateIDs = Self.fanCandidates(stop, fans: fanIDs, ids: ids, seconds: secondIDs)
        let givenExtras = candidateIDs.isEmpty ? Self.givenFanExtras(stop, seconds: readsTones ? givenSeconds : [:], montage: givenMontage) : []
        guard candidateIDs.count >= 2 || !givenExtras.isEmpty else {
            fanAttempted.insert(stop)
            return
        }

        let token = issueBuildToken()
        fanTokens[stop] = token
        let currentLead = leadAssetID[stop] ?? candidateIDs.first
        let extraIDs = Array(candidateIDs.filter { $0 != currentLead }.prefix(3))
        fanLoads[stop] = Task { [weak self] in
            let built = await Self.prints(given: Array(givenExtras.prefix(3)), ids: extraIDs, longest: cap)
            guard !Task.isCancelled, let self, self.fanTokens[stop] == token else { return }
            self.fanLoads[stop] = nil
            self.fanTokens[stop] = nil
            self.fanAttempted.insert(stop)
            if !built.isEmpty {
                self.fanExtras[stop] = built
            }
        }
    }

    func startColdTrioLoadIfNeeded() {
        guard coldTrio.isEmpty, trioLoad == nil else { return }
        let cap = min(wholePixels, Self.fanPrintPixelCap)
        let trioIDs = Array(coldOpenTrioIDs.prefix(3))
        var fallbackGiven: [UIImage] = []
        if trioIDs.isEmpty, !hasDedicatedColdOpen, let unwrapped = given?.compactMap({ $0 }), unwrapped.count >= 3 {
            let mid = unwrapped.count / 2
            fallbackGiven = [unwrapped[0], unwrapped[mid], unwrapped[unwrapped.count - 1]]
        }
        guard trioIDs.count >= 2 || fallbackGiven.count >= 2 else { return }

        trioLoad = Task { [weak self] in
            let built = await Self.prints(given: fallbackGiven, ids: trioIDs, longest: cap)
            guard !Task.isCancelled, let self else { return }
            self.trioLoad = nil
            guard built.count >= 2, !self.hasOpened else { return }
            self.coldTrio = built.map(\.image)
            self.coldTrioFocus = built.map(\.focus)
            if self.coldLarge == nil, let first = built.first {
                self.coldLarge = first.image
                self.coldFocus = first.focus
            }
        }
    }

    func releaseColdOpen() {
        coldLoad?.cancel()
        coldLoad = nil
        trioLoad?.cancel()
        trioLoad = nil
        coldLarge = nil
        coldFocus = nil
        coldTrio.removeAll()
        coldTrioFocus.removeAll()
        hasOpened = false
    }

    func startFinaleLoadIfNeeded() {
        guard !finaleIDs.isEmpty, finalePrints.isEmpty, finaleLoad == nil else { return }
        let pairsToLoad = finaleIDs
        finaleLoad = Task { [weak self] in
            let target = CGSize(width: 240, height: 308)
            for (stop, id) in pairsToLoad {
                guard !Task.isCancelled else { return }
                let fetch = await ThumbnailCache.shared.cover(for: id, pixels: target)
                guard !Task.isCancelled, case .image(let img, _) = fetch,
                      ThumbnailRequest.isSharp(img, for: target) else { continue }
                if let prepared = await FilmImagePipeline.shared.whole(img, longest: 320),
                   !Task.isCancelled, let self {
                    self.finalePrints[stop] = prepared
                }
            }
            self?.finaleLoad = nil
        }
    }

    /// Bounded startup warm-up (`M2`, `K6`): triggers tracked loads once without duplicate tasks and polls up to a real
    /// `1.4 s` wall-clock cap (`openingWait`) so `prepare()` never hangs on slow storage or Vision queues.
    func preloadInitialBuffer() async {
        let count = max(ids.count, given?.count ?? 0)
        let initial = Array(0..<min(count, 2))
        keep(initial)
        loadColdOpenIfNeeded()
        startColdTrioLoadIfNeeded()
        startFinaleLoadIfNeeded()

        let deadline = ContinuousClock.now + Self.openingWait
        while ContinuousClock.now < deadline, !Task.isCancelled {
            let stop0Ready = initial.isEmpty || large[0] != nil || missing.contains(0)
            // The opening's three photos too, not only its first (22.12.2026): later they would no longer show.
            let coldReady = trioLoad == nil && (coldLoad == nil || !coldTrio.isEmpty || coldLarge != nil || coldFailed)
            if stop0Ready && coldReady { break }
            try? await Task.sleep(for: .milliseconds(30))
        }
    }

    /// The `given` photos as prints or, without any, those of `ids` the iPhone has sharp; nothing once cancelled.
    private static func prints(given: [UIImage], ids: [AssetID], longest: CGFloat) async -> [FilmDecodedPrint] {
        var built: [FilmDecodedPrint] = []
        for raw in given {
            guard !Task.isCancelled else { return [] }
            if let item = await decodeRawPrint(raw, id: nil, longest: longest) { built.append(item) }
        }
        guard given.isEmpty else { return built }
        for id in ids {
            guard !Task.isCancelled else { return [] }
            if let item = await fetchSharpDecodedPrint(id: id, longest: longest) { built.append(item) }
        }
        return built
    }

    private static func fetchSharpDecodedPrint(id: AssetID, longest: CGFloat) async -> FilmDecodedPrint? {
        let size = CGSize(width: longest, height: longest)
        let fetch = await ThumbnailCache.shared.cover(for: id, pixels: size)
        guard !Task.isCancelled, case .image(let raw, _) = fetch,
              ThumbnailRequest.isSharp(raw, for: size) else { return nil }
        return await decodeRawPrint(raw, id: id, longest: longest)
    }

    private static func decodeRawPrint(_ raw: UIImage, id: AssetID?, longest: CGFloat) async -> FilmDecodedPrint? {
        guard let drawn = await FilmImagePipeline.shared.whole(raw, longest: longest), !Task.isCancelled else {
            return nil
        }
        let aspect = Double(drawn.size.width / max(drawn.size.height, 1))
        let pt = await FilmImagePipeline.shared.framingFocus(drawn, aspect: aspect)
        guard !Task.isCancelled else { return nil }
        return FilmDecodedPrint(id: id, image: drawn, focus: UnitPoint(x: pt.x, y: pt.y), aspect: aspect)
    }
}

extension FilmRequest {
    /// How many photos each stop has for its fan, as far as that is known before any is loaded (`FilmPictures.fanPhotoCount`).
    func fanCounts(_ plan: FilmJourneyProfile?) -> [Int] {
        stops.indices.map { stop in
            let own = FilmPictures.fanCandidates(stop, fans: plan?.fanPhotos ?? [], ids: photos, seconds: plan?.seconds ?? [:]).count
            guard own == 0, let given, given.indices.contains(stop), given[stop] != nil else { return own }
            return 1 + FilmPictures.givenFanExtras(stop, seconds: plan?.lineTones == true ? givenSeconds : [:], montage: givenMontage).count
        }
    }
}
