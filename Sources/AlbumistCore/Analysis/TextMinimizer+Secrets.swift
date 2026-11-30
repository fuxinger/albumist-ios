import Foundation

/// The words and patterns of `TextMinimizer.namesSecret` (security review S-10, 29.11.2026): texts
/// with a secret store no text at all.
extension TextMinimizer {
    /// 4 to 8 digits, also in groups ("123 456").
    private static let codeDigits = #"(?:\d ?){3,7}\d(?!\d)"#
    private static let codeLabel = #"(?:pin|tan|puk|m-?tan|sms-?tan|push-?tan|chip-?tan|pin2|puk2)"#
    private static let codeSuffix = #"(?:[- ]?code|[- ]?nummer|[- ]?nr\.?)"#

    /// The words of `namesSecret`, matched in lower case with single spaces. A leading `B` stands
    /// for "no letter or digit before", a trailing `E` for "no letter after"; without them a word
    /// is also found inside a longer one ("WLAN-Passwort", "Einmalpasswort").
    /// The two marks are upper case and can never be part of a word (the text is lower case).
    static let secretWords: [String] = [
        // Passwords.
        #"pa(?:ss|ß)w[oö]rt"#, #"kennw[oö]rt"#, "Bpassword", "Bpasscode", "Bpassphrase",
        // Recovery keys, backup codes, seed phrases, private keys.
        #"Brecovery[- ](?:key|code|phrase|sheet)"#, #"wiederherstellungs-?(?:schlüssel|code|phrase)"#,
        #"Bbackup[- ]?codes?E"#, #"Bsicherungscodes?E"#, #"Bseed[- ]?(?:phrase|words?)E"#, #"Bsecret[- ](?:phrase|key)E"#,
        #"Bmnemonic[- ](?:phrase|words?|seed)E"#, #"Bprivate[- ]key"#, #"Bprivater schlüssel"#, #"Bgeheime(?:r schlüssel| phrase)"#,
        // A PIN, TAN or PUK with its number after a colon, "lautet", "is" or "PIN-Code"; a bare
        // "PIN 4711" is `bareCodePattern`. The words for a PIN alone.
        "B" + codeLabel + codeSuffix + #"?(?!\p{L}) ?[:=] ?"# + codeDigits,
        "B" + codeLabel + codeSuffix + #"? (?:lautet|ist|is)(?: die| der)?:? "# + codeDigits,
        "B" + codeLabel + codeSuffix + #"(?!\p{L}) "# + codeDigits,
        #"B(?:m-?tan|sms-?tan|push-?tan|chip-?tan)(?!\p{L}) "# + codeDigits,
        #"Bgeheimzahl"#,
        // Tax and social security numbers. "Identifikationsnummer" only with "Steuer": the
        // creditor, VAT, vehicle and business ones stand on every SEPA invoice or car paper.
        #"Bsteuer[- ]?id(?:[- ]?nr\.?)?E"#, #"Bsteuer-?identifikationsnummer"#, #"Bsteuerliche identifikationsnummer"#,
        #"Btax (?:id|identification number|file number)E"#, #"Btaxpayer (?:id|identification)"#,
        "sozialversicherungsnummer", "sozialversicherungs-nummer", "rentenversicherungsnummer", #"Bsv[- ]?(?:nummer|nr\.?)E"#,
        #"Bsocial security (?:number|no\.?)E"#, #"BssnE"#, #"Bnational insurance (?:number|no\.?)E"#,
        // ID numbers ("passport no." but not "passport not required").
        #"B(?:personal)?ausweis-?(?:nummer|nr\.?)"#, #"B(?:reise)?pass-?(?:nummer|nr\.?)E"#, #"Bpassport (?:number|no\.?)E"#,
        #"Bid card (?:number|no\.?)E"#,
        // Account numbers and bank codes; not the customer's or contract's account at a shop.
        #"B(?<!kunden-)(?<!vertrags-)(?:bank|giro)?konto[- ]?(?:nummer|nr\.?)"#, #"Bkto\.? ?-?nr\.?"#, #"Bbankleitzahl"#, #"BblzE"#,
        #"B(?<!customer )account (?:number|no\.?)E"#, #"Bsort codeE"#, #"Brouting numberE"#,
    ]

    static let secretPattern: NSRegularExpression = {
        let parts = secretWords.map { word -> String in
            var core = word
            if core.hasPrefix("B") { core = #"(?<![\p{L}\p{N}])"# + core.dropFirst() }
            if core.hasSuffix("E") { core = core.dropLast() + #"(?!\p{L})"# }
            return core
        }
        return compiled("(?:" + parts.joined(separator: "|") + ")")
    }()

    /// "PIN 4711", "TAN 123 456" with only a space: in capitals only ("Pin 80331 München" is a
    /// map pin) and not a year ("PIN 2024 Sale").
    static let bareCodePattern = compiled(
        #"(?<![\p{L}\p{N}])(?:PIN|TAN|PUK)2? (?!(?:19|20)\d\d(?!\d)(?! ?\d))"# + codeDigits)

    /// A number and one word of 3 to 8 lower-case letters, the way wallets show a seed phrase.
    private static let numberedWord = compiled(#"(?<![\p{L}\p{N}])([0-9]{1,2})[.):]? ?([a-z]{3,8})(?!\p{L})"#)

    /// Whether `compact` (single spaces, case kept) holds the words numbered 1 to 12, each a single
    /// word of 3 to 8 lower-case letters, at least 10 of them different: a seed phrase shown
    /// without its name. Lists of names, foods or months ("1. Milch", "1 Jan") start with a
    /// capital; days with their weekday ("1 fri 2 sat …") repeat after seven.
    static func hasNumberedSeedPhrase(_ compact: String) -> Bool {
        var words: [Int: String] = [:]
        let ns = compact as NSString
        for match in numberedWord.matches(in: compact, range: NSRange(location: 0, length: ns.length)) {
            guard let n = Int(ns.substring(with: match.range(at: 1))), (1...12).contains(n), words[n] == nil else { continue }
            words[n] = ns.substring(with: match.range(at: 2))
        }
        return words.count == 12 && Set(words.values).count >= 10
    }

    /// A pattern written in this file; a typo in it is a programming error found by the tests.
    private static func compiled(_ pattern: String) -> NSRegularExpression {
        do { return try NSRegularExpression(pattern: pattern) } catch { preconditionFailure("TextMinimizer pattern: \(error)") }
    }
}
