import CoreGraphics
import Observation
import AlbumistMap

/// High-frequency 60-Hz frame properties separated from `FilmPlayer`'s low-frequency scene state (`H3`, `Sprint C`),
/// so `FilmStage` and `FilmCaption` are not invalidated on every frame during a photo's 4.5-second zoom & 2.5D hold.
@MainActor @Observable
final class FilmMotion {
    var photo: FilmPhoto?
    var second: FilmSecondPhoto?
    var photoOrigin: CGPoint?
    var parallax: FilmParallaxSample = .zero
    var mapDim = 0.0
    var cover = 1.0
    /// Caption opacity (`0 ... 1`), updated only while fading in or out so `FilmCaption` rests at 0 Hz during holds.
    var captionOpacity = 0.0
}
