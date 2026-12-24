import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// The purchase's screens in the image tests (E30-21, E30-28), in the suite "Screen images" (serialized: one window drawn
/// at a time), in a file of its own for the length of `ScreenImageTests.swift`: the start page's big trip with its line
/// under "Film abspielen" (all three films free, one left) and with the lock once they are played, the purchase sheet of
/// a film, and "Vollversion" in the settings with its counts. The big trip also at the largest size that is no
/// accessibility size (xxxLarge) on the small iPhone, light, dark and with Increase Contrast: there its words stand on
/// its photo the tightest (second check 9.12.2026, K5). The test host has no price from the App Store, so the buttons
/// say "Preis wird geladen …" there.
extension ScreenImageTests {
    /// Tall enough for the big trip at the largest size, laid out under its photo.
    static let heroPageHeight: CGFloat = 2_000

    @Test(arguments: ScreenVariant.forThisRun + ScreenVariant.largestNormalForThisRun)
    func purchaseScreens(_ variant: ScreenVariant) async throws {
        let model = ScreenFixture.model()
        let proposal = try #require(model.proposals.first, "the fixture has no suggestion")
        let fonts = ScreenRendering.lineFonts(variant)
        let heroes = variant.largestNormal || variant.name.hasSuffix("-light-375") ? PurchaseHero.allCases : [.first, .locked]
        for hero in heroes {
            let purchases = try Self.purchases(filmsUsed: hero.filmsUsed)
            if let photo = ScreenFixture.photoIDs(trip: 0).first { Self.keepStagePhoto(photo, width: variant.width) }
            let view = Self.heroView(hero, variant, proposal: proposal, purchases: purchases).environment(purchases)
            let shown = try await ScreenRendering.render(view, variant, height: Self.heroPageHeight, model: model,
                                                         expecting: ["startPage.hero.play"])
            defer { shown.close() }
            let name = "purchase-hero-\(hero.rawValue)"
            let elements = shown.elements()
            print("SCREEN_TREE \(name) \(variant.name): \(elements.map { "'\($0.label)' #\($0.identifier) \($0.frame)" })")
            let bottom = (elements.map(\.frame.maxY).max() ?? variant.height) + Theme.Spacing.xl
            Self.emit("screen-\(name)-\(variant.name)", shown, to: bottom)
            let line = elements.first { $0.identifier == "startPage.hero.freeFilms" }
            #expect(line?.label == hero.line(english: variant.english), "\(name) \(variant.name): the line reads '\(line?.label ?? "nothing")'")
            let play = try #require(elements.first { $0.identifier == "startPage.hero.play" }, "\(name) \(variant.name): no play button")
            let withLock = play.label.contains(variant.english ? "with the full version" : "mit der Vollversion")
            #expect(withLock == (hero == .locked), "\(name) \(variant.name): the play button reads '\(play.label)'")
            // The symbol stands above the words at this size, so the button is at least two lines tall. In English it was 65 pt
            // for 121 pt of symbol and words, which stood over its edges (22.12.2026).
            if variant.largest { #expect(play.frame.height > 120, "\(name) \(variant.name): the play button is \(play.frame.height) pt tall") }
            for element in elements where !element.frame.isEmpty {
                #expect(element.frame.maxY < Self.heroPageHeight - 1 && element.frame.minX >= -1 && element.frame.maxX <= shown.bounds.width + 1,
                        "\(name) \(variant.name): '\(element.label)' at \(element.frame) is not on the page")
            }
            Self.check(name, variant, elements: elements, in: shown, fonts: fonts)
        }
        guard !variant.largestNormal else { return }
        try await sheetAndSettings(variant, model: model, fonts: fonts)
    }

    /// The purchase sheet of a film, and the settings' "Vollversion" with one of the three films played.
    private func sheetAndSettings(_ variant: ScreenVariant, model: AppModel, fonts: [ScreenChecks.LineFont]) async throws {
        let played = try Self.purchases(filmsUsed: 3)
        let sheet = UnlockSheet(reason: .film).environment(played)
        let shownSheet = try await ScreenRendering.render(sheet, variant, height: Self.pageHeight, model: model, expecting: ["unlock.restore"])
        defer { shownSheet.close() }
        let sheetElements = shownSheet.elements()
        print("SCREEN_TREE purchase-sheet \(variant.name): \(sheetElements.count) elements")
        // As a sheet over the whole screen shows its top.
        Self.emit("screen-purchase-sheet-\(variant.name)", shownSheet, to: variant.height)
        let said = variant.english ? "You’ve played your 3 free trip movies" : "Deine 3 kostenlosen Reise-Filme sind abgespielt"
        #expect(sheetElements.contains { $0.label.contains(said) }, "purchase-sheet \(variant.name): no '\(said)'")
        #expect(shownSheet.overflow() <= 1, "purchase-sheet \(variant.name): the sheet runs past \(Int(Self.pageHeight)) pt")
        Self.check("purchase-sheet", variant, elements: sheetElements, in: shownSheet, fonts: fonts)

        let oneUsed = try Self.purchases(filmsUsed: 1)
        let settings = NavigationRoot { SettingsView() }.environment(oneUsed)
        let page = try await ScreenRendering.render(settings, variant, height: Self.pageHeight, model: model, expecting: ["settings.freeFilms"])
        defer { page.close() }
        let elements = page.elements()
        print("SCREEN_TREE purchase-settings \(variant.name): \(elements.count) elements")
        let films = try #require(elements.first { $0.identifier == "settings.freeFilms" }, "purchase-settings \(variant.name): no film count")
        let left = variant.english ? "2 of 3 free left" : "noch 2 von 3 kostenlos"
        #expect(films.label.contains(left), "purchase-settings \(variant.name): the films read '\(films.label)'")
        let redeem = elements.last { $0.label == (variant.english ? "Redeem Code" : "Code einlösen") }
        Self.emit("screen-purchase-settings-\(variant.name)", page, from: films.frame.minY - 3 * Theme.Spacing.xl,
                  to: (redeem?.frame.maxY ?? films.frame.maxY + 400) + Theme.Spacing.xl)
        Self.check("purchase-settings", variant, elements: elements, in: page, fonts: fonts)
    }

    /// The usual checks of a drawn screen (`ScreenChecks`), as `mainScreens` makes them.
    static func check(_ name: String, _ variant: ScreenVariant, elements: [ScreenChecks.Element], in shown: RenderedScreen,
                      fonts: [ScreenChecks.LineFont]) {
        let findings = ScreenChecks.findings(in: elements, screen: shown.bounds, english: variant.english, shelves: shown.shelves(),
                                             bars: shown.bars(), fonts: fonts)
        for finding in findings {
            print("SCREEN_FAIL \(name) \(variant.name) | \(finding)")
            Issue.record("\(name) \(variant.name): \(finding)")
        }
        if findings.isEmpty { print("SCREEN_OK \(name) \(variant.name)") }
    }

    /// The part of a tall page from `top` to `bottom` as `PREVIEW_JPEG` lines: the card or the section, not the empty page.
    private static func emit(_ name: String, _ shown: RenderedScreen, from top: CGFloat = 0, to bottom: CGFloat) {
        let upper = max(0, top), lower = min(shown.bounds.height, max(bottom, upper + 1))
        let part = shown.image().cgImage?.cropping(to: CGRect(x: 0, y: upper, width: shown.bounds.width, height: lower - upper))
        AtlasRenderingTests.emit(name, part.map { UIImage(cgImage: $0) }?.jpegData(compressionQuality: 0.55))
    }

    /// A purchase of its own, read and not bought: `filmsUsed` of the three free films played (without this iPhone's mark
    /// every film counts), all albums free.
    private static func purchases(filmsUsed: Int) throws -> Purchases {
        let suite = "albumist.tests.screens.purchases.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(try FreeFilmLedger(startingWithUsed: filmsUsed).stored(), forKey: "purchases.films")
        let purchases = Purchases(defaults: defaults)
        purchases.assumeEntitlementsRead()
        return purchases
    }

    /// A landscape as the trip's photo on the stage, in the size the stage asks for: the simulator's library is empty.
    static func keepStagePhoto(_ id: AssetID, width: CGFloat) {
        let format = UIGraphicsImageRendererFormat(), size = CGSize(width: 1_860, height: 1_240)
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            AtlasRenderingTests.sampleCover().draw(in: CGRect(origin: .zero, size: size))
        }
        let cut = TravelBookCover.Photo(columns: Int((width * max(UITraitCollection.current.displayScale, 1)).rounded()))
        let isKept = ThumbnailCache.shared.keepCover(photo, screenshot: false, for: id, pixels: CGSize(width: cut.columns, height: cut.rows))
        #expect(isKept, "the landscape is not sharp enough for \(cut)")
    }

    /// The start page's big trip as `StartSections` draws it (A204): the stage from the screen's upper edge on, over its foot the sheet with
    /// the free films' line, with a long name.
    private static func heroView(_ hero: PurchaseHero, _ variant: ScreenVariant, proposal: AlbumProposal, purchases: Purchases) -> some View {
        let english = variant.english, largest = variant.typeSize.isAccessibilitySize
        let stage = TravelStageState(), flight = TravelStageFlight()
        stage.screen = CGSize(width: variant.width, height: variant.height)
        stage.shows(true)
        let title = english ? "Dolomites and Lake Garda" : "Dolomiten und Gardasee"
        let when = english ? "July 2025" : "Juli 2025"
        let words = TripWords(name: title, when: when, whenBesideTitle: when, days: english ? "12 days" : "12 Tage",
                              places: english ? "9 places" : "9 Orte", photos: english ? "214 photos" : "214 Fotos")
        let trip = FilmTrip(id: proposal.id, assets: ScreenFixture.photoIDs(trip: 0))
        let badge = purchases.filmBadge(FreeFilm(trip: trip, trips: FilmTrips([trip])), offer: hero.reason.isOffer)
        return VStack(spacing: 0) {
            TravelStageView(hero: TravelHero(trip: proposal.id, reason: hero.reason), title: title, words: words,
                            covers: Array(ScreenFixture.photoIDs(trip: 0).prefix(1)), hidesPreview: false, plays: true, badge: badge,
                            stage: stage, flight: flight, onOpen: {}, onPlay: {})
            StartFreeFilmsLine(badge: badge)
                .padding(.vertical, Theme.Spacing.xl)
                .modifier(TravelStageSheet(stage: stage, flight: flight, isOn: !largest))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.background)
        .ignoresSafeArea()
    }
}

extension ScreenVariant {
    /// The small iPhone at xxxLarge, light, dark and with Increase Contrast (K5), in the German pass only: the German
    /// words are the longest, and a German variant is never drawn in a run in English (`forThisRun`).
    static var largestNormalForThisRun: [ScreenVariant] {
        guard runLanguage == "de" else { return [] }
        return [
            ScreenVariant(name: "de-light-375-xxxlarge", largestNormal: true),
            ScreenVariant(name: "de-dark-375-xxxlarge", dark: true, largestNormal: true),
            ScreenVariant(name: "de-light-375-xxxlarge-contrast", largestNormal: true, increaseContrast: true),
        ]
    }
}

/// The big trip's states of the free films (`FilmBadge`): the film offer of the first visit with all three films free,
/// the offer with one left, and the newest trip once all three are played (the offer is never locked, `FilmGate.mayOffer`).
private enum PurchaseHero: String, CaseIterable {
    case first, oneLeft, locked

    var filmsUsed: Int {
        switch self {
        case .first: 0
        case .oneLeft: 2
        case .locked: 3
        }
    }

    var reason: TravelHero.Reason { self == .locked ? .newest : .mostFavorites }

    /// The line under "Film abspielen", as the string catalog has it.
    func line(english: Bool) -> String {
        switch self {
        case .first: english ? "Your first 3 movies are free." : "Die ersten 3 Filme sind kostenlos."
        case .oneLeft: english ? "Free: 1 more trip as a movie" : "Kostenlos: noch 1 Reise als Film"
        case .locked: english ? "Play more trips as movies with the full version." : "Jede weitere Reise als Film gibt es mit der Vollversion."
        }
    }
}
