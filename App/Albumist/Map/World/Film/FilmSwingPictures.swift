import CoreGraphics
import UIKit
import AlbumistMap

/// A photo that swings a little on its card in the fan, as if one stood there and took a step aside (`FilmSwing`): its layers on the
/// graphics chip and how it lies in the card. Worked out on this iPhone and only kept in memory while its stop is near.
struct FilmSwingPictures: @unchecked Sendable {
    let swing: FilmSwing
    let textures: FilmSwingTextures
    /// The part of the photo its card shows, and what the photo is about, in shares of its width and height.
    let window: PhotoPair.Rect
    let focus: (x: Double, y: Double)
    /// At a landing that takes its time, where the photo carries the depth effect (`FilmCutout`): its card and the name's place, the
    /// subject's shadow on the sky behind it, and how near the subject is.
    var stage: FilmDepthStage?
    var shadow: UIImage?
    var near = 0.0

    var aspect: Double { Double(swing.width) / Double(max(swing.height, 1)) }
}

/// What came of a photo: nil where it stays as it is (`FilmSwing.carries`), and how long that took, in seconds.
struct FilmSwingAnswer: Sendable {
    var pictures: FilmSwingPictures?
    var seconds = 0.0
    /// Shares only, for the Mac proof's log: never a place, a name or a photo.
    var note = "-"
}

extension FilmPictures {
    /// Whether the photo of `stop` may swing at all: only in the fan, and not while the iPhone saves power or is hot.
    func maySwing(_ stop: Int) -> Bool {
        let iPhone = ProcessInfo.processInfo
        return FilmSwingMaker.isOn && enablesDepth && !passing.contains(stop) && wholeFirst != stop && !iPhone.isLowPowerModeEnabled
            && iPhone.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
    }

    /// Works out how the photo of `stop` swings, `whole`: all of it, `window`: the part of it that fills the screen, on its card too
    /// unless the photo `isWhole` there.
    func startSwing(_ stop: Int, whole: UIImage, window: CGRect, isWhole: Bool) {
        guard swings[stop] == nil, swingLoads[stop] == nil else { return }
        let focus = focus[stop] ?? .center, wanted = showcases[stop]
        let part = isWhole ? PhotoPair.Rect(x: 0, y: 0, width: 1, height: 1)
            : PhotoPair.Rect(x: window.minX, y: window.minY, width: window.width, height: window.height)
        let about = (x: Double(window.minX + focus.x * window.width), y: Double(window.minY + focus.y * window.height))
        // Not `.utility`: that keeps to the slow cores, and the photo has to be ready when the camera lands.
        swingLoads[stop] = Task(priority: .medium) { [weak self] in
            let answer = await FilmSwingMaker.shared.make(whole, window: part, focus: about, for: wanted)
            guard !Task.isCancelled, let self else { return }
            self.swingLoads[stop] = nil
            self.swingAnswers[stop] = (answer.seconds, answer.note)
            self.swings[stop] = answer.pictures
        }
    }

    func keepSwings(_ wanted: Set<Int>) {
        for stop in swings.keys where !wanted.contains(stop) { swings[stop] = nil }
        for (stop, load) in swingLoads where !wanted.contains(stop) {
            load.cancel()
            swingLoads[stop] = nil
        }
    }

    /// The film is over: the depth model goes too.
    func endSwings() {
        keepSwings([])
        Task(priority: .utility) { await FilmSwingMaker.shared.rest() }
    }
}
