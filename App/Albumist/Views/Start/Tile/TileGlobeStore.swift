import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The drawn earth of the tile "Weltkugel" (A197): drawn once (`EarthStill`) and kept in the caches of the app, one for the light and one
/// for the dark look, so that the tile has it at once at the next start. Drawn anew only for another newest trip, other countries, another
/// home country, look or size. What lies over the earth (`TileGlobe`) is kept with it: both always show the same trip.
///
/// After a new trip the tile first shows what it showed before, also over a new start of the app, until it is in sight: then the globe turns
/// to the new trip, once (`TileGlobe.turnSeconds`).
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

    /// The globe on its way to the new trip: the picture of now. A thing of its own, so that only what draws it follows each picture.
    @MainActor
    @Observable
    final class Turn {
        fileprivate(set) var part = 0.0
        fileprivate(set) var image: UIImage

        fileprivate init(image: UIImage) { self.image = image }
    }

    /// A globe as it is kept: the middles of countries, the places of the trips and the picture; never the home itself (docs/PRIVACY.md).
    private struct Kept: Codable, Sendable {
        var mark: String
        var trip: AlbumistID?
        var globe: TileGlobe
        var order: EarthStill.Order
        var picture: Data
    }

    private struct File: Codable, Sendable {
        var shown: Kept
        /// It turns to this one once it is in sight.
        var next: Kept?
    }

    /// What the tile shows; nil until the first picture is there: only the sea is seen.
    private(set) var shown: Shown?
    /// The new trip's globe, while the tile still shows the one before.
    private(set) var next: Shown?
    private(set) var turning: Turn?

    /// Counts up when the globe is to be drawn once more (`StartGlobe.wanted`): it could not be while the app was away.
    private(set) var tries = 0
    @ObservationIgnored private var isMissed = false

    func cameBack() {
        guard isMissed else { return }
        isMissed = false
        tries += 1
    }

    /// The picture kept from before, when it was made for the same trips and countries: shown while the places are not known yet.
    func showKept(for mark: String, isDark: Bool) async {
        guard !isThere(mark, isDark: isDark) else { return }
        guard let file = await Self.read(isDark: isDark), !Task.isCancelled else { return }
        guard (file.next ?? file.shown).mark == mark, file.shown.order.look == EarthStill.Order.look else { return }
        show(file, isNew: false)
    }

    /// The tile has the globe for these trips and countries, or turns to it.
    func isThere(_ mark: String, isDark: Bool) -> Bool { (next ?? shown).map { $0.mark == mark && $0.order.isDark == isDark } ?? false }

    /// Shows this globe, drawn now when no picture of it is kept. `turns`: from the one before, when its trip is new.
    func show(_ globe: TileGlobe, of trip: AlbumistID?, for mark: String, _ order: EarthStill.Order, turns: Bool) async {
        if let last = next ?? shown, last.mark == mark, last.trip == trip, last.globe == globe, last.order == order { return }
        let begun = BackOnScreen.shared.times, file = await Self.read(isDark: order.isDark)
        guard !Task.isCancelled else { return }
        var new = Kept(mark: mark, trip: trip, globe: globe, order: order, picture: Data()), isNew = false
        if let kept = [file?.next, file?.shown].compactMap({ $0 }).first(where: { $0.order == order }) {
            new.picture = kept.picture
        } else {
            switch await Self.drawn(order) {
            case .success(let picture): (new.picture, isNew) = (picture, true)
            case .failure(let error):
                // The sea alone stays. A drawing that was only broken off is no problem.
                guard !Task.isCancelled else { return }
                if BackOnScreen.shared.stayed(since: begun) { return EarthDiagnostics.store(tileProblem: error.message) }
                isMissed = true
                if BackOnScreen.shared.isOnScreen { cameBack() }
                return
            }
        }
        // Asked for something else meanwhile: that draws its own.
        guard !Task.isCancelled else { return }
        var now = File(shown: new)
        if turns, turning == nil, let before = file?.shown, Self.turns(from: before, to: new) { now = File(shown: before, next: new) }
        turning = nil
        show(now, isNew: isNew)
        await Self.write(now)
    }

    /// The tile is in sight: the globe turns to its new trip.
    func turn() async {
        guard turning == nil, let from = shown, let to = next else { return }
        let before = from.globe, globe = to.globe, scale = to.order.scale, marks = [from.mark, to.mark]
        let result = await EarthStill.turn(to: to.order, from: from.order, seconds: TileGlobe.turnSeconds) { part in
            globe.middle(turning: part, from: before)
        } show: { [self] picture in
            // A tap, or another globe is wanted by now.
            guard [shown?.mark, next?.mark] == marks else { return false }
            let image = UIImage(cgImage: picture.image, scale: scale, orientation: .up)
            if let turning {
                (turning.part, turning.image) = (picture.part, image)
            } else {
                turning = Turn(image: image)
            }
            return true
        }
        if case .success(let turned) = result { EarthDiagnostics.store(turned) }
        // Out of sight meanwhile, or it cannot be drawn: the new trip's globe is there without a turn.
        if next?.mark == to.mark { arrive() }
    }

    /// What the tile turns to is there now.
    func arrive() {
        guard let to = next else { return }
        if turning == nil {
            withAnimation(.easeInOut(duration: 0.35)) { shown = to }
        } else {
            shown = to
        }
        (next, turning) = (nil, nil)
        Task { await Self.keepArrived(isDark: to.order.isDark) }
    }

    /// With "Analyse neu aufbauen" the kept pictures go too.
    func forget() {
        (shown, next, turning) = (nil, nil, nil)
        for isDark in [false, true] { try? FileManager.default.removeItem(at: Self.file(isDark: isDark)) }
    }

    /// `isNew`: just drawn, so it comes softly also over the empty sea.
    private func show(_ file: File, isNew: Bool) {
        guard let now = Self.shown(file.shown) else { return }
        // It may stand there already.
        if shown?.mark != now.mark || shown?.trip != now.trip || shown?.globe != now.globe || shown?.order != now.order {
            withAnimation(shown == nil && !isNew ? nil : .easeInOut(duration: 0.35)) { shown = now }
        }
        next = file.next.flatMap { Self.shown($0) }
    }

    private static func shown(_ kept: Kept) -> Shown? {
        UIImage(data: kept.picture, scale: kept.order.scale).map {
            Shown(mark: kept.mark, trip: kept.trip, globe: kept.globe, order: kept.order, image: $0)
        }
    }

    /// Only to a trip that was not there before, and only between pictures of one kind.
    private static func turns(from before: Kept, to new: Kept) -> Bool {
        var order = before.order
        (order.middle, order.countries) = (new.order.middle, new.order.countries)
        return order == new.order && TileGlobe.turns(from: before.trip, to: new.trip) { "|\(before.mark)|".contains("|\($0.rawValue)|") }
    }

    // MARK: The file

    nonisolated private static func file(isDark: Bool) -> URL { URL.cachesDirectory.appending(path: "StartGlobe-\(isDark ? "dark" : "light").plist") }

    @concurrent
    nonisolated private static func read(isDark: Bool) async -> File? {
        guard let data = try? Data(contentsOf: file(isDark: isDark)) else { return nil }
        return try? PropertyListDecoder().decode(File.self, from: data)
    }

    @concurrent
    nonisolated private static func write(_ file: File) async { save(file) }

    nonisolated private static func save(_ kept: File) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(kept) else { return }
        try? data.write(to: file(isDark: kept.shown.order.isDark), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// The turn is over: at the next start the new trip's globe is there at once. The other look draws its own, without a turn.
    @concurrent
    nonisolated private static func keepArrived(isDark: Bool) async {
        if let data = try? Data(contentsOf: file(isDark: isDark)), let kept = try? PropertyListDecoder().decode(File.self, from: data),
           let next = kept.next { save(File(shown: next)) }
        try? FileManager.default.removeItem(at: file(isDark: !isDark))
    }

    /// The picture as it is kept.
    @concurrent
    nonisolated private static func drawn(_ order: EarthStill.Order) async -> Result<Data, EarthLoadError> {
        switch await EarthStill.drawn(order) {
        case .failure(let error): return .failure(error)
        case .success(let drawn):
            EarthDiagnostics.store(tileMilliseconds: drawn.milliseconds, megabytes: drawn.megabytes)
            let picture = UIImage(cgImage: drawn.image).pngData()
            return picture.map { .success($0) } ?? .failure(EarthLoadError(message: "PNG"))
        }
    }

    #if DEBUG
    /// AlbumistTests only: this globe, and the one it turns to once it is in sight.
    func setForTesting(_ shown: Shown?, next: Shown? = nil) { (self.shown, self.next, turning) = (shown, next, nil) }
    #endif
}
