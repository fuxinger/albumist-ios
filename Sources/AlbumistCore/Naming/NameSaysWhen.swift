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
        let folded = name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        var words = Set<String>()
        var numbers = Set<String>()
        var word = ""
        var number = ""
        for character in folded + " " {
            if character.isLetter {
                word.append(character)
            } else if !word.isEmpty {
                words.insert(word)
                word = ""
            }
            if character.isASCII && character.isNumber {
                number.append(character)
            } else if !number.isEmpty {
                numbers.insert(number)
                number = ""
            }
        }
        return months.contains { month in
            (1...12).contains(month.month) && numbers.contains(String(month.year)) && !monthNames[month.month - 1].isDisjoint(with: words)
        }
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
