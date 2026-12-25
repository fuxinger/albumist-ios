import CoreGraphics
import Foundation
import AlbumistCore
import AlbumistMap

/// The small earth of the tile "Weltkugel" while it turns once to a new trip (A197, `TileGlobe.turnSeconds`): one picture after the other,
/// drawn off the main thread by the same shader as the still one. Everything is let go of when it is over.
extension EarthStill {
    /// One of its pictures: nobody writes into it any more.
    struct TurnPicture: @unchecked Sendable {
        var part: Double
        var image: CGImage
    }

    /// How it went, for the diagnostic report.
    struct Turned: Sendable {
        var pictures = 0
        /// The longest one picture stood, in milliseconds.
        var longest = 0
    }

    /// From one picture to the next.
    private static let pace = Duration.nanoseconds(16_666_667)

    /// `show` takes each picture with its part 0…1 of the way and says whether it is to go on. Fails when it was broken off.
    @concurrent
    static func turn(to order: Order, from before: Order, seconds: Double, middle: @escaping @Sendable (Double) -> GeoCoordinate,
                     show: @escaping @MainActor @Sendable (TurnPicture) -> Bool) async -> Result<Turned, EarthLoadError> {
        let brush: EarthBrush
        switch EarthBrush.make() {
        case .failure(let error): return .failure(error)
        case .success(let made): brush = made
        }
        let clock = ContinuousClock(), began = clock.now, fresh = Set(order.countries).subtracting(before.countries)
        var turned = Turned(), last = began, next = began, part = 0.0
        while part < 1 {
            part = min(1, (clock.now - began) / Duration.seconds(seconds))
            var now = order
            now.middle = middle(part)
            guard !Task.isCancelled, let image = brush.picture(now, fresh: fresh, strength: TileGlobe.colour(turning: part)),
                  await show(TurnPicture(part: part, image: image)) else { return .failure(EarthLoadError(message: "turn")) }
            let shown = clock.now
            turned.pictures += 1
            turned.longest = max(turned.longest, Int((shown - last) / .milliseconds(1)))
            last = shown
            // Late once, it goes on from there and does not hurry.
            next = max(shown, next.advanced(by: pace))
            try? await clock.sleep(until: next, tolerance: .zero)
        }
        return .success(turned)
    }
}
