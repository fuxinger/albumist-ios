import Foundation

/// Whether a trip's name already says when it was, so a line under it does not say the month again (Fuchs' iPhone,
/// 4.12.2026: a name with its month and year stood over that month and year in the map's list "Deine Reisen"; S-37
/// had caught only a name that holds the line's words exactly, not "Juli–August 2025" over "Juli – August 2025").
public enum NameSaysWhen {
    /// The months by name as album titles write them (`DateRangeFormatter.monthName`), German and English, folded
    /// (lower case, no umlauts): "märz" is "marz".
    static let monthNames: [Set<String>] = [
        ["januar", "january"], ["februar", "february"], ["marz", "march"], ["april"], ["mai", "may"], ["juni", "june"],
        ["juli", "july"], ["august"], ["september"], ["oktober", "october"], ["november"], ["dezember", "december"],
    ]

    /// True when `name` names one of `months` (year, month 1–12) by its month's name with its year, as words of their
    /// own: "Kyoto, Oktober 2024", "Juli–August 2025", "3.–5. Mai 2025", "Dezember 2024 – Januar 2025", in German or
    /// English. Not "Mailand 2025" for May ("Mai" is no word of it), not a month of another trip ("Juni 2026" for July),
    /// not a name without its month ("Japan 2024", "Hochzeit"), not a date in digits ("12.05.–19.05.2024").
    public static func check(_ name: String, months: [(year: Int, month: Int)]) -> Bool {
        let said = Set(tokens(of: name))
        return months.contains { month in
            (1...12).contains(month.month) && said.contains(String(month.year)) && !monthNames[month.month - 1].isDisjoint(with: said)
        }
    }

    /// The time a trip's name ends with, taken off it: "Kyoto, Oktober 2024" is "Kyoto" and "Oktober 2024".
    public struct Ending: Equatable, Sendable {
        /// The name without its time, never empty.
        public var name: String
        /// The time as the name has it: "Oktober 2024", "3.–5. Mai 2025", "2025".
        public var time: String
        /// The years it names.
        public var years: Set<Int>
        /// It names days, as the names of two trips to one place in one month do (`DateRangeFormatter.period`, `precise`).
        public var namesDays: Bool
    }

    /// The time at the end of `name` and what is left of the name; nil where it ends in no time with a year ("Roma",
    /// "Route 66"), and where nothing but a time would be left ("Juli–August 2025"). First what stands after a comma, as
    /// Albumist names its trips, then after a dot or a dash; after a space alone only years ("Roma 2024"): "Chiang Mai,
    /// Oktober 2024" and "Chiang Mai 2024" are both "Chiang Mai".
    public static func ending(of name: String) -> Ending? {
        for (separator, onlyYears) in [(", ", false), (" · ", false), (" – ", false), (" ", true)] {
            for found in name.ranges(of: separator) {
                let place = name[..<found.lowerBound].trimmingCharacters(in: .whitespaces)
                let time = name[found.upperBound...].trimmingCharacters(in: .whitespaces)
                guard tokens(of: place).contains(where: { !isMonth($0) && Int($0) == nil }),
                      time.allSatisfy({ $0.isLetter || $0.isNumber || $0.isWhitespace || ".,–-".contains($0) }) else { continue }
                let said = tokens(of: time), numbers = said.compactMap { Int($0) }
                let years = numbers.filter { (1000...9999).contains($0) }, days = numbers.filter { !(1000...9999).contains($0) }
                guard !years.isEmpty, days.allSatisfy((1...31).contains),
                      onlyYears ? said.count == years.count : said.allSatisfy({ isMonth($0) || Int($0) != nil }) else { continue }
                return Ending(name: place, time: time, years: Set(years), namesDays: !days.isEmpty)
            }
        }
        return nil
    }

    /// Place and time of a name as Albumist gives them, with a comma between ("Kyoto, Oktober 2024"): the bar of a page has them under each
    /// other, where the whole name would end in "Okto…" (A229). Nil for every other name: it stays in one piece ("Roma 2024").
    public static func apart(_ name: String) -> Ending? {
        ending(of: name).flatMap { "\($0.name), \($0.time)" == name ? $0 : nil }
    }

    private static func isMonth(_ token: String) -> Bool { monthNames.contains { $0.contains(token) } }

    /// The words and the numbers of `text` in order, folded as `monthNames`.
    private static func tokens(of text: String) -> [String] {
        var tokens: [String] = []
        var last: Character?
        for character in text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX")) {
            let digit = character.isASCII && character.isNumber
            if digit || character.isLetter {
                if let last, digit == (last.isASCII && last.isNumber), digit || last.isLetter {
                    tokens[tokens.count - 1].append(character)
                } else {
                    tokens.append(String(character))
                }
            }
            last = character
        }
        return tokens
    }

    /// The months from the one of `first` to the one of `last` (each year and month 1–12), at most `limit` of them: a
    /// trip's months as its days have them. Empty when `last` is before `first` or a month is out of range.
    public static func months(from first: (year: Int, month: Int), to last: (year: Int, month: Int),
                              limit: Int = 36) -> [(year: Int, month: Int)] {
        guard (1...12).contains(first.month), (1...12).contains(last.month) else { return [] }
        var result: [(year: Int, month: Int)] = []
        var year = first.year, month = first.month
        while (year, month) <= (last.year, last.month) && result.count < limit {
            result.append((year, month))
            month += 1
            if month > 12 {
                month = 1
                year += 1
            }
        }
        return result
    }
}
