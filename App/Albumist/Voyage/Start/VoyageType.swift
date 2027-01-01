#if ALBUMIST_OWNER
import CoreText
import SwiftUI
import UIKit

/// The letters of the new start page (A299): Cormorant Garamond, as the draft has them. Its figures stand as high as the capitals. It is free (SIL Open
/// Font License, `VoyageTypeLicense`); the file holds only the letters that are needed here.
enum VoyageType {
    private static let name = "CormorantGaramond-Medium"
    /// Made known to this app once, when the first word is set. false: Apple's own letters with serifs stand in.
    private static let isThere: Bool = {
        guard let file = Bundle.main.url(forResource: name, withExtension: "ttf") else { return false }
        CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        return UIFont(name: name, size: 12) != nil
    }()

    /// `size` in points, as large as the page wants it: whoever asks has seen to the person's text size already.
    static func font(_ size: Double) -> Font { isThere ? .custom(name, fixedSize: size) : .system(size: size * 0.86, weight: .regular, design: .serif) }

    /// How wide a line is, without drawing it.
    static func width(of text: String, size: Double) -> Double {
        let font = isThere ? UIFont(name: name, size: size) : nil
        return Double((text as NSString).size(withAttributes: [.font: font ?? .systemFont(ofSize: size * 0.9)]).width)
    }

    /// Between the letters of a large line, in shares of their size; where they are smaller they stand less close.
    static let tracking = -0.02
    static let close = -0.012

    /// The sizes of a name, in shares of the largest: few, so the names of several trips belong together. The smaller ones only on more lines than one.
    private static let steps = [1, 0.92, 0.84, 0.76, 0.68, 0.6, 0.54], small = [0.54, 0.48, 0.42, 0.36, 0.3]

    /// The largest size at which it stands on one line; nil: it needs two.
    static func fitting(_ text: String, most: Double, in room: Double) -> Double? {
        steps.map { $0 * most }.first { width(of: text, size: $0) + tracking * $0 * Double(text.count) <= room }
    }

    /// The same, and where one line is too short the largest size on as few lines as it needs, `lines` at most; no word is ever broken.
    static func fitting(_ text: String, most: Double, in room: Double, lines: Int) -> (size: Double, lines: Int) {
        if let size = fitting(text, most: most, in: room) { return (size, 1) }
        for size in small.map({ $0 * most }) {
            let needed = Self.lines(of: text, size: size, in: room)
            if needed <= lines { return (size, max(needed, 2)) }
        }
        return ((small.last ?? 0.3) * most, lines)
    }

    /// How many lines it takes, word after word; more than any page has where one word alone is too wide.
    private static func lines(of text: String, size: Double, in room: Double) -> Int {
        var count = 1, line = ""
        for word in text.split(separator: " ") {
            let longer = line.isEmpty ? String(word) : line + " " + word
            if width(of: String(word), size: size) > room { return .max }
            if width(of: longer, size: size) <= room { line = longer } else { (count, line) = (count + 1, String(word)) }
        }
        return count
    }
}

/// Whose letters they are, and under which licence one may use them.
struct VoyageTypeLicense: View {
    /// The row's words, in the language of the settings.
    var words: String

    var body: some View {
        NavigationLink {
            ScrollView {
                // As its authors wrote it, so in English.
                Text(verbatim: Self.license)
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.locale, Locale(identifier: "en"))
                    .padding(Theme.Spacing.l)
            }
            .navigationTitle(Text(verbatim: "Cormorant Garamond"))
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            Text(verbatim: words).font(.footnote).foregroundStyle(.noteText)
        }
        .accessibilityIdentifier("voyage.type.license")
    }

    private static let license: String = Bundle.main.url(forResource: "LICENSE-CormorantGaramond", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "https://openfontlicense.org"
}
#endif
