import Observation
import UIKit
import AlbumistCore
import AlbumistMap

/// The year's front photo in „Deine Zeitreise“ answers a tilt of the iPhone, as the start page's does (A220, E30-155). The depths are worked
/// out one after the other while the show flies, the year in front first, then the next: never more than these two are held.
///
/// The first analysis works at the same time and comes first: once the show stutters while a depth is worked out or while the photo moves, it
/// does without for the rest of the show, and the diagnostic report says so (`leftOut`).
@MainActor @Observable
final class JourneyTilt {
    let reader = PhotoTiltReader()
    /// How much the front photo answers now.
    private(set) var lean = JourneyLean()
    private var photos: [AssetID: TiltedPhoto] = [:]
    @ObservationIgnored private var known: Set<AssetID> = []
    @ObservationIgnored private var working: Task<Void, Never>?
    /// The front photo's own light.
    @ObservationIgnored private var bright: (id: AssetID, light: ShownLight)?
    /// Why there are no more depths in this show.
    @ObservationIgnored private(set) var leftOut: String?
    /// The Mac's proof: a simulator always stutters, and there the photo is looked at all the same.
    @ObservationIgnored var staysOn = false
    @ObservationIgnored private var isRunning = false
    /// How the show is drawn, as it said last.
    @ObservationIgnored private var pace = JourneyPace()
    @ObservationIgnored private var watch = JourneyPace.Watch()

    /// The photo with its depth, while it may be looked around.
    func photo(_ id: AssetID) -> TiltedPhoto? { photos[id].flatMap { $0.isDull ? nil : $0 } }

    /// One picture of the show further. `clock`: nil while it does not fly yet, or where the user or the iPhone's heat stands against it.
    func step(_ seconds: Double, _ journey: TimeJourney?, _ clock: JourneyClock?, pictures: JourneyPictures, pace: JourneyPace) {
        guard PhotoTiltReader.isAllowed, let journey, let clock, !clock.isLanding else {
            if isRunning || working != nil || !photos.isEmpty { end() }
            return
        }
        self.pace = pace
        if leftOut != nil {
            if !reader.isAway, !photos.isEmpty { photos = [:] }
            return
        }
        if watch.stutters(pace, while: reader.isAway), !staysOn { return leaveOut("while it moved") }
        var next = lean
        next.advance(by: seconds, shining: clock.shining)
        if next != lean { lean = next }
        let index = clock.flight.nearest(to: clock.position).index
        let wanted = journey.stops[index...].prefix(2).compactMap(\.photos.first)
        for id in photos.keys where !wanted.contains(where: { $0.id == id }) && (lean.share == 0 || journey.stops[lean.stop].photos.first?.id != id) {
            photos[id] = nil
            known.remove(id)
        }
        if !isRunning, !photos.isEmpty {
            isRunning = true
            reader.start()
        }
        guard working == nil, let photo = wanted.first(where: { !known.contains($0.id) && pictures.images[$0.id] != nil }),
              let image = pictures.images[photo.id] else { return }
        work(on: image, of: photo.id, isWide: photo.isWide, scale: pictures.scale)
    }

    private func work(on image: UIImage, of id: AssetID, isWide: Bool, scale: CGFloat) {
        known.insert(id)
        let before = pace
        working = Task { [weak self] in
            let frame = JourneyPictures.frontPixels, size = isWide ? frame.wide : frame.upright
            let window = Self.window(of: image, in: size, air: FilmSwing.air)
            let answer = await PhotoDepth.make(image, window: window, width: Double(size.width / max(scale, 1)))
            guard let self, !Task.isCancelled else { return }
            working = nil
            reader.found(answer)
            if pace.stutters(since: before), !staysOn { return leaveOut("while a depth was worked out") }
            guard case .depth(let depth, _) = answer else { return }
            let photo = TiltedPhoto(depth, place: .journey)
            if let bright, bright.id == id { await photo.shines(bright.light) }
            if photo.isBright { reader.shines() }
            photos[id] = photo
        }
    }

    /// The part of a photo its frame shows, `air` left out at each side.
    static func window(of image: UIImage, in frame: CGSize, air: Double) -> PhotoPair.Rect {
        let aspect = Double(image.size.width / max(image.size.height, 1)), shape = Double(frame.width / max(frame.height, 1))
        let crop = TravelStageCrop(aspect: aspect, shape: shape, usual: (0.5, 0.5), faces: [], air: air)
        return PhotoPair.Rect(x: crop.left, y: crop.top, width: crop.width, height: crop.height)
    }

    /// The front photo shows in its own light, or no longer (nil).
    func shines(_ picture: UIImage?, of id: AssetID) {
        let light = picture.map { ShownLight(picture: $0) }
        if let light { bright = (id, light) } else if bright?.id == id { bright = nil }
        guard let photo = photos[id] else { return }
        Task {
            await photo.shines(light)
            if photo.isBright { reader.shines() }
        }
    }

    /// The show stutters: the photo in front comes to rest, and the others fly as before.
    private func leaveOut(_ when: String) {
        working?.cancel()
        (working, leftOut) = (nil, "the show stuttered \(when)")
        reader.finish()
        Task { await FilmSwingMaker.shared.rest() }
    }

    /// The show does not run: another app, a call.
    func pauses() {
        reader.stop()
        isRunning = false
    }

    /// The landing, the end, too little memory, heat.
    func end() {
        working?.cancel()
        reader.stop()
        (working, photos, known, isRunning, lean) = (nil, [:], [], false, JourneyLean())
        Task { await FilmSwingMaker.shared.rest() }
    }

    /// For the diagnostic report.
    var line: String { reader.measured.line("time journey") + (leftOut.map { "; left out: \($0)" } ?? "") }
}
