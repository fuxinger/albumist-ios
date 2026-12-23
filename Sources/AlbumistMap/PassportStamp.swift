import Foundation

/// The small print on the passport's paper (`PassportStyle.note` in the app), 0xRRGGBB: here, so that Linux measures it against the page.
///
/// Nearly as strong as the ink. Letters this small and thin are drawn paler than their colour, and behind them lie the paper's waves:
/// Apple's audit failed the same three lines of a country's page with 0x675E51 (5.0 : 1 on the page as drawn, Mac run 51105347887)
/// and with 0x574F44 (6.4 : 1, run 51209013622), never the line in ink (11.7 : 1) between them.
public enum PassportPrint {
    public static let light: UInt32 = 0x3A342B
    public static let dark: UInt32 = 0xDFD5C5
    /// Only for what is drawn, never for words: waves, dashed rings, hatching.
    public static let lineLight: UInt32 = 0x574F44
    public static let lineDark: UInt32 = 0xB9AE9E

    /// Where the waves of a country's page have faded, in points from the top of the page: above the first line of small print. On every
    /// other page they fade above the page's number.
    public static let quietBelowOnCountry: Double = 300
    public static let quietBelow: Double = 456
    /// The way they fade on.
    public static let fade: Double = 28
}

/// How a country's stamp looks (draft 3, E30-109): its form, its ink and how crooked it sits. It hangs on the country's code
/// alone, so a stamp never changes when older photos bring a country before it or one leaves.
public struct PassportStamp: Sendable, Equatable {
    public enum Form: String, Sendable, CaseIterable {
        case circle, rectangle, oval, octagon, ticket
    }

    /// The inks, each checked for 4.5 : 1 on the light page and, in its bright kind, on the dark one.
    public enum Ink: String, Sendable, CaseIterable {
        case plum, wine, blue, brown, ochre, rust, olive, petrol, mulberry

        /// Red, green and blue on the light page, 0xRRGGBB.
        public var light: UInt32 {
            switch self {
            case .plum: 0x5A3570
            case .wine: 0x8E2A38
            case .blue: 0x234A92
            case .brown: 0x6B4A2E
            case .ochre: 0x80520F
            case .rust: 0xA33620
            case .olive: 0x435727
            case .petrol: 0x1B5C60
            case .mulberry: 0x6D2F4F
            }
        }

        /// On the dark page.
        public var dark: UInt32 {
            switch self {
            case .plum: 0xCFAEEA
            case .wine: 0xF3A7B1
            case .blue: 0xA7C0F2
            case .brown: 0xE3C4A2
            case .ochre: 0xEFCB8B
            case .rust: 0xF6AC97
            case .olive: 0xC2D7A0
            case .petrol: 0x99DADA
            case .mulberry: 0xECB6D0
            }
        }
    }

    public var form: Form
    public var ink: Ink
    /// Degrees, clockwise; never quite straight.
    public var tilt: Double

    /// Width and height in points on a page 345 points wide.
    public var size: (width: Double, height: Double) {
        switch form {
        case .circle: (128, 128)
        case .rectangle: (150, 96)
        case .oval: (150, 104)
        case .octagon: (124, 124)
        case .ticket: (156, 92)
        }
    }

    public init(form: Form, ink: Ink, tilt: Double) {
        self.form = form
        self.ink = ink
        self.tilt = tilt
    }

    /// The stamp of a country: those of the draft as Fuchs saw them, every other from its code.
    public init(country code: String) {
        if let drawn = Self.drawn[code.uppercased()] {
            self = drawn
            return
        }
        // FNV-1a: the same on every device and in every run (`Hasher` is not).
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in code.uppercased().utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
        hash ^= hash >> 29
        let forms = Form.allCases, inks = Ink.allCases
        let tilt = Double(4 + (hash / 1_000) % 7)
        self.init(form: forms[Int(hash % UInt64(forms.count))], ink: inks[Int((hash / 64) % UInt64(inks.count))],
                  tilt: (hash / 9_000) % 2 == 0 ? tilt : -tilt)
    }

    private static let drawn: [String: PassportStamp] = [
        "FR": PassportStamp(form: .circle, ink: .plum, tilt: -8), "AT": PassportStamp(form: .rectangle, ink: .wine, tilt: 6),
        "PT": PassportStamp(form: .oval, ink: .blue, tilt: -4), "US": PassportStamp(form: .ticket, ink: .brown, tilt: 9),
        "DK": PassportStamp(form: .octagon, ink: .ochre, tilt: -10), "JP": PassportStamp(form: .circle, ink: .rust, tilt: 5),
        "IT": PassportStamp(form: .rectangle, ink: .olive, tilt: -6), "IS": PassportStamp(form: .oval, ink: .petrol, tilt: 7),
        "QA": PassportStamp(form: .ticket, ink: .mulberry, tilt: -5),
    ]
}
