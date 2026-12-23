import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The passport's own colours (draft 3, E30-109): paper, ink and the desk it lies on. One of the few places with a look of its
/// own (E30-18: the moments people show); everything around the book is the system's. The words on paper keep 4.5 : 1 in every
/// setting, with "Increase Contrast" 7 : 1.
enum PassportStyle {
    /// The page as drawn: everything on it has its place in these points, the book scales as a whole.
    static let page = CGSize(width: 345, height: 483)

    static let paper = adaptive(0xF7F2E8, 0x2B2621)
    /// Towards the spine, and the block of pages under the open one.
    static let edge = adaptive(0xECE3D2, 0x221E1A)
    static let ink = adaptive(0x2B2722, 0xF0E9DD)
    /// Small print.
    static let note = adaptive(PassportPrint.light, PassportPrint.dark)
    /// Drawn lines in the colour of print, paler than words may be.
    static let line = adaptive(PassportPrint.lineLight, PassportPrint.lineDark, contrastLight: PassportPrint.light, contrastDark: PassportPrint.dark)
    static let petrol = adaptive(0x0D4A52, 0x8FD0D4)
    static let deskCentre = adaptive(0xEEE9E1, 0x171513)
    static let deskEdge = adaptive(0xDCD4C7, 0x0A0908)
    /// Small print on the desk under the book, which is darker than paper.
    static let deskNote = adaptive(0x574F44, 0xB9AE9E, contrastLight: 0x3A342B, contrastDark: 0xDDD3C3)

    static func color(_ ink: PassportStamp.Ink) -> Color { adaptive(ink.light, ink.dark) }

    /// A colour that follows the page: light, dark, and either with "Increase Contrast".
    static func adaptive(_ light: UInt32, _ dark: UInt32, contrastLight: UInt32? = nil, contrastDark: UInt32? = nil) -> Color {
        Color(uiColor: UIColor { traits in
            let strong = traits.accessibilityContrast == .high
            return traits.userInterfaceStyle == .dark ? rgb(strong ? contrastDark ?? dark : dark) : rgb(strong ? contrastLight ?? light : light)
        })
    }

    private static func rgb(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255, blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    /// The large numbers and names on paper.
    static func serif(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }

    /// The words of a stamp and the machine lines, in the app's language.
    static var words: ProposalWords {
        ProposalWords(localization: Bundle.main.preferredLocalizations.first, region: Locale.current.region?.identifier)
    }

    static func countryName(_ code: String) -> String { AtlasStyle.countryName(code) }

    /// For a stamp or half a line; VoiceOver always gets the whole name.
    static func shortCountryName(_ code: String) -> String {
        CountryCode.shortName(code, titles) ?? countryName(code)
    }

    static func continentName(_ continent: Continent) -> String { DateRangeFormatter(language: titles).continentName(continent) }

    private static var titles: TitleLanguage { words.language == .german ? .german : .english }
}

/// The small unevenness of paper and rubber ink (`PaperNoise`), made once and kept: two small tiles.
@MainActor
enum PassportTexture {
    static let grain = tile(PaperNoise.grain(side: 128), side: 128)
    private static let inks = (0..<3).map { tile(PaperNoise.ink(side: 128, seed: UInt64($0 + 1)), side: 128) }

    /// One of three kinds of wear; a country always has the same.
    static func ink(for code: String) -> Image { inks[code.unicodeScalars.reduce(0) { $0 + Int($1.value) } % inks.count] }

    /// Black with `alpha`, two pixels to a point: finer than a page's lines.
    private static func tile(_ alpha: [UInt8], side: Int) -> Image {
        let pixels = alpha.flatMap { [0, 0, 0, $0] as [UInt8] }
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info, provider: provider, decode: nil,
                                  shouldInterpolate: true, intent: .defaultIntent) else { return Image(size: CGSize(width: 1, height: 1)) { _ in } }
        return Image(decorative: image, scale: 2)
    }
}
