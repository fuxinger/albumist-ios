import Foundation

/// Where a photo was taken, as VoiceOver says it after the photo's date and time in a grid or a
/// row of photos (design review A144, D-67: every photo of a day said only its time, and a row of
/// photos could be told apart by nothing else). The cells give it as their accessibility value:
/// VoiceOver reads it right after the name ("12. Okt. 2024, 14:32, Lissabon"), while the name
/// stays the date and time Voice Control and the UI tests use, also when a town's name arrives
/// later.
///
/// The place is the photo view's (`PhotoTitle.placeName` of `AssetFacts.gpsPlace`): one from the
/// photo's location or one the user chose. One guessed from the picture says nothing about where
/// it was taken, so it is not said. Everything comes from what Albumist keeps on the iPhone.
public enum PhotoSpeech {
    /// The place said with a photo, nil when Albumist does not know where it was taken.
    public static func place(of facts: AssetFacts?) -> String? {
        PhotoTitle.placeName(facts?.gpsPlace)
    }

    /// A photo cell's one value for VoiceOver: a video's length, then where it was taken ("Video, 4 Sekunden, München");
    /// nil when there is neither. One value, from the thumbnail: a value of the cell around it hid the video's length
    /// (UI run 49773632670, flow-full, `test1b_AtlasLibrarySearch`).
    public static func value(length: String?, place: String?) -> String? {
        let parts = [length, place].compactMap { part in part.flatMap { $0.isEmpty ? nil : $0 } }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}
