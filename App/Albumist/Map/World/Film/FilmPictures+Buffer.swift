import CoreGraphics
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

struct FilmDecodedPrint: @unchecked Sendable {
    let image: UIImage
    let focus: UnitPoint
    let aspect: Double
}

extension FilmPictures {
    func fanPhotoCount(for stop: Int) -> Int {
        guard !passing.contains(stop), pairs[stop] == nil else { return 0 }
        let leadCount = (whole[stop] != nil || large[stop] != nil) ? 1 : 0
        return leadCount + (fanExtras[stop]?.count ?? 0)
    }

    func fanAspects(for stop: Int) -> [Double] {
        var list: [Double] = []
        if let lead = whole[stop] ?? large[stop] {
            list.append(Double(lead.size.width / max(lead.size.height, 1)))
        }
        if let extras = fanExtras[stop] {
            list.append(contentsOf: extras.map(\.aspect))
        }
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
        if let extras = fanExtras[stop], extras.indices.contains(index - 1) {
            let item = extras[index - 1]
            return (item.image, item.focus)
        }
        return (large[stop], focus[stop] ?? .center)
    }

    /// Weg A startup buffer: force-decodes opening trio, initial stop images + fan companions, and finale prints
    /// into display-ready bitmaps before playback begins (`~2.8 s` ceiling so offline/busy Photos never hangs).
    func preloadInitialBuffer() async {
        let count = max(ids.count, given?.count ?? 0)
        let initialStops = Array(0..<min(count, 6))
        keep(initialStops)
        loadColdOpenIfNeeded()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { [weak self] in
                await self?.decodeColdTrioIfNeeded()
            }
            group.addTask { [weak self] in
                await self?.decodeFinalePrintsIfNeeded()
            }
            for stop in initialStops {
                group.addTask { [weak self] in
                    await self?.decodeFanExtrasIfNeeded(for: stop)
                }
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(2_800))
            }
            var completed = 0
            let workTasks = 2 + initialStops.count
            while completed < workTasks, await group.next() != nil {
                completed += 1
                let readyStops = initialStops.prefix(2).allSatisfy { self.large[$0] != nil || self.missing.contains($0) }
                if completed >= workTasks && readyStops { break }
            }
            group.cancelAll()
        }
    }

    func decodeColdTrioIfNeeded() async {
        guard !coldOpenTrioIDs.isEmpty, coldTrio.isEmpty else { return }
        let cap = wholePixels
        var built: [FilmDecodedPrint] = []
        for id in coldOpenTrioIDs.prefix(3) {
            guard !Task.isCancelled else { return }
            if let decoded = await Self.fetchDecodedPrint(id: id, longest: cap) {
                built.append(decoded)
            }
        }
        guard !Task.isCancelled, !built.isEmpty else { return }
        coldTrio = built.map(\.image)
        coldTrioFocus = built.map(\.focus)
        if coldLarge == nil, let first = built.first {
            coldLarge = first.image
            coldFocus = first.focus
        }
    }

    func decodeFanExtrasIfNeeded(for stop: Int) async {
        guard !passing.contains(stop), pairs[stop] == nil, fanExtras[stop] == nil else { return }
        let pool = fanIDs.indices.contains(stop) ? fanIDs[stop] : (ids.indices.contains(stop) ? ids[stop] : [])
        let startIdx = min((choice[stop] ?? 0) + 1, pool.count)
        let extraIDs = Array(pool.dropFirst(startIdx).prefix(3))
        guard !extraIDs.isEmpty else { return }
        let cap = wholePixels
        var built: [FilmDecodedPrint] = []
        for id in extraIDs {
            guard !Task.isCancelled else { return }
            if let decoded = await Self.fetchDecodedPrint(id: id, longest: cap) {
                built.append(decoded)
            }
        }
        guard !Task.isCancelled, !built.isEmpty else { return }
        fanExtras[stop] = built
    }

    func decodeFinalePrintsIfNeeded() async {
        guard !finaleIDs.isEmpty, finalePrints.isEmpty else { return }
        let target = CGSize(width: 240, height: 308)
        for (stop, id) in finaleIDs {
            guard !Task.isCancelled else { return }
            let fetch = await ThumbnailCache.shared.cover(for: id, pixels: target)
            guard !Task.isCancelled, case .image(let img, _) = fetch else { continue }
            if let prepared = await FilmImagePipeline.shared.whole(img, longest: 320), !Task.isCancelled {
                finalePrints[stop] = prepared
            }
        }
    }

    private static func fetchDecodedPrint(id: AssetID, longest: CGFloat) async -> FilmDecodedPrint? {
        let size = CGSize(width: longest, height: longest)
        let fetch = await ThumbnailCache.shared.cover(for: id, pixels: size)
        guard !Task.isCancelled, case .image(let raw, _) = fetch else { return nil }
        guard let drawn = await FilmImagePipeline.shared.whole(raw, longest: longest) else { return nil }
        let aspect = Double(drawn.size.width / max(drawn.size.height, 1))
        let focus = await Task.detached(priority: .userInitiated) { () -> UnitPoint in
            if let cg = drawn.cgImage {
                let scene = FilmDepthExtractor.analyzeScene(cg)
                let framing = FilmPhotoFraming.plan(
                    imageAspect: aspect,
                    screenAspect: 0.75,
                    focus: (x: Double(scene.focus.x), y: Double(scene.focus.y)),
                    faces: scene.faces,
                    salientBoxes: scene.salientBoxes,
                    isPaired: true,
                    edition: .journey
                )
                return UnitPoint(
                    x: framing.cropWindow.x + framing.focusX * framing.cropWindow.width,
                    y: framing.cropWindow.y + framing.focusY * framing.cropWindow.height
                )
            }
            return UnitPoint(x: 0.5, y: aspect < 1 ? 0.36 : 0.44)
        }.value
        return FilmDecodedPrint(image: drawn, focus: focus, aspect: aspect)
    }
}
