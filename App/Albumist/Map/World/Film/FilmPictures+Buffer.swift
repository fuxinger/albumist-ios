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

    /// Tracked, single-flight fan-companion loader for `stop` (`M2`): cancelled automatically when `stop` leaves `keep`
    /// or when the film stops.
    func startFanLoadIfNeeded(_ stop: Int) {
        guard !passing.contains(stop), wholeFirst != stop,
              fanExtras[stop] == nil, fanLoads[stop] == nil, !fanAttempted.contains(stop)
        else { return }

        let cap = min(wholePixels, Self.fanPrintPixelCap)
        let pool = fanIDs.indices.contains(stop) ? fanIDs[stop] : (ids.indices.contains(stop) ? ids[stop] : [])
        var candidateIDs = Array(pool.prefix(4))
        if let secID = secondIDs[stop], !candidateIDs.contains(secID) {
            candidateIDs.insert(secID, at: min(1, candidateIDs.count))
        }

        var givenExtras: [UIImage] = []
        if candidateIDs.isEmpty {
            if readsTones, let secImg = givenSeconds[stop] {
                givenExtras.append(secImg)
            }
            if let mont = givenMontage[stop] {
                givenExtras.append(contentsOf: mont.prefix(2))
            }
        }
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
