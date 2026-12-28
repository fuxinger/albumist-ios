import Observation
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// A large photo with how near its things are, so it can be looked around a little: in the seconds in which the start page's stage moves
/// (`TravelStageShow`) and while it answers a tilt (`PhotoTilt`, A220). All of it is worked out on this iPhone and never kept.
struct PhotoDepth: @unchecked Sendable {
    let swing: FilmSwing
    var textures: FilmSwingTextures
    /// The part of the photo that is shown at rest.
    let window: PhotoPair.Rect
    /// How near the things at its foot are, where words may stand on them.
    let foot: Double

    enum Answer: Sendable {
        case depth(PhotoDepth, seconds: Double)
        /// The photo stays flat; `why` for the diagnostic report.
        case flat(why: String)
        /// The caller went away.
        case cancelled
    }

    /// What a photo with depth is drawn in: the photos' own colours, wider than sRGB.
    nonisolated static var colors: CFString { CGColorSpace.displayP3 }

    /// Flat stays a photo that does not stand upright, has people in it, or whose depth does not carry (`FilmSwing.carries`, the film's own
    /// rule). Off the main thread. `window`: the part of it that is shown, `width` points wide on the screen.
    @concurrent
    nonisolated static func make(_ photo: UIImage, window: PhotoPair.Rect, width: Double) async -> Answer {
        let clock = ContinuousClock(), start = clock.now
        guard photo.imageOrientation == .up, photo.cgImage != nil, let pipeline = FilmSwingPipeline.shared else { return .flat(why: "cannot be drawn") }
        // Without an answer there may be one: such a photo stays flat (E30-155, finding Z624).
        let perhaps = FilmNormalizedRect(x: 0, y: 0, width: 1, height: 1)
        guard let faces = await TravelStageFaces.found(in: photo, unknown: [perhaps]), !Task.isCancelled else { return .cancelled }
        guard faces.isEmpty else { return .flat(why: "faces") }
        guard let (small, raw) = await FilmSwingMaker.shared.depth(of: photo) else { return Task.isCancelled ? .cancelled : .flat(why: "no depth") }
        let near = FilmDepthWindows.stretched(raw)
        // Whether the depth carries is seen in the film's own layers; here the photo is shown as one.
        guard !Task.isCancelled else { return .cancelled }
        guard let layers = FilmSwingLayers(photo: small, depth: near), FilmSwing(layers, depth: raw) != nil else { return .flat(why: "does not carry") }
        guard !Task.isCancelled else { return .cancelled }
        guard let whole = FilmSwingLayers(whole: small, depth: near, point: Double(small.width) * window.width / max(width, 1)),
              let swing = FilmSwing(stage: whole, depth: near),
              let textures = FilmSwingTextures(whole, photo: photo, on: pipeline.device, colors: colors) else { return .flat(why: "no layers") }
        let foot = PhotoPair.Rect(x: window.x, y: window.y + window.height * 0.6, width: window.width, height: window.height * 0.35)
        return .depth(PhotoDepth(swing: swing, textures: textures, window: window, foot: whole.near(in: foot)), seconds: (clock.now - start) / .seconds(1))
    }

    @MainActor
    static func renderer() -> FilmSwingRenderer { FilmSwingRenderer(colors: colors) }

    /// How far what stands at the photo's foot goes, in shares of what is shown.
    func footGoes(at pose: FilmSwing.Pose) -> CGSize {
        let way = swing.moves(foot, at: pose)
        return CGSize(width: way.x / max(window.width, 1e-6), height: way.y / max(window.height, 1e-6))
    }
}

/// A photo's own light as it shows over it at rest (`BrightCopy`), and since when.
struct ShownLight {
    let picture: UIImage
    var since: CFTimeInterval = CACurrentMediaTime()
}

/// A photo that may be looked around, and its own light (HDR): while it answers a tilt it is as bright as it lay there before (`BrightCopy`).
@MainActor @Observable
final class TiltedPhoto {
    private(set) var depth: PhotoDepth
    /// How much of its own light it is drawn with.
    private(set) var light = 0.0
    /// Its own light could not be drawn with its depth: it then stays as it is, rather than lose that by a tilt.
    private(set) var isDull = false
    /// Its own light is there, or on its way.
    var isBright: Bool { depth.textures.light != nil }
    @ObservationIgnored private let level: PhotoLight
    @ObservationIgnored private var bright: UIImage?
    @ObservationIgnored private var fading: Task<Void, Never>?

    init(_ depth: PhotoDepth, place: PhotoPlace) { (self.depth, level) = (depth, .most(at: place)) }

    /// It shows in its own light, or no longer (nil). Returns once that can be drawn.
    func shines(_ shown: ShownLight?) async {
        guard shown?.picture !== bright else { return }
        bright = shown?.picture
        guard let shown else {
            isDull = false
            return fade(to: 0, since: CACurrentMediaTime())
        }
        let picture = shown.picture
        guard let device = FilmSwingPipeline.shared?.device else { return }
        let made = await PhotoLightTexture.made(of: picture, level: level, on: device)
        guard bright === picture else { return }
        isDull = made == nil
        guard let made else { return }
        depth.textures.light = made
        fade(to: 1, since: shown.since)
    }

    /// In step with the light under it, which opens up and goes in this time (`BrightCopy.fade`): one that has long been there is there at
    /// once, or the photo would turn dark for a moment as it begins to answer (first Mac run, 24.12.2026).
    private static let fades = 0.4

    private func fade(to end: Double, since: CFTimeInterval) {
        fading?.cancel()
        let begin = light
        func step() -> Bool {
            let share = min(max((CACurrentMediaTime() - since) / Self.fades, 0), 1)
            light = begin + (end - begin) * share * share * (3 - 2 * share)
            if share == 1, end == 0 { depth.textures.light = nil }
            return share < 1
        }
        guard step() else { return }
        fading = Task {
            repeat { try? await Task.sleep(for: .milliseconds(16)) } while !Task.isCancelled && step()
        }
    }
}

/// The photo in its depth, over itself as it lies at rest, while it answers a tilt. At rest nothing of it is seen and nothing is drawn.
struct PhotoTiltPicture: View {
    let photo: TiltedPhoto
    let reader: PhotoTiltReader
    /// How much of the effect there is: in the time journey it comes and goes with the year.
    var strength = 1.0
    var size: CGSize
    @State private var renderer: FilmSwingRenderer?

    /// Under this way of the eye, half a point on the screen, it goes over into the photo as it was taken.
    private static let breath = 0.0012

    var body: some View {
        let depth = photo.depth, light = photo.light, pose = depth.swing.answers(reader.pose).times(strength)
        ZStack {
            if let renderer {
                FilmSwingLayerView(renderer: renderer) { renderer, scale in
                    guard pose != .rest else { return }
                    let stage = (width: Double(size.width), height: Double(size.height))
                    let lies = depth.swing.lies(in: stage, window: depth.window, focus: (depth.window.midX, depth.window.midY), strength: 0)
                    renderer.draw(depth.textures, depth.swing.lines(pose, photo: lies, size: stage), photo: lies.width / max(stage.width, 1),
                                  largest: CGSize(width: size.width * scale, height: size.height * scale), withSubject: false, light: light)
                }
                .opacity(min(pose.way / Self.breath, 1))
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { if renderer == nil { renderer = PhotoDepth.renderer() } }
    }
}
