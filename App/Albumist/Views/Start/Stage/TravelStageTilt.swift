import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The start page's title photo answers a tilt of the iPhone a little, as if one looked around what is near in it (A220, E30-155, Fuchs
/// 24.12.2026: „So bauen“): only the photo, never the words and the button on it. It stands still while the iPhone does (`PhotoTilt`).
///
/// Its depth is worked out once the page rests, held for the one photo that is seen, and given back when memory is short or Albumist leaves
/// the screen. A photo that cannot be looked around simply stands.
@MainActor @Observable
final class TravelStageTilt {
    let reader = PhotoTiltReader()
    /// The photo that may be looked around. The page is told of it only because it asks this first (`photo(_:)`), never after `known`.
    private var shown: (photo: TravelStagePhoto, tilted: TiltedPhoto)?
    private var tilted: TiltedPhoto? { shown?.tilted }
    /// The photo in its own light as it lies over the page at rest (`BrightCopy`), and since when.
    @ObservationIgnored private var bright: (picture: UIImage, since: CFTimeInterval)?
    /// The photo whose depth is known: there, or not to be had.
    @ObservationIgnored private var known: TravelStagePhoto?

    init() {
        reader.onStop = { WorldMapDiagnostics.store(tilt: $0) }
        MemoryPressure.shared.register("start page photo's depth", owner: self) { $0.release() }
    }

    /// What the page waits before it works on the depth: its own first pictures come first.
    private static let waits = Duration.milliseconds(500)

    /// The photo with its depth, while it may be looked around.
    func photo(_ photo: TravelStagePhoto) -> TiltedPhoto? { shown.flatMap { $0.photo == photo && !$0.tilted.isDull ? $0.tilted : nil } }

    /// `photo`: the one that may answer now, nil: none. `width`: the stage's, in points.
    func follow(_ photo: TravelStagePhoto?, width: Double) async {
        guard let photo else { return reader.finish() }
        try? await Task.sleep(for: Self.waits)
        guard !Task.isCancelled else { return }
        if known != photo {
            let answer = await photo.depth(width: width)
            await FilmSwingMaker.shared.rest()
            guard !Task.isCancelled else { return }
            takes(answer, for: photo)
        }
        await lights()
        guard !Task.isCancelled, self.photo(photo) != nil else { return }
        reader.start()
    }

    /// The depth of `photo` was worked out, here or for the moving seconds.
    func takes(_ answer: PhotoDepth.Answer, for photo: TravelStagePhoto) {
        if case .cancelled = answer { return }
        guard known != photo else { return }
        release()
        reader.found(answer)
        known = photo
        if case .depth(let depth, _) = answer { shown = (photo, TiltedPhoto(depth, place: .underWords)) }
    }

    /// The photo shows in its own light (`picture`), or no longer.
    func shines(_ picture: UIImage?) {
        guard picture !== bright?.picture else { return }
        bright = picture.map { ($0, CACurrentMediaTime()) }
        Task { await lights() }
    }

    private func lights() async {
        guard let tilted else { return }
        await tilted.shines(bright?.picture, since: bright?.since ?? CACurrentMediaTime())
        if tilted.isBright { reader.shines() }
    }

    /// Nothing of it stays in memory: short of it, Albumist left the screen, or the page has no photo any more.
    func release() {
        reader.stop()
        (shown, known) = (nil, nil)
    }
}

extension TravelStagePhoto {
    /// How near the photo's things are (`PhotoDepth`), for the part of it the stage shows, `width` points wide.
    func depth(width: Double) async -> PhotoDepth.Answer {
        await PhotoDepth.make(whole, window: PhotoPair.Rect(x: window.minX, y: window.minY, width: window.width, height: window.height), width: width)
    }
}

/// When the title photo answers: on the page in front, at its top, once the moving seconds are over; not while the page is scrolled or on the
/// way into the film, and not in the low power mode, on a hot iPhone, with Reduce Motion or at the largest text sizes.
struct TravelStageTilts: ViewModifier {
    let stage: TravelStageState
    let flight: TravelStageFlight
    /// The page is in front, and the user has nothing against motion (`TravelStageView`).
    var mayMove: Bool
    @Environment(\.scenePhase) private var scenePhase

    private struct Wanted: Equatable {
        var photo: TravelStagePhoto?
        var width: Double
    }

    func body(content: Content) -> some View {
        let now = PhotoLightNow.shared, rests = stage.run == nil && !flight.isPressed && !flight.isBusy
        let isOn = mayMove && stage.isAtTop && stage.run == nil && !now.lowPower && !now.hot && PhotoTiltReader.isAllowed
        let wanted = Wanted(photo: isOn ? stage.title : nil, width: stage.width)
        content
            .task(id: wanted) { await stage.tilt.follow(wanted.photo, width: wanted.width) }
            .onChange(of: rests, initial: true) { _, rests in stage.tilt.reader.answers = rests }
            .onChange(of: stage.isAtRest, initial: true) { _, rests in flight.isAtRest = rests }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { stage.tilt.release() } else if phase != .active { stage.tilt.reader.stop() }
            }
            .onDisappear { stage.tilt.reader.stop() }
    }
}

/// The title photo while it answers, over itself as it lies at rest.
struct TravelStageTiltView: View {
    let stage: TravelStageState
    var title: TravelStagePhoto
    var size: CGSize

    var body: some View {
        if let photo = stage.tilt.photo(title) { PhotoTiltPicture(photo: photo, reader: stage.tilt.reader, size: size) }
    }
}

/// The photo behind the words goes along with what stands under them.
struct TravelStageSoftTilts: ViewModifier {
    let stage: TravelStageState
    var photo: TravelStagePhoto
    var size: CGSize

    func body(content: Content) -> some View {
        let depth = stage.tilt.photo(photo)?.depth, way = depth.map { $0.footGoes(at: $0.swing.answers(stage.tilt.reader.pose)) } ?? .zero
        content.offset(x: way.width * size.width, y: way.height * size.height)
    }
}
