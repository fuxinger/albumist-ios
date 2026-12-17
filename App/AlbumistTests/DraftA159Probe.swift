import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// The drafts of points 3 and 10 of the app review A159 (Fuchs 17.12.2026, E30-90) for Fuchs, before anything is built.
/// Point 3 (`PlacesQuestionDraft`): the access page without the question, and the question with the first trip at the
/// top of the start page, before and after „Mit Städten“. Point 10 (`DaysFilmDraft`): the film of a trip at one place by
/// its days, at moments of its time. On the iPhone 18 Pro (the Mac proof's role `pro`, sizes read from the simulator)
/// and at the iPhone SE's 375 × 667, light, dark and at the largest text, as `DraftScreenProbe`.
///
/// A probe, not a gate: it prints what the checks find (`DRAFT_FAIL`) and fails nothing. Pictures only in the German
/// pass (`PREVIEW_JPEG a159-…`): the drafts' words are German only. One test per point, each its own Mac proof
/// (`only_testing` AlbumistTests/DraftA159Probe, AlbumistTests/DraftA159FilmProbe): the proof keeps 400 lines of its log, and
/// a photo takes about 20 of them. Only in the Mac proof (`FilmProofGate`); it goes with the drafts.
@Suite("Draft of A159 point 3", .serialized)
@MainActor
struct DraftA159Probe {
    @Test(.enabled(if: FilmProofGate.isOn))
    func placesAtTheFirstTrip() async throws {
        guard ScreenVariant.runLanguage == "de" else { return }
        defer {
            PlacesQuestionDraft.shown = nil
            PlacesQuestionDraft.working = false
        }
        let host = DraftScreenProbe.hostSize()
        var findings = 0
        for variant in [Self.variant("pro-light", host), Self.variant("se-light", host), Self.variant("pro-xxxl", host, largest: true)] {
            findings += try await picture("a159-p3-zugriff-\(variant.name)", variant, expecting: ["Zugriff auf deine Fotos"]) {
                AnyView(OnboardingView(path: [.access], placesLater: true))
            }
        }
        PlacesQuestionDraft.shown = Self.tuscany()
        let card = [Self.variant("pro-light", host), Self.variant("pro-dark", host, dark: true), Self.variant("se-light", host),
                    Self.variant("pro-xxxl", host, largest: true), Self.variant("se-dark-xxxl", host, dark: true, largest: true)]
        for variant in card {
            findings += try await picture("a159-p3-frage-\(variant.name)", variant, expecting: Self.cardShown, offline: true) {
                AnyView(ScreenTabs(selected: 0) { OverviewView() })
            }
        }
        for variant in [Self.variant("pro-contrast-dark", host, dark: true, contrast: true), Self.variant("se-contrast", host, contrast: true)] {
            findings += try await picture(nil, variant, expecting: Self.cardShown, offline: true) {
                AnyView(ScreenTabs(selected: 0) { OverviewView() })
            }
        }
        PlacesQuestionDraft.working = true
        findings += try await picture("a159-p3-sucht-de-pro-light", Self.variant("pro-light", host), expecting: Self.cardShown,
                                      offline: true) {
            AnyView(ScreenTabs(selected: 0) { OverviewView() })
        }
        print("DRAFT_SUMMARY a159 point 3: \(findings) findings")
    }

    /// The card is drawn: its answer „Mit Städten“, or after it the search for the towns (`ScreenTree.shows`: any of them).
    static let cardShown = ["placesQuestion.online", "Städte werden gesucht"]

    /// The trip of the question: a week in Tuscany, by its region as the iPhone names it without Apple's map service, its
    /// places (Florenz, San Gimignano, Siena, Montalcino) as points of its route. Test data with a free photo
    /// (`FilmProof/FOTOS.md`), not a real trip.
    static func tuscany() -> PlacesQuestionDraft.Example {
        let places = [(43.77, 11.25), (43.47, 11.04), (43.32, 11.33), (43.06, 11.49)]
        let route = places.map { CGPoint(x: ($0.1 - 11.04) / 0.45, y: (43.77 - $0.0) / 0.71) }
        return PlacesQuestionDraft.Example(cover: FilmProofTests.photo(named: "san-quirico-zypressen"), region: "Toskana",
                                           when: "Mai 2024", route: route)
    }

    /// A look at the simulator's own size (the iPhone 18 Pro) or the iPhone SE's (names starting with „se“).
    static func variant(_ name: String, _ host: (size: CGSize, insets: UIEdgeInsets), dark: Bool = false, largest: Bool = false,
                        contrast: Bool = false) -> ScreenVariant {
        let small = name.hasPrefix("se")
        return ScreenVariant(name: "de-\(name)", width: small ? 375 : host.size.width, height: small ? 667 : host.size.height,
                             top: small ? 20 : host.insets.top, bottom: small ? 0 : host.insets.bottom, dark: dark, largest: largest,
                             english: false, increaseContrast: contrast)
    }

    /// The page in one look: its picture (unless `name` is nil), then the checks on the whole page; the number of findings.
    private func picture(_ name: String?, _ variant: ScreenVariant, expecting expected: [String], offline: Bool = false,
                         view: () -> AnyView) async throws -> Int {
        func model() -> AppModel {
            let model = ScreenFixture.model()
            if offline { model.settings.privacy.allowOnlineGeocoding = false }
            return model
        }
        let label = name ?? "a159-check-\(variant.name)"
        if let name {
            let shownModel = model()
            let shown = try await ScreenRendering.render(view(), variant, model: shownModel, expecting: expected)
            ScreenRendering.emit(name, shown)
            shown.close()
        }
        let tallModel = model()
        let tall = try await ScreenRendering.render(view(), variant, height: ScreenImageTests.pageHeight, model: tallModel, expecting: expected)
        defer { tall.close() }
        let elements = tall.elements()
        guard ScreenTree.shows(elements, expected) else {
            print("DRAFT_FAIL \(label) | did not draw: \(elements.prefix(20).map { "'\($0.label)' #\($0.identifier)" })")
            return 1
        }
        if name?.contains("frage-de-pro-light") == true {
            print("DRAFT_TREE \(label): \(elements.prefix(40).map { "\($0.kind.rawValue) '\($0.label.prefix(40))' #\($0.identifier)" })")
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

/// Point 10 of `DraftA159Probe` in its own suite: a Mac proof of its own (`only_testing` AlbumistTests/DraftA159FilmProbe).
@Suite("Draft of A159 point 10", .serialized)
@MainActor
struct DraftA159FilmProbe {
    @Test(.enabled(if: FilmProofGate.isOn))
    func filmByDays() async throws {
        guard ScreenVariant.runLanguage == "de" else { return }
        let host = DraftScreenProbe.hostSize()
        var images: [Int: UIImage] = [:]
        for (number, name) in FilmProofTests.lisbonPhotos.enumerated() {
            images[number] = FilmProofTests.photo(named: name)
        }
        print("DRAFT_PHOTOS a159 film: \(images.count) of \(FilmProofTests.lisbonPhotos.count)")
        let film = DaysFilmDraft.lisbon
        // The moments: the opening, day 1's chapter, a time of day, the last day's chapter, the closing page.
        let moments: [(String, Double)] = [("1-anfang", 2.2), ("2-tag1", 5.2), ("3-mittags", 12.8), ("4-tag4", 20.0),
                                           ("5-ende", film.end + 3)]
        let looks: [(ScreenVariant, [String])] = [
            (DraftA159Probe.variant("pro", host, dark: true), moments.map { $0.0 }),
            (DraftA159Probe.variant("se", host, dark: true), ["1-anfang", "2-tag1", "5-ende"]),
            (DraftA159Probe.variant("pro-xxxl", host, dark: true, largest: true), ["2-tag1", "5-ende"]),
        ]
        for (variant, names) in looks {
            for (name, time) in moments where names.contains(name) {
                let model = ScreenFixture.model()
                let shown = try await ScreenRendering.render(DaysFilmDraftView(film: film, time: time, images: images), variant, model: model,
                                                             expecting: [])
                ScreenRendering.emit("a159-p10-film-\(name)-\(variant.name)", shown)
                shown.close()
            }
        }
        print("DRAFT_SUMMARY a159 point 10: \(looks.reduce(0) { $0 + $1.1.count }) pictures")
    }
}
