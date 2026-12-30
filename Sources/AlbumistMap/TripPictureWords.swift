import Foundation

/// The words of a trip's picture, fitted to its width: the small line over the name, and the name in at most two lines.
public enum TripPictureWords {
    /// The name as it stands on the picture.
    public struct Title: Equatable, Sendable {
        public var lines: [String]
        public var size: Double

        /// How high its lines are.
        public var height: Double { Double(lines.count) * size * 1.06 }
    }

    /// The first of the small line's wordings that fits, the last one without any: "Italien · September 2025", "Italien · Sept. 2025",
    /// "Italien · 2025". `country`: nil where the name says it already; `when`: the time from the longest wording to the shortest, empty
    /// where the name says it already.
    public static func kicker(country: String?, when: [String], fits: (String) -> Bool) -> String {
        let country = country.flatMap { $0.isEmpty ? nil : $0 }
        let lines = when.isEmpty ? [country ?? ""] : when.map { [country, $0].compactMap { $0 }.joined(separator: " · ") } + when
        return lines.first(where: fits) ?? lines[lines.count - 1]
    }

    /// Whether the trip's name says the country already ("Rundreise durch Italien"), as a word of its own.
    public static func says(_ name: String, _ country: String) -> Bool {
        let loose: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        var rest = name.startIndex..<name.endIndex
        while let found = name.range(of: country, options: loose, range: rest) {
            let before = found.lowerBound == name.startIndex ? nil : name[name.index(before: found.lowerBound)]
            let after = found.upperBound == name.endIndex ? nil : name[found.upperBound]
            if before?.isLetter != true, after?.isLetter != true { return true }
            rest = found.upperBound..<name.endIndex
        }
        return false
    }

    /// The name as large as it fits: on one line at 48, 40 or 34, on two at 34 or 28, then with words divided (`divisions`: where a word may
    /// be), at last cut with "…". `width`: how wide a text is in the name's font at a size.
    public static func title(_ name: String, room: Double, width: (String, Double) -> Double, divisions: (String) -> [String.Index]) -> Title {
        let words = name.split(whereSeparator: \.isWhitespace).map(String.init), whole = words.joined(separator: " ")
        for size in [48.0, 40, 34] where width(whole, size) <= room { return Title(lines: [whole], size: size) }
        for size in [34.0, 28] {
            let pairs = (1..<max(words.count, 1)).map { [words[..<$0].joined(separator: " "), words[$0...].joined(separator: " ")] }
            if let pair = narrowest(pairs, size, width), pair.allSatisfy({ width($0, size) <= room }) { return Title(lines: pair, size: size) }
        }
        for size in [34.0, 28] {
            var pairs: [[String]] = []
            for (index, word) in words.enumerated() {
                for cut in divisions(word) where cut > word.startIndex && cut < word.endIndex {
                    let head = String(word[..<cut]), hyphen = head.last == "-" ? "" : "-"
                    pairs.append([(words[..<index] + [head + hyphen]).joined(separator: " "),
                                  ([String(word[cut...])] + words[(index + 1)...]).joined(separator: " ")])
                }
            }
            if let pair = narrowest(pairs.filter { $0.allSatisfy { width($0, size) <= room } }, size, width) { return Title(lines: pair, size: size) }
        }
        return cut(words, room: room, size: 28, width: width)
    }

    /// `text`, or its beginning with "…" where it is wider than `room`.
    static func shortened(_ text: String, to room: Double, width: (String) -> Double) -> String {
        guard width(text) > room else { return text }
        var kept = text
        while !kept.isEmpty {
            kept.removeLast()
            let short = kept.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ",-–/("))) + "…"
            if width(short) <= room { return short }
        }
        return "…"
    }

    /// The pair whose longer line is the shortest: two lines of about the same length.
    private static func narrowest(_ pairs: [[String]], _ size: Double, _ width: (String, Double) -> Double) -> [String]? {
        pairs.map { pair in (pair, pair.map { width($0, size) }.max() ?? 0) }.min { $0.1 < $1.1 }?.0
    }

    private static func cut(_ words: [String], room: Double, size: Double, width: (String, Double) -> Double) -> Title {
        var first = "", rest = words
        while let word = rest.first, width(first.isEmpty ? word : first + " " + word, size) <= room {
            first += first.isEmpty ? word : " " + word
            rest.removeFirst()
        }
        let second = rest.joined(separator: " ")
        if first.isEmpty { return Title(lines: [shortened(second, to: room) { width($0, size) }], size: size) }
        return Title(lines: second.isEmpty ? [first] : [first, shortened(second, to: room) { width($0, size) }], size: size)
    }
}
