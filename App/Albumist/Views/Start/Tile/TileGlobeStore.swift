import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The drawn earth of the tile "Weltkugel" (A197): drawn once (`EarthStill`) and kept in the caches of the app, one for the light and one
/// for the dark look, so that the tile has it at once at the next start. Drawn anew only for another newest trip, other countries, another
/// home country, look or size. What lies over the earth (`TileGlobe`) is kept with it: both always show the same trip.
@MainActor
@Observable
final class TileGlobeStore {
    static let shared = TileGlobeStore()

    struct Shown {
        /// What it was made for (`StartGlobe`), and the trip whose photo stands on it.
        var mark: String
        var trip: AlbumistID?
        var globe: TileGlobe
        var order: EarthStill.Order
        var image: UIImage
    }

    /// The file: the middles of countries, the places of the trips and the picture; never the home itself (docs/PRIVACY.md).
    private struct Kept: Codable, Sendable {
        var mark: String
        var trip: AlbumistID?
        var globe: TileGlobe
        var order: EarthStill.Order
        var picture: Data
    }

    /// What the tile shows; nil until the first picture is there: the table's own globe is white and empty.
    private(set) var shown: Shown?

    /// The picture kept from before, when it was made for the same trips and countries: shown while the places are not known yet.
    func showKept(for mark: String, isDark: Bool) async {
        guard shown?.mark != mark || shown?.order.isDark != isDark else { return }
        guard let kept = await Self.read(isDark: isDark), !Task.isCancelled, kept.mark == mark, kept.order.look == EarthStill.Order.look else { return }
        show(kept)
    }

    /// Shows this globe, drawn now when no picture of it is kept.
    func show(_ globe: TileGlobe, of trip: AlbumistID?, for mark: String, _ order: EarthStill.Order) async {
        if let shown, shown.mark == mark, shown.trip == trip, shown.globe == globe, shown.order == order { return }
        if let kept = await Self.read(isDark: order.isDark), kept.order == order {
            guard !Task.isCancelled else { return }
            let now = Kept(mark: mark, trip: trip, globe: globe, order: order, picture: kept.picture)
            show(now)
            if kept.mark != mark || kept.trip != trip || kept.globe != globe { await Self.write(now) }
            return
        }
        guard !Task.isCancelled else { return }
        switch await EarthStill.drawn(order) {
        case .success(let drawn):
            EarthDiagnostics.store(tileMilliseconds: drawn.milliseconds, megabytes: drawn.megabytes)
            // Asked for something else meanwhile: that draws its own.
            guard !Task.isCancelled else { return }
            let image = UIImage(cgImage: drawn.image, scale: order.scale, orientation: .up)
            withAnimation(.easeInOut(duration: 0.35)) { shown = Shown(mark: mark, trip: trip, globe: globe, order: order, image: image) }
            guard let picture = await Self.png(image) else { return }
            await Self.write(Kept(mark: mark, trip: trip, globe: globe, order: order, picture: picture))
        case .failure(let error):
            // The table's white globe stays. A drawing that was only broken off is no problem.
            if !Task.isCancelled { EarthDiagnostics.store(tileProblem: error.message) }
        }
    }

    /// With "Analyse neu aufbauen" the kept pictures go too.
    func forget() {
        shown = nil
        for isDark in [false, true] { try? FileManager.default.removeItem(at: Self.file(isDark: isDark)) }
    }

    private func show(_ kept: Kept) {
        guard let image = UIImage(data: kept.picture, scale: kept.order.scale) else { return }
        withAnimation(shown == nil ? nil : .easeInOut(duration: 0.35)) {
            shown = Shown(mark: kept.mark, trip: kept.trip, globe: kept.globe, order: kept.order, image: image)
        }
    }

    // MARK: The file

    nonisolated private static func file(isDark: Bool) -> URL { URL.cachesDirectory.appending(path: "StartGlobe-\(isDark ? "dark" : "light").plist") }

    @concurrent
    nonisolated private static func read(isDark: Bool) async -> Kept? {
        guard let data = try? Data(contentsOf: file(isDark: isDark)) else { return nil }
        return try? PropertyListDecoder().decode(Kept.self, from: data)
    }

    @concurrent
    nonisolated private static func write(_ kept: Kept) async {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(kept) else { return }
        try? data.write(to: file(isDark: kept.order.isDark), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    @concurrent
    nonisolated private static func png(_ image: UIImage) async -> Data? { image.pngData() }

    #if DEBUG
    /// AlbumistTests only: this globe without Metal, over a plain picture.
    func setForTesting(_ shown: Shown?) { self.shown = shown }
    #endif
}
