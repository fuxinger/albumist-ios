import Foundation

/// When in doubt a picture is hidden (BEFUNDE Z596, `PreviewRank`): a bank card with a digit read wrong, an ID whose heading the light
/// swallowed or a note with a door code name nothing the masks and the words know. Their text stays searchable; the picture is no cover,
/// no preview and not in the film. Only pictures Vision takes for a document are read at all, so it costs hardly a good one: none of the
/// 144 among 2,998 free travel photos that are read and shown (27.12.2026).
extension TextMinimizer {
    /// Whether a stored text may be that of a card, an ID, a key or a code.
    static func mayShowSecret(_ storedText: String) -> Bool {
        // "GeheimzahI", "PersonaIausweis": a capital I after a small letter is an l.
        if let read = withLForI(storedText), SensitiveWords.all.occurs(in: read) || namesSecret(read) { return true }
        let bytes = SensitiveWords.normalized(Array(storedText.utf8))
        // Every pattern has digits or a colon: most signs have neither.
        guard bytes.contains(where: { $0 == 0x3A || 0x30...0x39 ~= $0 }) else { return false }
        if hasNumberLikeACard(bytes) { return true }
        guard let text = String(bytes: bytes, encoding: .utf8) else { return true }
        let whole = NSRange(text.startIndex..., in: text)
        if doubtPattern.firstMatch(in: text, range: whole) != nil || hasDatesOfAnID(text) || hasFieldsOfAnID(text) { return true }
        // "PERS0NALAUSWEIS", "PASSW0RT", "1DENTITY CARD".
        return withoutDigitsInWords(text).contains { SensitiveWords.all.occurs(in: $0) || namesSecret($0) }
    }

    /// Lower case, single spaces.
    private static let doubtPattern = compiledDoubt([
        // "Code: 4711", "Key: abcd", "Login: …", "Code 4711"; a "QR-Code 2024" or the code of a voucher is hidden with them.
        #"(?<![\p{L}\p{N}])(?:code|key|schlüssel|pass|login|pin|user(?:name| id)?|benutzer(?:name)?|código|codigo|codice|clave|kod)\.? ?[:=] ?\S"#,
        #"(?<![\p{L}\p{N}])(?:code|código|codigo|codice|kod) ?#?(?:\d{4,8}|\d\d \d\d|\d{3} \d{3})(?!\d)"#,
        // A whole sentence, the number behind or before: "The code is 4711", "4711 ist der Code für die Haustür" (Z786).
        #"(?<![\p{L}\p{N}])(?:code|código|codigo|codice|clave|kod) (?:lautet|ist|is|est|es|è) ?:? ?#?\d{3,8}(?!\d)"#,
        #"(?<![\p{L}\p{N}])\d{4,8} (?:ist|is|est|es|è) (?:[\p{L}'’]{1,12} ){0,3}?(?:\p{L}{1,14}-?)?(?:code|código|codigo|codice|clave|kod)(?!\p{L})"#,
        // "Clave de acceso: sol2024", "Code d'accès : sol2024".
        #"(?<![\p{L}\p{N}])(?:code|código|codigo|codice|clave) (?:[\p{L}]{1,5} )?(?:d['’])?(?:acc[èe]s|accesso|acceso|acesso) ?[:=] ?\S"#,
        // "Safe 4711", but not "Tresor 1991"; "Key sonne2024" (Z786).
        #"(?<![\p{L}\p{N}])(?:safe|tresor) ?[:=]? ?(?!(?:19|20)\d\d(?!\d))\d{4,8}(?!\d)"#,
        #"(?<![\p{L}\p{N}])(?:code|key|schlüssel|login|clave|código|codigo|codice|cl[ée]|chiave) \p{L}{3,16}\d{2,8}(?!\p{L})"#,
        // The fields of a driving licence: "4a. 10.02.2015 4b. 09.02.2030".
        #"(?<![\p{L}\p{N}])4[a-d]\.? ?\d{2}[./ ]\d{2}[./ ]\d{2}"#,
        // The same with only the years readable: 4a, 4b and the classes in 9.
        #"(?<![\p{L}\p{N}])4a\.? .{1,40}?(?<![\p{L}\p{N}])4b\.? .{1,60}?(?<![\p{L}\p{N}])9\.? "#,
        // The number on a German health card: a letter and nine digits.
        #"(?<![\p{L}\p{N}])[a-z]\d{9}(?!\d)"#,
    ])

    private static func compiledDoubt(_ patterns: [String]) -> NSRegularExpression {
        do { return try NSRegularExpression(pattern: "(?:" + patterns.joined(separator: "|") + ")") } catch {
            preconditionFailure("TextMinimizer pattern: \(error)")
        }
    }

    // MARK: A card's number

    /// A run of ASCII letters and digits, and how many of them are letters.
    private struct Group {
        var start: Int, count = 0, letters = 0
        /// An o among digits is a zero read wrong ("OOO5").
        var os = 0
        var misread: Int { count > letters ? letters - os : letters }
        /// The first digit, and the number the group is, while it is one.
        var first: UInt8 = 0, number = 0

        /// Four digits that are rather a year.
        var isYear: Bool { count == 4 && letters == 0 && 1000...2100 ~= number }
    }

    /// Whether a number stands there as on a card, valid or not.
    private static func hasNumberLikeACard(_ text: [UInt8]) -> Bool {
        let groups = groups(in: text)
        return groups.indices.contains { isLikeACard($0, of: groups, in: text) }
    }

    private static func groups(in text: [UInt8]) -> [Group] {
        var groups: [Group] = []
        for (index, byte) in text.enumerated() {
            let isDigit = 0x30...0x39 ~= byte
            guard isDigit || 0x61...0x7A ~= byte else { continue }
            var group = groups.last.flatMap { $0.start + $0.count == index ? $0 : nil } ?? Group(start: index, first: byte)
            if group.count > 0 { groups.removeLast() }
            group.count += 1
            group.letters += isDigit ? 0 : 1
            group.os += byte == 0x6F ? 1 : 0
            if isDigit, group.count <= 4 { group.number = group.number * 10 + Int(byte - 0x30) }
            groups.append(group)
        }
        return groups
    }

    /// From the group at `index` on: sixteen in one piece, four groups of four, 4-8-4 or 4-6-5 with at most two letters, or two or three groups
    /// of four of which the first starts like a card (the rest is out of the picture). Years are none, and a phone number is none.
    private static func isLikeACard(_ index: Int, of groups: [Group], in text: [UInt8]) -> Bool {
        let first = groups[index]
        if first.count == 16 { return first.misread <= 2 }
        guard first.count == 4 else { return false }
        // The groups that follow with at most four bytes between them.
        var run = [first]
        for next in groups[(index + 1)...].prefix(3) {
            guard let last = run.last, next.start - last.start - last.count <= 4 else { break }
            run.append(next)
        }
        let counts = run.map(\.count)
        if counts.starts(with: [4, 6, 5]) || counts.starts(with: [4, 8, 4]) { return run.prefix(3).reduce(0) { $0 + $1.misread } <= 2 }
        let fours = run.prefix { $0.count == 4 }, letters = fours.reduce(0) { $0 + $1.misread }
        if fours.count == 4 { return letters <= 2 && !fours.allSatisfy(\.isYear) }
        return fours.count >= 2 && letters <= 1 && 0x32...0x36 ~= first.first && !fours.contains(where: \.isYear) && !isPhone(index, of: groups, in: text)
    }

    /// Whether the groups from `index` on are a phone number, which has eight digits in two groups in some countries: after "Tel." or a
    /// "+", also with the country's code between them.
    private static func isPhone(_ index: Int, of groups: [Group], in text: [UInt8]) -> Bool {
        let before = groups[..<index].suffix(2) + [groups[index]]
        return before.contains { group in
            (group.start > 0 && text[group.start - 1] == 0x2B)
                || ["tel", "telefon", "phone", "fon", "fax", "mobil", "mobile", "call", "whatsapp", "hotline"]
                    .contains(String(bytes: text[group.start..<group.start + group.count], encoding: .utf8))
        }
    }

    // MARK: An ID

    private static let datePattern = compiledDoubt([#"(?<!\d)\d{1,2}[./ -]{1,2}\d{1,2}[./ -]{1,2}((?:19|20)\d\d)(?!\d)"#])

    /// Whether two dates stand there like birth and expiry: at least ten years apart, the later one not before 2000.
    private static func hasDatesOfAnID(_ text: String) -> Bool {
        let ns = text as NSString
        let years = datePattern.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { Int(ns.substring(with: $0.range(at: 1))) }
        guard let first = years.min(), let last = years.max() else { return false }
        return last >= 2000 && last - first >= 10
    }

    private static let fieldPattern = compiledDoubt([
        "familienname|geburtsname|geburtsort|staatsangehörigkeit|ausstellende behörde",
        #"surname|given names?|place of birth|nationality|date of (?:issue|expiry)"#,
        #"nom de famille|pr[ée]noms?|lieu de naissance|nationalit[ée]|cognome|luogo di nascita|cittadinanza|apellidos|lugar de nacimiento|nacionalidad"#,
    ])

    /// Two of the fields of an ID, whose heading is out of the picture or unreadable. One alone stands on signs too: "Mozarts Geburtsort".
    private static func hasFieldsOfAnID(_ text: String) -> Bool {
        let ns = text as NSString
        var fields: Set<String> = []
        for match in fieldPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) where fields.count < 2 {
            fields.insert(ns.substring(with: match.range))
        }
        return fields.count == 2
    }

    // MARK: Words with digits in them

    /// `text` with every capital I after a small letter as an l; `nil` when there is none.
    private static func withLForI(_ text: String) -> String? {
        var bytes = Array(text.utf8)
        var changed = false
        for index in bytes.indices.dropFirst() where bytes[index] == 0x49 && 0x61...0x7A ~= bytes[index - 1] {
            bytes[index] = 0x6C
            changed = true
        }
        return changed ? String(bytes: bytes, encoding: .utf8) : nil
    }

    /// `text` with the digits inside longer words read as the letters they look like, a one as an i and as an l; empty when no word has any.
    private static func withoutDigitsInWords(_ text: String) -> [String] {
        let words = text.split(separator: " ")
        func isMixed(_ word: Substring) -> Bool { word.contains(where: \.isNumber) && word.count(where: \.isLetter) >= 4 }
        guard words.contains(where: isMixed) else { return [] }
        return ["i", "l"].map { one in
            let letters: [Character: Character] = ["0": "o", "1": Character(one), "3": "e", "4": "a", "5": "s", "8": "b"]
            return words.map { isMixed($0) ? String($0.map { letters[$0] ?? $0 }) : String($0) }.joined(separator: " ")
        }
    }
}
