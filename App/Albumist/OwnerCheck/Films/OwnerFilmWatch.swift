#if ALBUMIST_OWNER
import Metal
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// Hears from a film that plays for the self-test how it went, and knows what it had: once it is gone, what of that is still there
/// (`OwnerFilm.Left`). It holds nothing of the film itself.
@MainActor
final class OwnerFilmWatch {
    private struct Thing {
        weak var object: AnyObject?
        var name: String
        var megabytes: Int?
        /// It was on the screen before the film.
        var isBefore: Bool
    }

    private(set) var measured: FilmMeasurement?
    private weak var player: FilmPlayer?
    private var things: [Thing] = []
    private var looked: ContinuousClock.Instant?

    /// The album's canvases stand for some seconds each.
    private static let pause = Duration.seconds(3)

    /// `before`: what is on the screen already, under the film, is none of its own.
    init() { layers(isBefore: true) }

    func plays(_ player: FilmPlayer) {
        self.player = player
        look()
    }

    func ended(_ film: FilmMeasurement) {
        if measured == nil { measured = film }
    }

    /// What the film has now, every few seconds: its map, its photos and its album come and go, and so do the pictures the graphics chip draws into.
    func look() {
        let now = ContinuousClock.now
        guard looked.map({ now - $0 >= Self.pause }) ?? true else { return }
        looked = now
        layers(isBefore: false)
        guard let player else { return }
        let all: [(String, AnyObject?)] = [
            ("film", player), ("film's map", player.map), ("map of Apple", player.map.view), ("photos", player.pictures), ("light line", player.map.light),
            ("ground pictures", player.map.flightGround), ("album", player.book), ("album's end", player.farewell), ("own landscape", player.own),
        ]
        for (name, object) in all { if let object { note(object, name) } }
    }

    /// To be asked when the film is off the screen for some seconds.
    func left() -> OwnerFilm.Left {
        let now = FilmMemory.reading()
        let all = Dictionary(grouping: things.filter { !$0.isBefore }, by: \.name).map { name, some -> OwnerFilm.Left.Thing in
            let stay = some.filter { $0.object != nil }, sizes = stay.compactMap(\.megabytes)
            return OwnerFilm.Left.Thing(name: name, had: some.count, stays: stay.count, megabytes: sizes.isEmpty ? nil : sizes.reduce(0, +))
        }
        return .init(graphics: now?.graphics, whole: now?.whole, globe: EarthRenderer.megabytes, things: all.sorted { $0.name < $1.name })
    }

    private func note(_ object: AnyObject, _ name: String, megabytes: Int? = nil, isBefore: Bool = false) {
        if let known = things.firstIndex(where: { $0.object === object }) {
            things[known].megabytes = megabytes ?? things[known].megabytes
        } else {
            things.append(Thing(object: object, name: name, megabytes: megabytes, isBefore: isBefore))
        }
    }

    /// Every layer on the screen that the graphics chip draws into, ours and Apple's.
    private func layers(isBefore: Bool) {
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows where !window.isHidden { layers(in: window.layer, of: "window", isBefore: isBefore) }
        }
    }

    private func layers(in layer: CALayer, of view: String, isBefore: Bool) {
        let view = (layer.delegate as? UIView).map { String(String(describing: type(of: $0)).prefix(40)) } ?? view
        if let metal = layer as? CAMetalLayer { note(metal, "layer in \(view)", megabytes: Self.megabytes(metal), isBefore: isBefore) }
        for inner in layer.sublayers ?? [] { layers(in: inner, of: view, isBefore: isBefore) }
    }

    /// All the pictures it may have at once.
    private static func megabytes(_ layer: CAMetalLayer) -> Int {
        let deep: [MTLPixelFormat] = [.rgba16Float, .bgra10_xr, .bgra10_xr_srgb]
        let bytes = deep.contains(layer.pixelFormat) ? 8 : 4
        return Int(layer.drawableSize.width * layer.drawableSize.height) * bytes * layer.maximumDrawableCount / 1_048_576
    }
}
#endif
