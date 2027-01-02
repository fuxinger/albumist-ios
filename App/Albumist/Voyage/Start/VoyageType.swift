#if ALBUMIST_OWNER
import CoreText
import SwiftUI
import Synchronization
import UIKit

/// The letters of the new start page (A299): Cormorant Garamond, as the draft has them. Its figures stand as high as the capitals. It is free (SIL Open
/// Font License, `VoyageTypeLicense`); the file holds only the letters that are needed here.
enum VoyageType {
    private static let names = (usual: "CormorantGaramond-Medium", strong: "CormorantGaramond-Bold")
    /// As strong as the person wants letters: „Fetter Text“ in the iPhone's settings.
    private static let isStrong = Mutex(false)
    private static var name: String { isStrong.withLock { $0 } ? names.strong : names.usual }

    /// Said before any page draws or measures a word (`VoyageRoot`).
    static func draws(strong: Bool) -> Bool {
        isStrong.withLock { $0 = strong }
        return strong
    }

    /// Made known to this app once, when the first word is set. false: Apple's own letters with serifs stand in.
    private static let isThere: Bool = [names.usual, names.strong].allSatisfy { name in
        guard let file = Bundle.main.url(forResource: name, withExtension: "ttf") else { return false }
        CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        return UIFont(name: name, size: 12) != nil
    }

    /// Whose letters: these, or Apple's own, with serifs (New York) and without (San Francisco). Theirs are larger at the same size.
    enum Face: Sendable { case own, serif, sans }
    private static var face: Face {
        // Asked for first in any case: that makes them known.
        let own = isThere ? Face.own : .serif
        #if DEBUG
        return trial ?? own
        #else
        return own
        #endif
    }
    #if DEBUG
    /// The tests lay the pages in other letters beside these (`VoyageProbe.letters`).
    nonisolated(unsafe) static var trial: Face?
    #endif
    private static let scale = (serif: 0.84, sans: 0.8)

    /// `size` in points, as large as the page wants it: whoever asks has seen to the person's text size already.
    static func font(_ size: Double) -> Font {
        switch face {
        case .own: .custom(name, fixedSize: size)
        case .serif: .system(size: size * scale.serif, weight: .regular, design: .serif)
        case .sans: .system(size: size * scale.sans, weight: .medium)
        }
    }

    /// The same letters for whoever measures them.
    private static func letters(_ size: Double) -> UIFont {
        switch face {
        case .own: return UIFont(name: name, size: size) ?? .systemFont(ofSize: size * scale.sans)
        case .serif:
            let plain = UIFont.systemFont(ofSize: size * scale.serif)
            return plain.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: 0) } ?? plain
        case .sans: return .systemFont(ofSize: size * scale.sans, weight: .medium)
        }
    }

    /// How wide a line is, without drawing it.
    static func width(of text: String, size: Double) -> Double {
        Double((text as NSString).size(withAttributes: [.font: letters(size)]).width)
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
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: letters(size)]))
        return max(-Double(CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).minY), 0)
    }
}

/// Words in the system's letters that go on between two of them, never inside one: where the longest is too wide all are set smaller (the largest text).
struct VoyageWholeWords: View {
    var text: String
    var size: Double
    var weight = Font.Weight.regular

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach([1, 0.92, 0.84, 0.76, 0.68, 0.6], id: \.self) { part in
                Text(verbatim: text)
                    .font(.system(size: size * part, weight: weight))
                    .frame(idealWidth: longest(at: size * part))
            }
        }
    }

    /// „Fetter Text“ makes them a little wider.
    private func longest(at size: Double) -> Double {
        let font = UIFont.systemFont(ofSize: size, weight: weight == .regular ? .regular : .semibold)
        return text.split(separator: " ").map { Double((String($0) as NSString).size(withAttributes: [.font: font]).width) * 1.04 }.max() ?? 0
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
