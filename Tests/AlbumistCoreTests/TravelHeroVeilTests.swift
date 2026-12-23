import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// The veil over the start page's big trip follows its words (`TravelHero.veil`; second check of the purchase screens
/// 9.12.2026, K5): the free films' line under "Film abspielen" took the words up into the clear part of the fixed veil,
/// where the white title read about 1.8:1 on a bright photo (iPhone SE at xxxLarge, Mac proof 48258193589).
@Suite("The big trip's veil follows its words")
struct TravelHeroVeilTests {
    /// How dark the veil is at `location` (the stops in between drawn straight, as a linear gradient does).
    static func opacity(at location: Double, _ stops: [TravelHero.VeilStop]) -> Double {
        guard let first = stops.first, location > first.location else { return 0 }
        for (lower, upper) in zip(stops, stops.dropFirst()) where location <= upper.location {
            return lower.opacity + (upper.opacity - lower.opacity) * (location - lower.location) / (upper.location - lower.location)
        }
        return stops.last?.opacity ?? 0
    }

    /// The contrast of a colour (sRGB) on a white photo under black of `opacity`, as WCAG 2 has it.
    static func contrast(of colour: [Double], under opacity: Double) -> Double {
        func linear(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        func luminance(_ colour: [Double]) -> Double { zip([0.2126, 0.7152, 0.0722], colour).reduce(0) { $0 + $1.0 * linear($1.1) } }
        return (luminance(colour) + 0.05) / (luminance(Array(repeating: 1 - opacity, count: 3)) + 0.05)
    }

    @Test func lowWordsKeepDraftOnesVeil() {
        // Never lighter than draft 1's, also for a short block of words.
        for top in [0.62, 0.7, 1.0] {
            let stops = TravelHero.veil(wordsTop: top, stronger: false)
            #expect(stops.map(\.location) == [0.28, 0.62, 1], "words from \(top)")
            #expect(stops.map(\.opacity) == [0, 0.68, 0.8], "words from \(top)")
        }
        #expect(TravelHero.veil(wordsTop: 0.7, stronger: true).map(\.opacity) == [0, 0.82, 0.9])
    }

    /// The first line is the small golden time, then the name and the facts in warm white: each at least 4.5:1 on a white
    /// photo from its top on, wherever the words begin (M9: 2.3 to 4:1 before), and 7:1 with Increase Contrast.
    @Test func theSmallGoldenLineReadsOnAWhitePhoto() throws {
        let style = try AppSource.read("App/Albumist/Map/World/Film/FilmStyle.swift")
        #expect(style.contains("static let warm = Color(red: 1.0, green: 0.80, blue: 0.52)"))
        #expect(style.contains("static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)"))
        for step in 1...20 {
            let top = Double(step) * 0.05
            for (stronger, least) in [(false, 4.5), (true, 7.0)] {
                let stops = TravelHero.veil(wordsTop: top, stronger: stronger)
                for line in [top, top + 0.05, min(top + 0.3, 1)] {
                    let read = Self.contrast(of: [1, 0.80, 0.52], under: Self.opacity(at: line, stops))
                    #expect(read >= least, "words from \(top): \(read):1 at \(line), stronger \(stronger)")
                }
            }
        }
        // The photo over the words stays clear: its top without the veil.
        #expect(Self.opacity(at: 0.1, TravelHero.veil(wordsTop: 0.43, stronger: false)) == 0)
    }

    @Test func theVeilStaysOnTheCardInOrder() {
        for step in -5...25 {
            let stops = TravelHero.veil(wordsTop: Double(step) / 20, stronger: step.isMultiple(of: 2))
            let locations = stops.map(\.location)
            #expect(locations == locations.sorted() && locations[0] >= 0 && locations[1] > locations[0] && locations[2] == 1, "\(stops)")
        }
        #expect(TravelHero.veil(wordsTop: .nan, stronger: false) == TravelHero.veil(wordsTop: 0.5, stronger: false))
    }

    /// The photo is 4:3 and grows where the words on it need more: the iPhone SE at xxxLarge. The badge over them is gone
    /// (E30-137): nothing else asks for room.
    @Test func thePhotoHoldsItsWords() {
        let small = 343.0
        #expect(TravelHero.posterAspect(width: small, words: 180) == 4.0 / 3.0)
        #expect(TravelHero.posterAspect(width: small, words: 0) == 4.0 / 3.0, "not measured yet")
        for words in [258.0, 269, 300] {
            let height = small / TravelHero.posterAspect(width: small, words: words)
            #expect(abs(height - words) < 0.001, "\(words): \(height) pt")
        }
        for width in [0, -1, Double.nan, .infinity] {
            #expect(TravelHero.posterAspect(width: width, words: 200) == 4.0 / 3.0)
        }
        #expect(TravelHero.posterAspect(width: small, words: .nan) == 4.0 / 3.0)
    }

    /// The arrow of a trip without a film (E30-137) stands beside the facts, at the lower end of the words: white on it reads
    /// at least 4.5:1 on a white photo, 7:1 with Increase Contrast, by the veil alone; its glass is clear and adds nothing.
    /// The words of such a trip, without the button, are about 115 pt high on a photo of 257 (iPhone SE) and 278 (iPhone 18 Pro).
    @Test func theArrowReadsOnAWhitePhoto() {
        for (words, photo) in [(115.0, 257.25), (115, 277.5), (150, 257.25)] {
            for (stronger, least) in [(false, 4.5), (true, 7.0)] {
                let stops = TravelHero.veil(wordsTop: 1 - (words - 16) / photo, stronger: stronger)
                // From the top of its circle (16 pt of padding under 36 pt of glass) to its bottom.
                for up in [52.0, 34, 16] {
                    let read = Self.contrast(of: [1, 1, 1], under: Self.opacity(at: 1 - up / photo, stops))
                    #expect(read >= least, "\(read):1 \(up) pt over the lower edge, words \(words), photo \(photo), stronger \(stronger)")
                }
            }
        }
    }

    /// The card measures its words and draws this veil with them; nothing else draws one.
    @Test func theCardDrawsTheVeilOfItsMeasuredWords() throws {
        let source = try AppSource.read("App/Albumist/Views/Start/TravelHeroCard.swift")
        let travel = AppSource.code(source)
        #expect(travel.contains(".overlay { TravelHeroVeil(wordsHeight: wordsHeight, padding: Theme.Spacing.l) }"))
        #expect(source.contains("GeometryCycleWatch.note(\"TravelHeroCard.words\", $0)\n            wordsHeight = $0"))
        #expect(!travel.contains("LinearGradient("), "a veil of its own on the card")
        let veil = AppSource.code(try AppSource.read("App/Albumist/Views/Start/TravelHeroVeil.swift"))
        #expect(veil.contains("TravelHero.veil(wordsTop: top, stronger: contrast == .increased)"))
        #expect(veil.contains("Double(1 - (wordsHeight - padding) / proxy.size.height) : 0.5"))
    }

    /// A place's photos (`PhotoStoryView`): white words stood on the photo with a shadow alone, 3:1 on pale grass (Apple's audit, Mac run
    /// 51212782050; before it the tab bar under the map hid them from it). Now a veil: 4.5:1 and more on a white photo from their first line on.
    @Test func theWordsOfAPhotoStoryStandOnAVeil() throws {
        let source = AppSource.code(try AppSource.read("App/Albumist/Map/World/PhotoStoryView.swift"))
        #expect(source.contains(".background { PhotoStoryVeil() }"))
        let veil = try #require(AppSource.body(of: "private struct PhotoStoryVeil: View", in: source))
        let numbers = try #require(veil.firstRange(of: "let words =")).lowerBound
        let shares = veil[numbers...].prefix(while: { !$0.isNewline }).matches(of: /[0-9]\.[0-9]+/).compactMap { Double($0.output) }
        try #require(shares.count == 4, "\(shares)")
        let (strongWords, words, strongEdge, edge) = (shares[0], shares[1], shares[2], shares[3])
        #expect(Self.contrast(of: [1, 1, 1], under: words) >= 6 && edge >= words)
        #expect(Self.contrast(of: [1, 1, 1], under: strongWords) >= 7 && strongEdge >= strongWords)
    }
}
