import Foundation
import SwiftUI
import Testing
import UIKit
import XCTest
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// The drafts of points 3 and 10 of the app review A159 (Fuchs 17.12.2026, E30-90) for Fuchs, before anything is built.
/// Point 3 (`PlacesQuestionDraft`): the question with the newest trip at the top of the start page, before and after each
/// answer. Point 10 (`DaysFilmDraft`): the film of a trip at one place by its days, at moments of its time. On the iPhone
/// 18 Pro (the Mac proof's role `pro`, sizes read from the simulator) and at the iPhone SE's 375 × 667, light, dark, at
/// the largest text and with „Kontrast erhöhen“, as `DraftScreenProbe`; the pictures at 2x (critique K7 of point 3).
///
/// A probe, not a gate: it prints what the checks find (`DRAFT_FAIL`) and fails nothing. Pictures only in the German
/// pass (`PREVIEW_JPEG a159-…`); the English words of point 3 come by the view's locale. Both suites in one Mac proof of
/// mode film (`only_testing` AlbumistTests/DraftA159Probe, AlbumistTests/DraftA159FilmProbe): its marks keep every
/// picture. Only in the Mac proof (`FilmProofGate`); it goes with the drafts.
@Suite("Draft of A159 point 3", .serialized)
@MainActor
struct DraftA159Probe {
    /// The third version after the blind critiques (d2/kritik-p3.md, d2/kritik-p3-v2.md): the first glance at the start
    /// page in its real height on the iPhone 18 Pro and the SE, the card on its own for the round trip (light, dark, SE,
    /// „Kontrast erhöhen“ light and dark, the largest text as a whole, English), a city trip, a long round trip without a
    /// cover photo, and every state after an answer: looking with two towns found, without a network, found (the round
    /// trip light, the long one dark, English), after „Ohne Städte“ at the top of the start page, after „Doch ohne Städte“.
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
        let tuscanyEnglish = await PlacesQuestionDraft.prepare(Self.tuscany(english: true), english: true)
        let copenhagen = await PlacesQuestionDraft.prepare(Self.copenhagen())
        let andalusia = await PlacesQuestionDraft.prepare(Self.andalusia())
        for example in [tuscany, tuscanyEnglish, copenhagen, andalusia] {
            print("DRAFT_NOTE a159 p3 \(example.places.count) places: offline name '\(example.name)', \(example.regionRings.count) rings, "
                  + "\(example.outlines.count) countries")
        }
        // The first glance: the card at the top of the start page, over the newest trip (the fixture's city trip, named as
        // without towns), in the real height of both iPhones (critique M2); after „Ohne Städte“ its note in the same place.
        PlacesQuestionDraft.shown = copenhagen
        let offlineName = "\(copenhagen.name) 2025"
        let pages: [(String, PlacesQuestionDraft.Stage, ScreenVariant)] = [
            ("start", .question, Self.variant("pro-light", host)), ("start", .question, Self.variant("se-light", host)),
            ("ohne-staedte-start", .declined, Self.variant("pro-light", host)),
        ]
        for (name, stage, variant) in pages {
            PlacesQuestionDraft.stage = stage
            findings += try await picture("a159-p3c-\(name)-\(variant.name)", variant, offline: true,
                                          adjust: { Self.rename("København 2025", to: offlineName, in: $0) }) {
                AnyView(ScreenTabs(selected: 0) { OverviewView() })
            }
        }
        PlacesQuestionDraft.shown = nil
        PlacesQuestionDraft.stage = .question
        let looks = [Self.variant("pro-light", host), Self.variant("pro-dark", host, dark: true), Self.variant("se-light", host),
                     Self.variant("se-contrast", host, contrast: true), Self.variant("pro-contrast-dark", host, dark: true, contrast: true),
                     Self.variant("pro-xxxl", host, largest: true)]
        for variant in looks {
            findings += try await picture("a159-p3c-frage-toskana-\(variant.name)", variant,
                                          pictureHeight: variant.name.hasSuffix("xxxl") ? 2_700 : nil) {
                AnyView(Self.cardPage(tuscany, .question))
            }
        }
        for (name, example) in [("stadt", copenhagen), ("rundreise", andalusia)] {
            findings += try await picture("a159-p3c-frage-\(name)-de-pro-light", Self.variant("pro-light", host)) {
                AnyView(Self.cardPage(example, .question))
            }
        }
        let english = Self.variant("pro-light", host, english: true)
        let stages: [(String, PlacesQuestionDraft.Example, PlacesQuestionDraft.Stage, ScreenVariant)] = [
            ("frage-toskana", tuscanyEnglish, .question, english),
            ("sucht", tuscany, .searching, Self.variant("pro-light", host)),
            ("ohne-netz", tuscany, .waitingForNetwork, Self.variant("pro-light", host)),
            ("fertig", tuscany, .found, Self.variant("pro-light", host)),
            ("fertig-rundreise", andalusia, .found, Self.variant("pro-dark", host, dark: true)),
            ("fertig", tuscanyEnglish, .found, english),
            ("doch-ohne", tuscany, .stopped, Self.variant("pro-light", host)),
        ]
        for (name, example, stage, variant) in stages {
            findings += try await picture("a159-p3c-\(name)-\(variant.name)", variant) { AnyView(Self.cardPage(example, stage)) }
        }
        print("DRAFT_SUMMARY a159 point 3 v3: \(findings) findings")
    }

    /// The card is drawn: its answer „Mit Städten“, its way back while it looks, its film once found, or its note.
    static let cardShown = ["placesQuestion.online", "placesQuestion.back", "placesQuestion.film", "placesQuestion.note"]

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
    static func tuscany(english: Bool = false) -> PlacesQuestionDraft.Example {
        let places = [(43.77, 11.25), (43.47, 11.04), (43.32, 11.33), (43.06, 11.49)]
        return PlacesQuestionDraft.Example(cover: FilmProofTests.photo(named: "san-quirico-zypressen"), name: english ? "Tuscany" : "Toskana",
                                           when: english ? "May 2026" : "Mai 2026",
                                           places: places.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) },
                                           towns: [english ? "Florence" : "Florenz", "San Gimignano", "Siena", "Montalcino"])
    }

    /// A city trip at the fixture's newest trip's place, with a free photo.
    static func copenhagen() -> PlacesQuestionDraft.Example {
        PlacesQuestionDraft.Example(cover: FilmProofTests.photo(named: "kopenhagen"), name: "Hovedstaden", when: "August 2025",
                                    places: [GeoCoordinate(latitude: 55.6761, longitude: 12.5683)], towns: ["Kopenhagen"])
    }

    /// A long round trip, without a cover photo.
    static func andalusia() -> PlacesQuestionDraft.Example {
        let places = [(37.389, -5.984), (37.888, -4.779), (37.177, -3.599), (36.758, -3.874), (36.721, -4.421), (36.746, -5.161),
                      (36.527, -6.288), (36.686, -6.137)]
        return PlacesQuestionDraft.Example(cover: nil, name: "Andalusien", when: "April 2026",
                                           places: places.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) },
                                           towns: ["Sevilla", "Córdoba", "Granada", "Nerja", "Málaga", "Ronda", "Cádiz", "Jerez"])
    }

    /// A look at the simulator's own size (the iPhone 18 Pro) or the iPhone SE's (names starting with „se“).
    static func variant(_ name: String, _ host: (size: CGSize, insets: UIEdgeInsets), dark: Bool = false, largest: Bool = false,
                        contrast: Bool = false, english: Bool = false) -> ScreenVariant {
        let small = name.hasPrefix("se")
        return ScreenVariant(name: "\(english ? "en" : "de")-\(name)", width: small ? 375 : host.size.width,
                             height: small ? 667 : host.size.height, top: small ? 20 : host.insets.top, bottom: small ? 0 : host.insets.bottom,
                             dark: dark, largest: largest, english: english, increaseContrast: contrast)
    }

    /// The page in one look: its picture at 2x (unless `name` is nil; the iPhone SE's by `smallPhonePicture`), then the
    /// checks on the whole page and its buttons' height; the number of findings.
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
            if variant.width < 390, pictureHeight == nil {
                try await smallPhonePicture(name, view(), variant, model: model(), expecting: expected)
            } else {
                let shown = try await ScreenRendering.render(view(), variant, height: pictureHeight, model: model(), expecting: expected)
                AtlasRenderingTests.emit(name, shown.image(scale: 2).jpegData(compressionQuality: 0.6))
                shown.close()
            }
        }
        let tall = try await ScreenRendering.render(view(), variant, height: ScreenImageTests.pageHeight, model: model(), expecting: expected)
        defer { tall.close() }
        let elements = tall.elements()
        guard ScreenTree.shows(elements, expected) else {
            print("DRAFT_FAIL \(label) | did not draw: \(elements.prefix(20).map { "'\($0.label)' #\($0.identifier)" })")
            return 1
        }
        if label.contains("frage-toskana-de-pro-light") || label.contains("frage-toskana-en-pro-light") {
            print("DRAFT_TREE \(label): \(elements.prefix(40).map { "\($0.kind.rawValue) '\($0.label.prefix(40))' #\($0.identifier)" })")
        }
        var found = ScreenChecks.findings(in: elements, screen: tall.bounds, english: variant.english, shelves: tall.shelves(), bars: tall.bars(),
                                          fonts: ScreenRendering.lineFonts(variant),
                                          pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium)).map { "\($0)" }
        // Every button of the card a full tap target (critique M5).
        for element in elements where element.kind == .button && element.identifier.hasPrefix("placesQuestion.")
            && element.frame.height < 43.5 {
            found.append("button #\(element.identifier) only \(Int(element.frame.height.rounded())) pt high")
        }
        for finding in found {
            print("DRAFT_FAIL \(label) | \(finding)")
        }
        return found.count
    }

    /// The page as the iPhone SE shows it, at 2x: its window inside the iPhone 18 Pro's safe area, so that the scene gives
    /// it no inset of its own, and the SE's 20 pt at the top as the controller's own (the scene gives a window at the top
    /// the 18 Pro's 62 pt whatever `ScreenWindow` reads back; critique M8 of point 10). The window's safe area is printed.
    private func smallPhonePicture(_ name: String, _ view: AnyView, _ variant: ScreenVariant, model: AppModel,
                                   expecting expected: [String]) async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let root = view
            .environment(model)
            .environment(Purchases.shared)
            .environment(\.locale, variant.locale)
            .environment(\.dynamicTypeSize, variant.typeSize)
        let controller = UIHostingController(rootView: root)
        controller.traitOverrides.preferredContentSizeCategory = variant.sizeCategory
        controller.traitOverrides.accessibilityContrast = variant.increaseContrast ? .high : .normal
        controller.overrideUserInterfaceStyle = variant.dark ? .dark : .light
        controller.additionalSafeAreaInsets = UIEdgeInsets(top: variant.top, left: 0, bottom: variant.bottom, right: 0)
        let window = UIWindow(windowScene: scene)
        let screen = scene.coordinateSpace.bounds
        window.frame = CGRect(x: 0, y: max(0, ((screen.height - variant.height) / 2).rounded()), width: variant.width, height: variant.height)
        window.overrideUserInterfaceStyle = variant.dark ? .dark : .light
        window.rootViewController = controller
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        for _ in 0..<30 {
            window.layoutIfNeeded()
            if ScreenTree.shows(ScreenTree.elements(in: window), expected) { break }
            try? await Task.sleep(for: .milliseconds(200))
        }
        try? await Task.sleep(for: .milliseconds(1_500))
        window.layoutIfNeeded()
        let insets = controller.view.safeAreaInsets
        print("DRAFT_NOTE \(name): SE window at y \(Int(window.frame.minY)), safe area \(Int(insets.top)) top, \(Int(insets.bottom)) bottom")
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = true
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { context in
            if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) {
                window.layer.render(in: context.cgContext)
            }
        }
        AtlasRenderingTests.emit(name, image.jpegData(compressionQuality: 0.6))
    }
}

/// Point 10 of `DraftA159Probe` in its own suite, third version after the blind critique of the second
/// (d2/kritik-p10-v2.md): the film by days at moments of its time for three trips (`DaysFilmDraft.lisbon`, `.valDOrcia()`,
/// `.weekend`), the same 14 days named without towns, stays of 30 and 60 days; the rules on 1 to 120 days (`DRAFT_NOTE`),
/// the screen checks on every picture (`DRAFT_FAIL`), one VoiceOver element for the film and none on the closing page,
/// buttons at most 60 pt, and the words' contrast measured on the picture without them (`DRAFT_CONTRAST`). The iPhone
/// SE's pictures lay the film out by its own safe area (20 pt at the top; the window drawn on the iPhone 18 Pro took 62).
/// Run in the Mac proof's mode film together with `FilmProofTests.testTageFilm` (the recording): there its marks keep
/// every picture (the log keeps 400 lines).
@Suite("Draft of A159 point 10", .serialized)
@MainActor
struct DraftA159FilmProbe {
    @Test(.enabled(if: FilmProofGate.isOn))
    func filmByDays() async throws {
        guard ScreenVariant.runLanguage == "de" else { return }
        let host = DraftScreenProbe.hostSize()
        _ = await AtlasOutlines.shared.load(from: nil)
        let originals = Self.images()
        print("DRAFT_PHOTOS a159 film v3: \(originals.count) of \(DaysFilmDraft.photoNames.count), countries \(AtlasOutlines.shared.countries.count)")
        for line in DaysFilmDraft.rulesTable() { print("DRAFT_NOTE a159 p10 \(line)") }
        let lisbon = DaysFilmDraft.lisbon, long = DaysFilmDraft.valDOrcia(), weekend = DaysFilmDraft.weekend
        let withoutTowns = DaysFilmDraft.valDOrcia(town: "Toskana")
        let month = DaysFilmDraft.longStay(days: 30), twoMonths = DaysFilmDraft.longStay(days: 60)
        for (name, film) in [("lisbon", lisbon), ("valdorcia", long), ("weekend", weekend), ("long30", month), ("long60", twoMonths)] {
            print("DRAFT_NOTE a159 p10 plan \(name): \(String(format: "%.1f", film.end)) s, level \(film.level), shots "
                  + film.shots.map { "\($0.kind)@\(String(format: "%.1f", $0.start))d\($0.day)\($0.opensDay ? "+" : "")" }.joined(separator: " "))
        }
        let pro = DraftA159Probe.variant("pro", host, dark: true), se = DraftA159Probe.variant("se", host, dark: true)
        let seLargest = DraftA159Probe.variant("se-xxxl", host, dark: true, largest: true)
        let seContrast = DraftA159Probe.variant("se-kontrast", host, dark: true, contrast: true)
        let proLargest = DraftA159Probe.variant("pro-xxxl", host, dark: true, largest: true)
        // The photos made once per screen, as the film makes them (`DaysFilmPhotos`: cut to the screen's shape).
        let proPhotos = await DaysFilmPhotos.prepare(originals, screen: host.size, scale: 2)
        let sePhotos = await DaysFilmPhotos.prepare(originals, screen: CGSize(width: 375, height: 667), scale: 2)
        // The moments (seconds of each film's clock, from the plans above).
        let frames: [(name: String, film: DaysFilmDraft, time: Double, calm: Bool, looks: [ScreenVariant])] = [
            ("lissabon-1-vorspann", lisbon, 3.0, false, [pro, se]),
            ("lissabon-2-wo", lisbon, 6.2, false, [pro]),
            ("lissabon-3-paar", lisbon, 9.6, false, [pro]),
            ("lissabon-4-kapitel", lisbon, 12.6, false, [pro, seLargest]),
            ("lissabon-5-quer", lisbon, 15.5, false, [pro]),
            ("lissabon-6-hochkant", lisbon, 18.5, false, [pro, se, seLargest]),
            ("lissabon-7-finale", lisbon, lisbon.finale + 1.3, false, [pro]),
            ("lissabon-8-ende", lisbon, lisbon.end + 2, false, [pro, se, seLargest, proLargest]),
            ("lissabon-ruhig-3-paar", lisbon, 9.6, true, [pro]),
            ("lissabon-ruhig-4-kapitel", lisbon, 12.6, true, [pro]),
            ("pienza-1-vorspann-hell", long, 3.0, false, [pro, seContrast, seLargest]),
            ("pienza-2-hoehepunkt", long, 16.5, false, [pro]),
            ("pienza-3-streiflicht", long, 24.0, false, [pro]),
            ("pienza-4-kapitel-paar", long, 26.6, false, [pro]),
            ("pienza-5-finale", long, long.finale + 1.5, false, [pro]),
            ("pienza-6-ende", long, long.end + 2, false, [pro, se]),
            ("ohne-staedte-1-vorspann", withoutTowns, 3.0, false, [pro]),
            ("wochenende-ende", weekend, weekend.end + 2, false, [pro]),
            ("lang-30-tage-streiflicht", month, 28.0, false, [se]),
            ("lang-60-tage-kapitel", twoMonths, 48.0, false, [se]),
            ("lang-60-tage-ende", twoMonths, twoMonths.end + 2, false, [se, pro]),
        ]
        var findings = 0, pictures = 0
        for frame in frames {
            for variant in frame.looks {
                let small = variant.name.hasPrefix("de-se")
                findings += try await picture("a159-p10c-\(frame.name)-\(variant.name)", frame.film, at: frame.time, calm: frame.calm,
                                              variant, images: small ? sePhotos : proPhotos,
                                              insets: small ? EdgeInsets(top: 20, leading: 0, bottom: 0, trailing: 0) : nil)
                pictures += 1
            }
        }
        print("DRAFT_SUMMARY a159 point 10 v3: \(pictures) pictures, \(findings) findings")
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
                         images: DaysFilmPhotos, insets: EdgeInsets?) async throws -> Int {
        let shown = try await ScreenRendering.render(DaysFilmDraftView(film: film, time: time, images: images, calm: calm, insetsOverride: insets),
                                                     variant, model: ScreenFixture.model(), expecting: ["daysFilm.close"])
        AtlasRenderingTests.emit(name, shown.image(scale: 2).jpegData(compressionQuality: 0.6))
        let elements = shown.elements()
        let bounds = shown.bounds
        shown.close()
        var count = 0
        for finding in ScreenChecks.findings(in: elements, screen: bounds, english: false, fonts: ScreenRendering.lineFonts(variant),
                                             pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium)) {
            print("DRAFT_FAIL \(name) | \(finding)")
            count += 1
        }
        if name.hasSuffix("-pro") && (name.contains("lissabon-8-ende") || name.contains("lissabon-3-paar")) {
            print("DRAFT_TREE \(name): \(elements.prefix(20).map { "\($0.kind.rawValue) '\($0.label.prefix(50))' #\($0.identifier)" })")
        }
        // One element for the film while it plays, none once the closing page stands (critique v2 M1).
        let stages = elements.filter { $0.identifier == "daysFilm.stage" }.count
        if stages != (time >= film.end - 0.5 ? 0 : 1) {
            print("DRAFT_FAIL \(name) | \(stages) film elements for VoiceOver")
            count += 1
        }
        // The round buttons at most 60 pt (critique v2 M3), under the safe area's top.
        if let close = elements.first(where: { $0.identifier == "daysFilm.close" })?.frame {
            print("DRAFT_NOTE \(name) close button \(Int(close.width.rounded())) pt at y \(Int(close.minY.rounded()))")
            if close.width > 61 {
                print("DRAFT_FAIL \(name) | the close button is \(Int(close.width.rounded())) pt wide")
                count += 1
            }
        }
        // The words' ground: the same moment without them, its brightest twentieth under each block of words.
        var blocks = elements.filter { ["daysFilm.title", "daysFilm.end"].contains($0.identifier) }.map { ($0.identifier, $0.frame) }
        // The chapter's ground only while its words stand (critique v2 K6: a moment after it was measured too).
        if film.shots[film.current(at: time)].opensDay, time < film.finale, (calm ? film.chapterGlow(at: time) : film.lift(at: time)) > 0.6 {
            blocks.append(("chapter", CGRect(x: 20, y: bounds.height * 0.46 - 60, width: bounds.width - 40, height: 160)))
        }
        guard !blocks.isEmpty else { return count }
        let bare = try await ScreenRendering.render(DaysFilmDraftView(film: film, time: time, images: images, hidesWords: true, calm: calm,
                                                                      insetsOverride: insets),
                                                    variant, model: ScreenFixture.model(), expecting: ["daysFilm.close"])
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

/// The recording of point 10's third version (Mac proof, mode film, role pro): the three trips' films one after the
/// other at the proof's pace, each between two slates, with the film's clock at the top edge (`retime.py` sets it back
/// to the film's own pace). The photos are made once before the first film, as the film makes them (the second
/// version blurred whole photos at every frame, and the recording lost frames). Only in the Mac proof (`FilmProofGate`).
extension FilmProofTests {
    func testTageFilm() async throws {
        try FilmProofGate.require()
        _ = await AtlasOutlines.shared.load(from: nil)
        let originals = DraftA159FilmProbe.images()
        XCTAssertEqual(originals.count, DaysFilmDraft.photoNames.count, "The photos next to the film probes could not be read")
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let images = await DaysFilmPhotos.prepare(originals, screen: scene.coordinateSpace.bounds.size, scale: scene.screen.scale)
        FilmPlayer.proofSpeed = Self.slowly
        defer { FilmPlayer.proofSpeed = 1 }
        for (film, label) in [(DaysFilmDraft.lisbon, "tage-lissabon"), (DaysFilmDraft.valDOrcia(), "tage-pienza-14"),
                              (DaysFilmDraft.weekend, "tage-wochenende")] {
            try await playDays(film, images: images, label: label)
        }
    }

    private func playDays(_ film: DaysFilmDraft, images: DaysFilmPhotos, label: String) async throws {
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
