import Foundation

/// Where the photo story of the map ("Fotos ansehen", `PhotoStoryView`) goes next (senior review
/// 4, V-01). Seen, the story moves on by itself and closes after its last photo. With VoiceOver
/// nothing happens by itself (WCAG 2.2.1): the user moves on with a swipe up or down on the photo
/// (an adjustable element), the story never moves on or closes under the user's finger, and it
/// closes with its button or VoiceOver's escape. Reduce Motion also keeps the photo until a tap.
public enum PhotoStoryStep: Hashable, Sendable {
    /// Show the photo at this index.
    case show(Int)
    /// Close the story.
    case close
    /// Nothing to do: stay on the photo.
    case stay

    /// After `index` of `count` photos. A tap on the last photo closes the story; VoiceOver's
    /// "next" (`closesAtEnd` false) stays on it.
    public static func forward(from index: Int, count: Int, closesAtEnd: Bool) -> PhotoStoryStep {
        guard count > 0 else { return closesAtEnd ? .close : .stay }
        if index < count - 1 { return .show(max(index + 1, 0)) }
        return closesAtEnd ? .close : .stay
    }

    /// Before `index` of `count` photos: the first photo stays.
    public static func back(from index: Int, count: Int) -> PhotoStoryStep {
        guard count > 0, index > 0 else { return .stay }
        return .show(min(index - 1, count - 1))
    }

    /// Whether the story moves on after `PhotoStoryView.secondsPerPhoto`: never with Reduce
    /// Motion or VoiceOver, and never without photos.
    public static func movesOnByItself(reduceMotion: Bool, voiceOver: Bool, pages: Int) -> Bool {
        !reduceMotion && !voiceOver && pages > 0
    }
}
