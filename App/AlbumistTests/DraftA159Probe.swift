import Foundation
import SwiftUI
import Testing
import UIKit
import XCTest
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
    /// The second version after the blind critique (d2/kritik-p3.md): the card on its own for the round trip (light,
    /// dark, iPhone SE, largest text, and the contrast checks without pictures), a city trip, a long round trip without a
    /// cover photo, the card after „Mit Städten“ while it looks and once found, and its place on the start page.
    @Test(.enabled(if: FilmProofGate.isOn))
    func placesAtTheFirstTrip() async throws {
        guard ScreenVariant.runLanguage == "de" else { return }
        defer {
            PlacesQuestionDraft.shown = nil
            PlacesQuestionDraft.stage = .question
        }
        let host = DraftScreenProbe.hostSize()
        var findings = 0
        let tuscany = await PlacesQuestionDraft.prepare(Self.tuscany())
        let copenhagen = await PlacesQuestionDraft.prepare(Self.copenhagen())
        let andalusia = await PlacesQuestionDraft.prepare(Self.andalusia())
        for example in [tuscany, copenhagen, andalusia] {
            print("DRAFT_NOTE a159 p3 \(example.placesText): offline name '\(example.name)', \(example.regionRings.count) rings, "
                  + "\(example.outlines.count) countries")
        }
        let looks = [Self.variant("pro-light", host), Self.variant("pro-dark", host, dark: true), Self.variant("se-light", host),
                     Self.variant("pro-xxxl", host, largest: true)]
        for variant in looks {
            findings += try await picture("a159-p3b-frage-toskana-\(variant.name)", variant) { AnyView(Self.cardPage(tuscany, .question)) }
        }
        for (name, example) in [("stadt", copenhagen), ("rundreise", andalusia)] {
            findings += try await picture("a159-p3b-frage-\(name)-de-pro-light", Self.variant("pro-light", host)) {
                AnyView(Self.cardPage(example, .question))
            }
        }
        for variant in [Self.variant("pro-contrast-dark", host, dark: true, contrast: true), Self.variant("se-contrast", host, contrast: true)] {
            findings += try await picture(nil, variant) { AnyView(Self.cardPage(tuscany, .question)) }
        }
        findings += try await picture("a159-p3b-sucht-de-pro-light", Self.variant("pro-light", host)) { AnyView(Self.cardPage(tuscany, .searching)) }
        findings += try await picture("a159-p3b-fertig-de-pro-light", Self.variant("pro-light", host)) { AnyView(Self.cardPage(tuscany, .found)) }
        // Its place: under the newest trip of the start page (the fixture's city trip, named as without towns).
        PlacesQuestionDraft.shown = copenhagen
        let offlineName = "\(copenhagen.name) 2025"
        findings += try await picture("a159-p3b-start-de-pro-light", Self.variant("pro-light", host), offline: true, pictureHeight: 1_500,
                                      adjust: { Self.rename("København 2025", to: offlineName, in: $0) }) {
            AnyView(ScreenTabs(selected: 0) { OverviewView() })
        }
        print("DRAFT_SUMMARY a159 point 3: \(findings) findings")
    }

    /// The card is drawn: its answer „Mit Städten“, its way back while it looks, or its film once found.
    static let cardShown = ["placesQuestion.online", "placesQuestion.back", "placesQuestion.film"]

    /// The card on the start page's ground, as the top of a page.
    static func cardPage(_ example: PlacesQuestionDraft.Example, _ stage: PlacesQuestionDraft.Stage) -> some View {
        NavigationRoot {
            ScrollView {
                PlacesQuestionDraftCard(example: example, stage: stage)
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.vertical, Theme.Spacing.m)
            }
            .background(Theme.background)
        }
    }

    /// A trip of the fixture under the name it has without towns (the fixture's names are towns).
    static func rename(_ title: String, to name: String, in model: AppModel) {
        guard var snapshot = model.snapshot else { return }
        snapshot.proposals = snapshot.proposals.map { proposal in
            var proposal = proposal
            if proposal.title == title { proposal.title = name }
            return proposal
        }
        model.snapshot = snapshot
    }

    /// A week in Tuscany: its places (Florenz, San Gimignano, Siena, Montalcino) in its order. Test data with a free
    /// photo (`FilmProof/FOTOS.md`), not a real trip.
    static func tuscany() -> PlacesQuestionDraft.Example {
        let places = [(43.77, 11.25), (43.47, 11.04), (43.32, 11.33), (43.06, 11.49)]
        return PlacesQuestionDraft.Example(cover: FilmProofTests.photo(named: "san-quirico-zypressen"), name: "Toskana", when: "Mai 2026",
                                           places: places.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }, placesText: "4 Orte",
                                           towns: ["Florenz", "San Gimignano", "Siena", "Montalcino"])
    }

    /// A city trip at the fixture's newest trip's place, with a free photo.
    static func copenhagen() -> PlacesQuestionDraft.Example {
        PlacesQuestionDraft.Example(cover: FilmProofTests.photo(named: "kopenhagen"), name: "Hovedstaden", when: "August 2025",
                                    places: [GeoCoordinate(latitude: 55.6761, longitude: 12.5683)], placesText: "1 Ort", towns: ["Kopenhagen"])
    }

    /// A long round trip, without a cover photo.
    static func andalusia() -> PlacesQuestionDraft.Example {
        let places = [(37.389, -5.984), (37.888, -4.779), (37.177, -3.599), (36.758, -3.874), (36.721, -4.421), (36.746, -5.161),
                      (36.527, -6.288), (36.686, -6.137)]
        return PlacesQuestionDraft.Example(cover: nil, name: "Andalusien", when: "April 2026",
                                           places: places.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }, placesText: "8 Orte",
                                           towns: ["Sevilla", "Córdoba", "Granada", "Nerja", "Málaga", "Ronda", "Cádiz", "Jerez"])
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
    private func picture(_ name: String?, _ variant: ScreenVariant, expecting expected: [String] = DraftA159Probe.cardShown, offline: Bool = false,
                         pictureHeight: CGFloat? = nil, adjust: ((AppModel) -> Void)? = nil, view: () -> AnyView) async throws -> Int {
        func model() -> AppModel {
            let model = ScreenFixture.model()
            if offline { model.settings.privacy.allowOnlineGeocoding = false }
            adjust?(model)
            return model
        }
        let label = name ?? "a159-check-\(variant.name)"
        if let name {
            let shownModel = model()
            let shown = try await ScreenRendering.render(view(), variant, height: pictureHeight, model: shownModel, expecting: expected)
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
        if name?.contains("frage-toskana-de-pro-light") == true {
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

/// Point 10 of `DraftA159Probe` in its own suite, second version after the blind critique (d2/kritik-p10.md): the film
/// by days at moments of its time for three trips (`DaysFilmDraft.lisbon`, `.valDOrcia`, `.weekend`), the rules on 1 to
/// 30 days (`DRAFT_NOTE`), the screen checks on every picture (`DRAFT_FAIL`) and the words' contrast measured on the
/// picture without them (`DRAFT_CONTRAST`). Run in the Mac proof's mode film together with `FilmProofTests.testTageFilm`
/// (the recording): there its marks keep every picture (the log keeps 400 lines).
@Suite("Draft of A159 point 10", .serialized)
@MainActor
struct DraftA159FilmProbe {
    @Test(.enabled(if: FilmProofGate.isOn))
    func filmByDays() async throws {
        guard ScreenVariant.runLanguage == "de" else { return }
        let host = DraftScreenProbe.hostSize()
        _ = await AtlasOutlines.shared.load(from: nil)
        let images = Self.images()
        print("DRAFT_PHOTOS a159 film v2: \(images.count) of \(DaysFilmDraft.photoNames.count), countries \(AtlasOutlines.shared.countries.count)")
        for line in DaysFilmDraft.rulesTable() { print("DRAFT_NOTE a159 p10 \(line)") }
        let lisbon = DaysFilmDraft.lisbon, long = DaysFilmDraft.valDOrcia, weekend = DaysFilmDraft.weekend
        for (name, film) in [("lisbon", lisbon), ("valdorcia", long), ("weekend", weekend)] {
            print("DRAFT_NOTE a159 p10 plan \(name): \(String(format: "%.1f", film.end)) s, level \(film.level), shots "
                  + film.shots.map { "\($0.kind)@\(String(format: "%.1f", $0.start))d\($0.day)\($0.opensDay ? "+" : "")" }.joined(separator: " "))
        }
        let pro = DraftA159Probe.variant("pro", host, dark: true), se = DraftA159Probe.variant("se", host, dark: true)
        let seLargest = DraftA159Probe.variant("se-xxxl", host, dark: true, largest: true)
        let seContrast = DraftA159Probe.variant("se-kontrast", host, dark: true, contrast: true)
        // The moments (seconds of each film's clock, from the plans above).
        let frames: [(name: String, film: DaysFilmDraft, time: Double, calm: Bool, looks: [ScreenVariant])] = [
            ("lissabon-1-vorspann", lisbon, 3.0, false, [pro, se]),
            ("lissabon-2-wo", lisbon, 6.2, false, [pro]),
            ("lissabon-3-paar", lisbon, 9.6, false, [pro]),
            ("lissabon-4-kapitel", lisbon, 12.6, false, [pro]),
            ("lissabon-5-quer", lisbon, 15.5, false, [pro]),
            ("lissabon-6-hochkant", lisbon, 18.5, false, [pro, se, seLargest]),
            ("lissabon-7-finale", lisbon, lisbon.finale + 1.3, false, [pro]),
            ("lissabon-8-ende", lisbon, lisbon.end + 2, false, [pro, se, seLargest]),
            ("lissabon-ruhig-3-paar", lisbon, 9.6, true, [pro]),
            ("lissabon-ruhig-4-kapitel", lisbon, 12.6, true, [pro]),
            ("pienza-1-vorspann-hell", long, 3.0, false, [pro, seContrast]),
            ("pienza-2-hoehepunkt", long, 16.5, false, [pro]),
            ("pienza-3-streiflicht", long, 20.6, false, [pro]),
            ("pienza-4-kapitel-paar", long, 22.8, false, [pro]),
            ("pienza-5-finale", long, long.finale + 1.5, false, [pro]),
            ("pienza-6-ende", long, long.end + 2, false, [pro, se]),
            ("wochenende-ende", weekend, weekend.end + 2, false, [pro]),
        ]
        var findings = 0, pictures = 0
        for frame in frames {
            for variant in frame.looks {
                findings += try await picture("a159-p10b-\(frame.name)-\(variant.name)", frame.film, at: frame.time, calm: frame.calm,
                                              variant, images: images)
                pictures += 1
            }
        }
        print("DRAFT_SUMMARY a159 point 10 v2: \(pictures) pictures, \(findings) findings")
    }

    static func images() -> [String: UIImage] {
        var images: [String: UIImage] = [:]
        for name in DaysFilmDraft.photoNames {
            images[name] = FilmProofTests.photo(named: name)
        }
        return images
    }

    /// One moment's picture, its screen checks and the contrast of its words against the same moment without them.
    private func picture(_ name: String, _ film: DaysFilmDraft, at time: Double, calm: Bool, _ variant: ScreenVariant,
                         images: [String: UIImage]) async throws -> Int {
        let shown = try await ScreenRendering.render(DaysFilmDraftView(film: film, time: time, images: images, calm: calm), variant,
                                                     model: ScreenFixture.model(), expecting: ["daysFilm.stage"])
        ScreenRendering.emit(name, shown)
        let elements = shown.elements()
        let bounds = shown.bounds
        shown.close()
        var count = 0
        for finding in ScreenChecks.findings(in: elements, screen: bounds, english: false, fonts: ScreenRendering.lineFonts(variant),
                                             pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium)) {
            print("DRAFT_FAIL \(name) | \(finding)")
            count += 1
        }
        if name.hasSuffix("-pro") && name.contains("lissabon-8-ende") {
            print("DRAFT_TREE \(name): \(elements.prefix(20).map { "\($0.kind.rawValue) '\($0.label.prefix(50))' #\($0.identifier)" })")
        }
        // The words' ground: the same moment without them, its brightest twentieth under each block of words.
        var blocks = elements.filter { ["daysFilm.title", "daysFilm.end"].contains($0.identifier) }.map { ($0.identifier, $0.frame) }
        if film.shots[film.current(at: time)].opensDay, time < film.finale {
            blocks.append(("chapter", CGRect(x: 20, y: bounds.height * 0.46 - 60, width: bounds.width - 40, height: 160)))
        }
        guard !blocks.isEmpty else { return count }
        let bare = try await ScreenRendering.render(DaysFilmDraftView(film: film, time: time, images: images, hidesWords: true, calm: calm),
                                                    variant, model: ScreenFixture.model(), expecting: ["daysFilm.stage"])
        let picture = bare.image()
        bare.close()
        for (block, frame) in blocks {
            guard let ground = Self.brightGround(picture, in: frame) else { continue }
            let warm = Self.ratio(0.662, ground), white = Self.ratio(0.903, ground)
            print("DRAFT_CONTRAST \(name) \(block): ground \(String(format: "%.3f", ground)), warm \(String(format: "%.1f", warm)):1, "
                  + "warm white \(String(format: "%.1f", white)):1")
            if warm < 4.5 {
                print("DRAFT_FAIL \(name) | the small warm line under 4.5:1 on its ground (\(block), \(String(format: "%.1f", warm)):1)")
                count += 1
            }
        }
        return count
    }

    /// The brightest twentieth of the pixels under `rect` (points), as relative luminance (WCAG).
    static func brightGround(_ image: UIImage, in rect: CGRect) -> Double? {
        guard let whole = image.cgImage else { return nil }
        let scale = image.scale
        let box = CGRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale).integral
            .intersection(CGRect(x: 0, y: 0, width: whole.width, height: whole.height))
        guard box.width >= 1, box.height >= 1, let part = whole.cropping(to: box) else { return nil }
        let width = part.width, height = part.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }
            context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var lights: [Double] = []
        lights.reserveCapacity(width * height)
        for index in stride(from: 0, to: pixels.count, by: 4) {
            lights.append(luminance(pixels[index], pixels[index + 1], pixels[index + 2]))
        }
        lights.sort()
        return lights[min(lights.count - 1, Int(Double(lights.count) * 0.95))]
    }

    static func luminance(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Double {
        func linear(_ value: UInt8) -> Double {
            let share = Double(value) / 255
            return share <= 0.04045 ? share / 12.92 : pow((share + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    static func ratio(_ text: Double, _ ground: Double) -> Double {
        (max(text, ground) + 0.05) / (min(text, ground) + 0.05)
    }
}

/// The recording of point 10's second version (Mac proof, mode film, role pro): the three trips' films one after the
/// other at the proof's pace, each between two slates, with the film's clock at the top edge (`retime.py` sets it back
/// to the film's own pace). Only in the Mac proof (`FilmProofGate`).
extension FilmProofTests {
    func testTageFilm() async throws {
        try FilmProofGate.require()
        _ = await AtlasOutlines.shared.load(from: nil)
        let images = DraftA159FilmProbe.images()
        XCTAssertEqual(images.count, DaysFilmDraft.photoNames.count, "The photos next to the film probes could not be read")
        FilmPlayer.proofSpeed = Self.slowly
        defer { FilmPlayer.proofSpeed = 1 }
        for (film, label) in [(DaysFilmDraft.lisbon, "tage-lissabon"), (DaysFilmDraft.valDOrcia, "tage-pienza-14"),
                              (DaysFilmDraft.weekend, "tage-wochenende")] {
            try await playDays(film, images: images, label: label)
        }
    }

    private func playDays(_ film: DaysFilmDraft, images: [String: UIImage], label: String) async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "start \(label)")))
        window.makeKeyAndVisible()
        Self.mark("slate start \(label)")
        try await Task.sleep(for: .seconds(1.5))
        var latest = -Double.infinity
        let strip = FilmClockStrip()
        let view = DaysFilmPlayer(film: film, images: images, onFrame: { time in
            strip.show(time)
            latest = time
        })
        window.rootViewController = UIHostingController(rootView: view)
        window.addSubview(strip)
        window.bringSubviewToFront(strip)
        Self.mark("film start \(label) language=\(Locale.current.identifier) clock=true speed=\(FilmPlayer.proofSpeed) type=system")
        Self.mark("FILM_DAYS \(label) end=\(film.end) finale=\(film.finale) shots=\(film.shots.count)")
        let started = Date()
        while Date().timeIntervalSince(started) < 200 / Self.slowly, latest < film.end + 3 {
            try await Task.sleep(for: .seconds(1))
        }
        Self.mark("film end \(label)")
        strip.removeFromSuperview()
        window.rootViewController = UIHostingController(rootView: AnyView(FilmProofSlate(label: "end \(label)")))
        try await Task.sleep(for: .seconds(1.5))
        Self.mark("slate end \(label)")
        window.isHidden = true
    }
}
