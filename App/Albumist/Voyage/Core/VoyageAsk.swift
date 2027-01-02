#if ALBUMIST_OWNER
import AlbumistCore
import Foundation

/// How what one writes on the thread goes on (A299): „Ro“ is no word yet, and the library knows Rom. So Rom is what is searched, and it stands faintly
/// behind what is typed; the return key takes it.
struct VoyageAsk: Hashable, Sendable {
    /// What was typed when it was found.
    var typed: String
    /// The whole text with the word in full.
    var whole: String
    /// The word alone.
    var word: String

    /// nil: the search understood the word that is being typed, or nothing goes on from it.
    init?(_ found: SearchResult, beside completions: [SearchSuggestion], for text: String) {
        // A word that a completion goes on from is no longer among those nobody understood (`SearchResult.beside`).
        guard let first = completions.first, found.beside(completions, for: text).tokens.count < found.tokens.count else { return nil }
        (typed, whole, word) = (text, first.completion, first.label)
    }

    /// What stands faintly behind the text in the field: „m“ behind „Ro“, also while one types on. A word that begins otherwise („klein“, „Mein
    /// Kleingarten“) stands there whole, a little aside. nil: one types something else.
    func rest(after text: String) -> String? {
        if let same = whole.range(of: text, options: [.caseInsensitive, .diacriticInsensitive, .anchored]), !text.isEmpty {
            return same.upperBound < whole.endIndex ? String(whole[same.upperBound...]) : nil
        }
        return text == typed ? "   " + word : nil
    }
}
#endif
