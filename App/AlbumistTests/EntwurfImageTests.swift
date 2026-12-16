import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// Draft E1 and E2 of the design initiative A144 (16.12.2026, probe branch `claude/mac-proof-entwurf-e1e2` only, never on
/// main): the start page "Reisen" in the draft's order, a trip's page that plays first, the film's start and its end with
/// the album, drawn at the size of the simulator the run is on (the iPhone 18 Pro with `role=pro`, the iPhone SE with
/// `role=small`), read from the simulator, never from memory (CLAUDE.md, „Zielgeräte und iOS“). The photos are drawn here
/// (`picture`), never real ones. Each picture as `PREVIEW_JPEG entwurf-…`; the measuring point of D-16 as `SCREEN_FACT`:
/// "Film abspielen" and the free films' line above the tab bar when the page opens.
@Suite("Draft E1 E2", .serialized)
@MainActor
struct EntwurfImageTests {
    // MARK: The device and the variants

    /// The simulator's screen and safe area.
    static func device() -> (size: CGSize, top: CGFloat, bottom: CGFloat, name: String) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let size = scene?.screen.bounds.size ?? CGSize(width: 375, height: 667)
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        let insets = window?.safeAreaInsets ?? .zero
        return (size, insets.top, insets.bottom, UIDevice.current.name)
    }

    /// Light, dark and the largest text size, in the run's language, at the device's size.
    static func variants() -> [ScreenVariant] {
        let device = device()
        let english = ScreenVariant.runLanguage == "en"
        let language = english ? "en" : "de"
        let width = Int(device.size.width)
        func make(_ look: String, dark: Bool = false, largest: Bool = false) -> ScreenVariant {
            ScreenVariant(name: "\(language)-\(look)-\(width)", width: device.size.width, height: device.size.height, top: device.top,
                          bottom: device.bottom, dark: dark, largest: largest, english: english)
        }
        return [make("light"), make("dark", dark: true), make("light-xxxl", largest: true)]
    }

    // MARK: E2, the start page

    /// The start page in the draft's order (D-16, D-17): the big trip first with "Film abspielen", the trips, "Deine Welt"
    /// as a band, then one block "Alben in Fotos". At the device's size (the first look) and as one tall page (the order).
    @Test func startPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in Self.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        let device = Self.device()
        let screen = "\(Int(device.size.width))x\(Int(device.size.height)) top \(Int(device.top)) bottom \(Int(device.bottom))"
        print("SCREEN_FACT entwurf device '\(device.name)' \(screen)")
        for variant in Self.variants() {
            let model = ScreenFixture.model()
            let purchases = try Self.purchases(filmsUsed: 0)
            let view = ScreenTabs(selected: 0) { Self.draftStartPage(model, english: variant.english) }.environment(purchases)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["startPage.hero.play"])
            ScreenRendering.emit("entwurf-start-\(variant.name)", shown)
            let elements = shown.elements()
            let play = elements.first { $0.identifier == "startPage.hero.play" }
            let line = elements.first { $0.identifier == "startPage.hero.freeFilms" }
            let bar = shown.tabBar()
            let barTop = bar?.minY ?? variant.height
            let fact = "play maxY \(Int(play?.frame.maxY ?? -1)), free line maxY \(Int(line?.frame.maxY ?? -1)), tab bar minY \(Int(barTop))"
            print("SCREEN_FACT entwurf-start \(variant.name): \(fact)")
            if !variant.largest {
                #expect((play?.frame.maxY ?? .infinity) <= barTop, "entwurf-start \(variant.name): Film abspielen under the tab bar: \(fact)")
                #expect((line?.frame.maxY ?? .infinity) <= barTop, "entwurf-start \(variant.name): the free films' line under the tab bar: \(fact)")
            }
            shown.close()
            guard !variant.largest, !variant.dark else { continue }
            // The whole page, for its order.
            let tall = try await ScreenRendering.render(view, variant, height: 2_600, model: model, expecting: ["startPage.hero.play"])
            let bottom = (tall.elements().map(\.frame.maxY).filter { $0 < 2_500 }.max() ?? 1_600) + Theme.Spacing.xl
            Self.emit("entwurf-start-page-\(variant.name)", tall, to: bottom)
            tall.close()
        }
    }

    /// The draft's start page from the app's own parts: the order of `StartPage.make` on this branch (hero, shelf, world),
    /// the trips without "Anlegen" (`StartProposalCard.showsAction`), and the albums' block under them.
    static func draftStartPage(_ model: AppModel, english: Bool) -> some View {
        let trips = model.proposals.filter { $0.kind.area == .trips }
        let hero = trips.first
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                if let hero {
                    let text = model.proposalCard(for: hero)
                    let trip = FilmTrip(id: hero.id, assets: ScreenFixture.photoIDs(trip: 0))
                    TravelHeroCard(hero: TravelHero(trip: hero.id, reason: .mostFavorites), proposal: hero, title: text.title,
                                   line: TravelText.line(title: text.title, range: hero.dateRange, photos: hero.assetIDs.count),
                                   covers: model.proposalCoverIDs(for: hero), hidesPreview: false, plays: true,
                                   free: FreeFilm(trip: trip, trips: FilmTrips([trip])), onOpen: {}, onPlay: {})
                        .padding(.horizontal, Theme.Spacing.l)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    StartSectionHeader(title: Text("Deine Reisen"), showsAll: true)
                        .padding(.horizontal, Theme.Spacing.l)
                    CardShelf(share: 0.72) {
                        ForEach(trips) { proposal in
                            tripCard(proposal, model: model)
                        }
                    }
                }
                StartWorldTile(onOpen: {})
                    .padding(.horizontal, Theme.Spacing.l)
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    StartSectionHeader(title: Text("Alben in Fotos"))
                    StarterSetCard(set: Array(model.proposals.prefix(3))) {}
                }
                .padding(.horizontal, Theme.Spacing.l)
            }
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.background)
        .navigationTitle("Reisen")
        .navigationBarTitleDisplayMode(.large)
    }

    /// A trip on the shelf as the draft has it: its photo with "▶", its name and its line, no button.
    static func tripCard(_ proposal: AlbumProposal, model: AppModel) -> some View {
        let text = model.proposalCard(for: proposal)
        let line = TravelText.line(title: text.title, range: proposal.dateRange, photos: proposal.assetIDs.count)
        return StartProposalCard(proposal: proposal, text: text, covers: model.proposalCoverIDs(for: proposal), made: false, working: false,
                                 waits: false, style: .compact, onOpen: {}, onAction: {}, showsAction: false, subtitleLine: line,
                                 aspect: 4.0 / 3.0, accessory: AnyView(TripPlayButton(title: text.title, free: nil) {}))
    }

    // MARK: E1, the trip's page, the film's start and end

    /// A trip's page that plays first (D-1): "Abspielen" filled, "Album anlegen" calm beside it.
    @Test func tripPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in Self.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        for variant in Self.variants() {
            let model = ScreenFixture.model()
            let proposal = try #require(model.proposals.first, "the fixture has no suggestion")
            let view = ScreenTabs(selected: 0) { ProposalDetailView(proposal: proposal) }
                .environment(\.playTrip, PlayTrip { _ in })
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["proposal.play"])
            ScreenRendering.emit("entwurf-trip-\(variant.name)", shown)
            let elements = shown.elements()
            let play = elements.first { $0.identifier == "proposal.play" }
            let album = elements.first { $0.identifier == "proposal.create" }
            let fact = "play \(String(describing: play?.frame)) '\(play?.label ?? "-")', album \(String(describing: album?.frame)) '\(album?.label ?? "-")'"
            print("SCREEN_FACT entwurf-trip \(variant.name): \(fact)")
            #expect(play != nil, "entwurf-trip \(variant.name): no Abspielen")
            #expect(album != nil, "entwurf-trip \(variant.name): no album button")
            shown.close()
        }
    }

    /// The film's title card (its start) and its end with the album as the next step (A97, D-5), over a made-up photo.
    @Test func filmStartAndEnd() async throws {
        let device = Self.device()
        let english = ScreenVariant.runLanguage == "en"
        let variant = ScreenVariant(name: "\(english ? "en" : "de")-\(Int(device.size.width))", width: device.size.width, height: device.size.height,
                                    top: device.top, bottom: device.bottom, english: english)
        let facts = FilmFacts(days: 12, places: 9, photos: 1_284, highest: 2_518)
        let title = english ? "Dolomites and Lake Garda" : "Dolomiten und Gardasee"
        let when = english ? "July 2025" : "Juli 2025"
        let request = FilmRequest(title: title, when: when, facts: facts, stops: [], home: nil, captions: [], given: [])
        let photo = Self.picture(AssetID("entwurf-film-end"), CGSize(width: device.size.width * 2, height: device.size.height * 2))
        let backdrop = Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Color(white: 0.85)
            }
        }
        let cards: [(String, AnyView, String)] = [
            ("entwurf-film-start", AnyView(FilmTitleCard(request: request, player: nil, numbersAtOnce: true).background(FilmStyle.cover)),
             "worldmap.film.title"),
            ("entwurf-film-end", AnyView(FilmEndCard(title: title, when: when, facts: facts, buttons: 1, album: true, onClose: {}, onAgain: {},
                                                     onAlbum: {}, albumWord: "Album anlegen")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { backdrop.ignoresSafeArea() }),
             "worldmap.film.album"),
        ]
        for (name, view, expected) in cards {
            let shown = try await ScreenRendering.render(view, variant, model: AppModel(), expecting: [expected])
            ScreenRendering.emit("\(name)-\(variant.name)", shown)
            let found = shown.elements().first { $0.identifier == expected }
            print("SCREEN_FACT \(name) \(variant.name): \(expected) \(String(describing: found?.frame)) '\(found?.label ?? "-")'")
            #expect(found != nil, "\(name) \(variant.name): \(expected) not read back")
            shown.close()
        }
    }

    // MARK: Helpers

    /// Made-up photos: a sky, a sun and hills over water, in colours of their own per photo; drawn, never a real photo.
    static func picture(_ id: AssetID, _ pixels: CGSize) -> UIImage? {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in id.rawValue.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        let size = CGSize(width: min(max(pixels.width, 8), 2_400), height: min(max(pixels.height, 8), 2_400))
        let palettes: [(UIColor, UIColor, UIColor, UIColor)] = [
            (UIColor(red: 0.29, green: 0.52, blue: 0.82, alpha: 1), UIColor(red: 0.98, green: 0.78, blue: 0.56, alpha: 1),
             UIColor(red: 0.36, green: 0.45, blue: 0.33, alpha: 1), UIColor(red: 0.16, green: 0.33, blue: 0.47, alpha: 1)),
            (UIColor(red: 0.47, green: 0.71, blue: 0.90, alpha: 1), UIColor(red: 0.90, green: 0.93, blue: 0.96, alpha: 1),
             UIColor(red: 0.55, green: 0.48, blue: 0.40, alpha: 1), UIColor(red: 0.12, green: 0.45, blue: 0.55, alpha: 1)),
            (UIColor(red: 0.95, green: 0.55, blue: 0.38, alpha: 1), UIColor(red: 0.99, green: 0.86, blue: 0.62, alpha: 1),
             UIColor(red: 0.42, green: 0.27, blue: 0.30, alpha: 1), UIColor(red: 0.25, green: 0.22, blue: 0.38, alpha: 1)),
            (UIColor(red: 0.62, green: 0.80, blue: 0.93, alpha: 1), UIColor(red: 0.97, green: 0.97, blue: 0.94, alpha: 1),
             UIColor(red: 0.30, green: 0.50, blue: 0.36, alpha: 1), UIColor(red: 0.20, green: 0.38, blue: 0.30, alpha: 1)),
        ]
        let palette = palettes[Int(hash % UInt64(palettes.count))]
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            if let sky = CGGradient(colorsSpace: space, colors: [palette.0.cgColor, palette.1.cgColor] as CFArray, locations: [0, 1]) {
                cg.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: size.height * 0.7), options: [.drawsAfterEndLocation])
            }
            let sunX = CGFloat((hash >> 8) % 80 + 10) / 100 * size.width
            let radius = min(size.width, size.height) * 0.07
            cg.setFillColor(UIColor(white: 1, alpha: 0.8).cgColor)
            cg.fillEllipse(in: CGRect(x: sunX - radius, y: size.height * 0.3 - radius, width: radius * 2, height: radius * 2))
            let base = size.height * (0.55 + CGFloat((hash >> 16) % 15) / 100)
            let hill = CGMutablePath()
            hill.move(to: CGPoint(x: 0, y: size.height))
            hill.addLine(to: CGPoint(x: 0, y: base))
            hill.addCurve(to: CGPoint(x: size.width, y: base - size.height * 0.06),
                          control1: CGPoint(x: size.width * 0.3, y: base - size.height * 0.22),
                          control2: CGPoint(x: size.width * 0.62, y: base + size.height * 0.08))
            hill.addLine(to: CGPoint(x: size.width, y: size.height))
            hill.closeSubpath()
            cg.setFillColor(palette.2.cgColor)
            cg.addPath(hill)
            cg.fillPath()
            cg.setFillColor(palette.3.cgColor)
            cg.fill(CGRect(x: 0, y: size.height * 0.8, width: size.width, height: size.height * 0.2))
        }
    }

    /// A purchase of its own, read and not bought: `filmsUsed` of the three free films played, all albums free (as
    /// `ScreenImageTests.purchases`).
    static func purchases(filmsUsed: Int) throws -> Purchases {
        let suite = "albumist.tests.entwurf.purchases.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(try FreeFilmLedger(startingWithUsed: filmsUsed).stored(), forKey: "purchases.films")
        let purchases = Purchases(defaults: defaults)
        purchases.assumeEntitlementsRead()
        return purchases
    }

    /// The part of a tall page down to `bottom` as `PREVIEW_JPEG` lines.
    static func emit(_ name: String, _ shown: RenderedScreen, to bottom: CGFloat) {
        let lower = min(shown.bounds.height, max(bottom, 1))
        let part = shown.image().cgImage?.cropping(to: CGRect(x: 0, y: 0, width: shown.bounds.width, height: lower))
        AtlasRenderingTests.emit(name, part.map { UIImage(cgImage: $0) }?.jpegData(compressionQuality: 0.5))
    }
}
