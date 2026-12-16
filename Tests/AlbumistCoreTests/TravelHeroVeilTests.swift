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

    @Test func wordsAsInDraftOneKeepItsVeil() {
        // Draft 1: the name on two lines, its time and "Film abspielen" without the line under it; a shorter block too.
        for top in [0.45, 0.5, 0.7, 1.0] {
            let stops = TravelHero.veil(wordsTop: top, stronger: false)
            #expect(stops.map(\.location) == [0.28, 0.62, 1], "words from \(top)")
            #expect(stops.map(\.opacity) == [0, 0.68, 0.8], "words from \(top)")
        }
        #expect(TravelHero.veil(wordsTop: 0.45, stronger: true).map(\.opacity) == [0, 0.82, 0.9])
    }

    @Test func tallerWordsTakeTheVeilUp() {
        // The SE at xxxLarge with the lock's line on two lines: the words began at about 0.23 of the card.
        let stops = TravelHero.veil(wordsTop: 0.23, stronger: false)
        #expect(abs(stops[0].location - 0.06) < 0.001 && abs(stops[1].location - 0.40) < 0.001, "\(stops)")
        // Where the title's first line stands (about a tenth below the words' top, the padding included) the veil is
        // at least half dark for words anywhere from the top of the card down to draft 1's place: about 3.3:1 for the
        // large white title on a white photo, as in draft 1.
        for step in 0...12 {
            let top = Double(step) * 0.05
            let title = Self.opacity(at: top + 0.1, TravelHero.veil(wordsTop: top, stronger: false))
            #expect(title >= (top < 0.17 ? 0.39 : 0.5), "words from \(top): the title stands on \(title)")
        }
    }

    @Test func theVeilStaysOnTheCardInOrder() {
        for step in -5...25 {
            let stops = TravelHero.veil(wordsTop: Double(step) / 20, stronger: step.isMultiple(of: 2))
            let locations = stops.map(\.location)
            #expect(locations == locations.sorted() && locations[0] >= 0 && locations[2] == 1, "\(stops)")
            #expect(locations[1] - locations[0] >= 0.1 - 1e-9, "\(stops)")
        }
        #expect(TravelHero.veil(wordsTop: .nan, stronger: false).map(\.location) == [0.28, 0.62, 1])
    }

    /// The card measures its words and draws this veil with them; nothing else draws one.
    @Test func theCardDrawsTheVeilOfItsMeasuredWords() throws {
        let source = try AppSource.read("App/Albumist/Views/Start/StartTravel.swift")
        let travel = AppSource.code(source)
        #expect(travel.contains(".overlay { TravelHeroVeil(wordsHeight: wordsHeight) }"))
        // Draft E2 of A144, version 2 (probe branch): the card stands in a stack with the free films' line under it.
        #expect(source.contains("GeometryCycleWatch.note(\"StartTravel.heroWords\", $0)\n                                wordsHeight = $0"))
        #expect(!travel.contains("LinearGradient("), "a veil of its own on the card")
        let veil = AppSource.code(try AppSource.read("App/Albumist/Views/Start/TravelHeroVeil.swift"))
        #expect(veil.contains("TravelHero.veil(wordsTop: top, stronger: contrast == .increased)"))
        #expect(veil.contains("let top = proxy.size.height > 0 && wordsHeight > 0 ? Double(1 - wordsHeight / proxy.size.height) : 0.45"))
    }
}
