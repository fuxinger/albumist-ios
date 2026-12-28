import Foundation

/// Whether a text is on the screen with all its letters, read from the picture of the screen (BEFUNDE Z592). Apple's audit says "Text
/// clipped" of any text it thinks "may be clipped at larger Dynamic Type sizes", also at the largest size, where nothing can grow any
/// more: "Whole Trip" and "Kyoto Gyoen" on the globe's unfolded card, both whole on the screenshots of two nights (runs 51894303646
/// and 52043578495). So a finding on one line is checked in the picture: read there in full it is a warning, a text cut to "Kyoto Gy…"
/// or one that cannot be read fails as before. Plain Foundation, so Linux tests it (`PictureWordsTests`); the reading itself is
/// Vision's (`AccessibilityUITests.linesInPicture`).
enum PictureWords {
    /// The letters and digits of a text, without case, accents, spaces and signs. Signs that look the same in the system's font count
    /// as one, as a reader without a dictionary takes them for each other: O and 0, l, I, 1 and |.
    static func letters(_ text: String) -> String {
        String(text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).compactMap { sign -> Character? in
            switch sign {
            case "0": "o"
            case "i", "1", "|": "l"
            default: sign.isLetter || sign.isNumber ? sign : nil
            }
        })
    }

    /// The lines read in the picture show the whole of `label`, one after the other. A label without a letter is never shown: there is
    /// nothing to compare.
    static func showsAll(of label: String, in lines: [String]) -> Bool {
        let wanted = letters(label)
        return !wanted.isEmpty && letters(lines.joined()).contains(wanted)
    }
}
