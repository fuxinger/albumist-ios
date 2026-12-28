import Foundation

/// Whether a picture or a video surely came to the iPhone through a messenger: "Vielleicht passend" does not offer it (E30-117,
/// Fuchs 22.12.2026). Photos shows "Gesichert von WhatsApp", but gives that to no app; what is left is the file's name and the album
/// the messenger puts it in. In doubt it is the user's own: a missing photo of one's own is worse than a stranger's too many.
///
/// Stricter than `MessengerClassifier`, whose hints make the suggestions "Messenger" and stay as they are: there an album "Signal
/// Iduna Park" is a hint, here it says nothing. The rules and their cases were written down before this (A180, R1–R9, Z1, Z2, G).
public enum ForwardedMedia {
    /// `inMessengerAlbum`: whether one of its albums is a messenger's (`isMessengerAlbum`).
    public static func isForwarded(_ asset: AssetSnapshot, inMessengerAlbum: @autoclosure () -> Bool) -> Bool {
        // Without its name nothing is sure yet: it stays offered until the name was read.
        guard let name = asset.originalFilename.map(normalized), !name.isEmpty else { return false }
        return hasMessengerName(name) || inMessengerAlbum() && !isOwnCamera(asset, name: name)
    }

    public static func isMessengerAlbum(_ title: String) -> Bool { messengerAlbums.contains(normalized(title)) }

    /// The albums a messenger makes by itself, by their whole name. Not "Signal": it makes none, and the word has other meanings.
    static let messengerAlbums: Set<String> = ["whatsapp", "whatsapp images", "whatsapp video", "telegram"]

    static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping.lowercased()
    }

    /// The whole pattern a messenger names its files with, with a date there is; what follows it ("(1)", the ending) does not matter.
    static func hasMessengerName(_ name: String) -> Bool {
        // WhatsApp, also what one sent oneself: "IMG-20260712-WA0007.jpg".
        for kind in ["img-", "vid-"] {
            if var rest = Reader(name, after: kind) { return rest.day(dashes: false) && rest.text("-wa") && rest.digits(4...) && rest.wordEnds }
        }
        // WhatsApp on the computer: "WhatsApp Image 2026-07-13 at 18.02.11.jpeg", "WhatsApp Bild 2026-07-13 um 18.05.40.jpeg".
        for kind in ["whatsapp image ", "whatsapp video ", "whatsapp bild "] {
            if var rest = Reader(name, after: kind) { return rest.day(dashes: true) && (rest.text(" at ") || rest.text(" um ")) }
        }
        // Telegram: "photo_2026-07-12_10-12-33.jpg".
        for kind in ["photo_", "video_"] {
            if var rest = Reader(name, after: kind) {
                return rest.day(dashes: true) && rest.text("_") && rest.digits(2...2) && rest.text("-") && rest.digits(2...2) && rest.text("-")
                    && rest.digits(2...2) && rest.wordEnds
            }
        }
        // Signal: "signal-2026-07-12-10-12-33-481.jpg".
        if var rest = Reader(name, after: "signal-") { return rest.day(dashes: true) && rest.text("-") }
        return false
    }

    /// Signs of the user's own camera: such a photo was put into the messenger's album by hand. A messenger's file has none of
    /// them; "IMG_2045.JPG" could be either, so it counts as the user's.
    static func isOwnCamera(_ asset: AssetSnapshot, name: String) -> Bool {
        let taken: MediaSubtypes = [.livePhoto, .burst, .depthEffect, .panorama, .slowMotion, .timelapse, .screenshot, .screenRecording, .cinematic,
                                    .spatial, .raw]
        if !asset.subtypes.isDisjoint(with: taken) { return true }
        let type = asset.uniformTypeIdentifier?.lowercased() ?? ""
        if type.contains("heic") || type.contains("heif") || type.contains("raw-image") { return true }
        if [".heic", ".heif", ".dng"].contains(where: name.hasSuffix) { return true }
        return cameraNames.contains { start in
            guard var rest = Reader(name, after: start) else { return false }
            // "IMG_E2045.JPG": edited on the iPhone.
            _ = rest.text("e")
            return rest.digits(3...)
        }
    }

    /// How cameras name their files: the iPhone and older Android phones, Google's, Sony's and Nikon's, Fuji's, Canon's, GoPro's, DJI's.
    static let cameraNames = ["img_", "vid_", "mov_", "mvi_", "pxl_", "dsc", "dsc_", "_dsc", "dscf", "dscn", "_mg_", "gopr", "dji_"]

    /// Reads a name from its start to its end.
    private struct Reader {
        private var rest: Substring

        init?(_ name: String, after start: String) {
            guard name.hasPrefix(start) else { return nil }
            rest = name.dropFirst(start.count)
        }

        /// The next character belongs to no word (or there is none).
        var wordEnds: Bool { rest.first.map { !$0.isLetter && !$0.isNumber } ?? true }

        mutating func text(_ expected: String) -> Bool {
            guard rest.hasPrefix(expected) else { return false }
            rest = rest.dropFirst(expected.count)
            return true
        }

        /// As many digits as there are, if that many are allowed.
        mutating func digits(_ allowed: some RangeExpression<Int>) -> Bool {
            let count = rest.prefix { $0.isASCII && $0.isNumber }.count
            guard allowed.contains(count) else { return false }
            rest = rest.dropFirst(count)
            return true
        }

        /// A day there is: "20260712", or "2026-07-12" with `dashes`.
        mutating func day(dashes: Bool) -> Bool {
            var numbers: [Int] = []
            for (index, length) in [4, 2, 2].enumerated() {
                if dashes, index > 0, !text("-") { return false }
                let part = rest.prefix(length)
                guard part.count == length, part.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(part) else { return false }
                numbers.append(number)
                rest = rest.dropFirst(length)
            }
            let (year, month, day) = (numbers[0], numbers[1], numbers[2])
            guard (2000...2099).contains(year), (1...12).contains(month) else { return false }
            let isLeapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
            let days = [31, isLeapYear ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
            return (1...days).contains(day) && rest.first.map { !$0.isNumber } ?? true
        }
    }
}

extension ForwardedMedia {
    /// For the diagnostic report: how many photos without a location the suggestions offer and how many they do not because they came
    /// through a messenger, and by what it was told; and the doubtful ones, which stay offered: a camera's name in the messenger's album
    /// (whether WhatsApp's own pictures are called "IMG_1234.JPG" there, only a real iPhone tells) and names not read. Counts only.
    public static func diagnosticLine(facts: [AssetFacts], proposals: [AlbumProposal], albumTitle: (CollectionID) -> String?) -> String {
        let offered = proposals.reduce(into: Set<AssetID>()) { $0.formUnion($1.optionalAssetIDs) }
        let unoffered = proposals.reduce(into: Set<AssetID>()) { $0.formUnion($1.unofferedAssetIDs ?? []) }
        var byName = 0, byAlbum = 0, cameraName = 0, unread = 0
        for fact in facts where offered.contains(fact.id) || unoffered.contains(fact.id) {
            let name = fact.asset.originalFilename.map(normalized) ?? ""
            let inAlbum = fact.albumIDs.contains { albumTitle($0).map(isMessengerAlbum) ?? false }
            if fact.isForwarded {
                if hasMessengerName(name) { byName += 1 } else { byAlbum += 1 }
            } else if !offered.contains(fact.id) {
                // The user ignores or excluded it, or its original is in the album (Z711).
                continue
            } else if name.isEmpty {
                unread += 1
            } else if inAlbum {
                cameraName += 1
            }
        }
        return "maybe photos offered \(offered.count), forwarded and not offered by name \(byName), by album \(byAlbum); offered in a messenger's album "
            + "as the camera's \(cameraName), name unknown \(unread)"
    }
}
