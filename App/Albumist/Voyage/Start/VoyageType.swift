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
    static func fitting(_ text: String, most: Double, in room: Double, lines: Int) -> Fit {
        if let size = fitting(text, most: most, in: room) { return Fit(size: size, lines: 1, last: text) }
        for size in small.map({ $0 * most }) {
            guard let needed = Self.lines(of: text, size: size, in: room), needed.count <= lines else { continue }
            return Fit(size: size, lines: max(needed.count, 2), last: needed.last ?? text)
        }
        return Fit(size: (small.last ?? 0.3) * most, lines: lines, last: text)
    }

    /// How large a name stands on how many lines, and what stands on the last one.
    struct Fit {
        var size: Double
        var lines: Int
        var last: String
    }

    /// Its lines, word after word, a new one also after a hyphen („Garmisch-Partenkirchen“), as the system sets it; nil: one word alone is too wide.
    private static func lines(of text: String, size: Double, in room: Double) -> [String]? {
        var made = [String]()
        for word in text.split(separator: " ") {
            for (number, part) in word.split(separator: "-", omittingEmptySubsequences: false).enumerated() {
                let part = part.endIndex < word.endIndex ? part + "-" : String(part), gap = number == 0 ? " " : ""
                guard width(of: part, size: size) <= room else { return nil }
                if let line = made.last.map({ $0 + gap + part }), width(of: line, size: size) <= room { made[made.count - 1] = line } else { made.append(part) }
            }
        }
        return made
    }

    /// How far its letters reach below the line they stand on, as they are drawn: „Rom“ nearly nowhere, „Japan“ a quarter of their size.
    static func depth(of text: String, size: Double) -> Double {
        let font = isThere ? UIFont(name: name, size: size) : nil
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font ?? .systemFont(ofSize: size * 0.9)]))
        return max(-Double(CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).minY), 0)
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
