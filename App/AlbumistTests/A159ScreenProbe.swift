import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// Pictures of the screens part 2 of the app review A159 corrects without a draft (Fuchs 17.12.2026, E30-90; points 8,
/// 10, 13, 19), for a look before the pull request and for its pictures: „Dein Zuhause“ with each place on a small map,
/// the small map at its hard places, „Kein Zugriff“ with the way as a picture, the empty start page with a picture
/// instead of a paragraph, the purchase sheet's words. On the iPhone 18 Pro (the Mac proof's role `pro`) and at the
/// iPhone SE's 375 × 667, light, dark and at the largest text.
///
/// A probe like `DraftA159Probe`: it prints what the checks find (`DRAFT_FAIL`) and fails nothing; pictures only in the
/// German pass (`PREVIEW_JPEG a159-d1-…`); only in the Mac proof (`FilmProofGate`). Test data: public places, no one's
/// home.
@Suite("A159 part 2 pictures", .serialized)
@MainActor
struct A159ScreenProbe {
    static let places = RecurringPlaceAnswers(places: [
        PlaceAnswer(id: AlbumistID("a159-place-1"), center: GeoCoordinate(latitude: 53.55, longitude: 9.99), oftenHere: true,
                    name: "Hamburg", answeredAt: Date(timeIntervalSince1970: 1_790_000_000), kind: .parents),
        PlaceAnswer(id: AlbumistID("a159-place-2"), center: GeoCoordinate(latitude: 47.49, longitude: 11.1), oftenHere: true,
                    name: "Garmisch-Partenkirchen", answeredAt: Date(timeIntervalSince1970: 1_790_000_000)),
        PlaceAnswer(id: AlbumistID("a159-place-3"), center: GeoCoordinate(latitude: 39.57, longitude: 2.65), oftenHere: true,
                    name: "Palma", answeredAt: Date(timeIntervalSince1970: 1_790_000_000), kind: .secondHome),
    ])

    /// The small map where its drawing is hard: by the date line, with the meridian opposite running through land, in the
    /// middle of a continent, on a small island, far north.
    static let hardPlaces: [(String, GeoCoordinate)] = [
        ("Suva", GeoCoordinate(latitude: -18.14, longitude: 178.44)), ("Anchorage", GeoCoordinate(latitude: 61.22, longitude: -149.9)),
        ("Alice Springs", GeoCoordinate(latitude: -23.7, longitude: 133.88)), ("Funchal", GeoCoordinate(latitude: 32.65, longitude: -16.91)),
        ("Tromsø", GeoCoordinate(latitude: 69.65, longitude: 18.96)), ("Singapur", GeoCoordinate(latitude: 1.29, longitude: 103.85)),
    ]

    @Test(.enabled(if: FilmProofGate.isOn))
    func pictures() async throws {
        guard ScreenVariant.runLanguage == "de" else { return }
        let host = DraftScreenProbe.hostSize()
        func look(_ name: String, dark: Bool = false, largest: Bool = false) -> ScreenVariant {
            DraftA159Probe.variant(name, host, dark: dark, largest: largest)
        }
        var findings = 0
        // Point 13: „Dein Zuhause“ with three places, each on its small map.
        for variant in [look("pro-light"), look("pro-dark", dark: true), look("se-light"), look("pro-xxxl", largest: true)] {
            findings += try await picture("a159-d1-orte-\(variant.name)", variant, expecting: ["home.addPlace"],
                                          setup: { $0.setRecurringPlacesForTesting(Self.places) }) {
                AnyView(NavigationRoot { HomeSettingsView() })
            }
        }
        for variant in [look("pro-light"), look("pro-dark", dark: true)] {
            findings += try await picture("a159-d1-karten-\(variant.name)", variant, expecting: ["Suva"]) {
                AnyView(LocatorSamples(places: Self.hardPlaces))
            }
        }
        // Point 19: no access, the big button and the picture of the switch; on the access page too.
        for variant in [look("pro-light"), look("pro-dark", dark: true), look("se-xxxl", largest: true)] {
            findings += try await picture("a159-d1-zugriff-\(variant.name)", variant, expecting: ["access.settings"],
                                          setup: { $0.access = .denied }) {
                AnyView(NoPhotoAccessView())
            }
        }
        for variant in [look("pro-light"), look("se-light")] {
            findings += try await picture("a159-d1-start-zugriff-\(variant.name)", variant, expecting: ["access.settingsPicture"],
                                          setup: { $0.access = .denied }) {
                AnyView(OnboardingView(path: [.access]))
            }
        }
        // Point 8: the empty start page, a picture of what Albumist needs instead of a paragraph.
        for (state, variant) in [(EmptyLibraryState.emptyLibrary, look("pro-light")), (EmptyLibraryState.emptyTrialYear(2024), look("pro-dark", dark: true)),
                                 (EmptyLibraryState.emptyLibrary, look("se-xxxl", largest: true))] {
            findings += try await picture("a159-d1-leer-\(variant.name)", variant, expecting: ["overview.libraryHint.needs"]) {
                AnyView(ScrollView { EmptyLibraryCard(state: state).padding() }.background(Theme.background))
            }
        }
        // Point 10: the purchase sheet's words, with the three free films played.
        let played = try Self.purchases(filmsUsed: 3)
        findings += try await picture("a159-d1-kauf-de-pro-light", look("pro-light"), expecting: ["unlock.restore"]) {
            AnyView(UnlockSheet(reason: .film).environment(played))
        }
        print("DRAFT_SUMMARY a159 part 2: \(findings) findings")
    }

    /// The purchase state with `filmsUsed` of the free films played (as `ScreenImageTests` makes it).
    static func purchases(filmsUsed: Int) throws -> Purchases {
        let suite = "albumist.tests.a159.purchases.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(try FreeFilmLedger(startingWithUsed: filmsUsed).stored(), forKey: "purchases.films")
        let purchases = Purchases(defaults: defaults)
        purchases.assumeEntitlementsRead()
        return purchases
    }

    /// The page in one look: its picture (unless `name` is nil), then the checks on the whole page; the number of findings.
    private func picture(_ name: String?, _ variant: ScreenVariant, expecting expected: [String], setup: (AppModel) -> Void = { _ in },
                         view: () -> AnyView) async throws -> Int {
        let label = name ?? "a159-d1-check-\(variant.name)"
        if let name {
            let shownModel = ScreenFixture.model()
            setup(shownModel)
            let shown = try await ScreenRendering.render(view(), variant, model: shownModel, expecting: expected)
            ScreenRendering.emit(name, shown)
            shown.close()
        }
        let tallModel = ScreenFixture.model()
        setup(tallModel)
        let tall = try await ScreenRendering.render(view(), variant, height: ScreenImageTests.pageHeight, model: tallModel, expecting: expected)
        defer { tall.close() }
        let elements = tall.elements()
        guard ScreenTree.shows(elements, expected) else {
            print("DRAFT_FAIL \(label) | did not draw: \(elements.prefix(20).map { "'\($0.label)' #\($0.identifier)" })")
            return 1
        }
        let found = ScreenChecks.findings(in: elements, screen: tall.bounds, english: false, shelves: tall.shelves(), bars: tall.bars(),
                                          fonts: ScreenRendering.lineFonts(variant),
                                          pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium))
        for finding in found {
            print("DRAFT_FAIL \(label) | \(finding)")
        }
        return found.count
    }
}

/// The small maps of `A159ScreenProbe.hardPlaces` in rows, as „Andere Orte“ shows them.
private struct LocatorSamples: View {
    let places: [(String, GeoCoordinate)]

    var body: some View {
        List {
            ForEach(places.indices, id: \.self) { index in
                HStack(spacing: Theme.Spacing.m) {
                    PlaceLocatorMap(center: places[index].1)
                    Text(verbatim: places[index].0)
                }
            }
        }
    }
}
