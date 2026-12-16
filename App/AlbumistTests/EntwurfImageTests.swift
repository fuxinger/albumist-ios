import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// Draft E1 and E2 of the design initiative A144, version 2 (16.12.2026, probe branch `claude/mac-proof-entwurf-e1e2` only,
/// never on main): the start page "Reisen" in the draft's order, a trip's page that plays first, the film's start and its
/// end with the album, drawn at the size of the simulator the run is on (the iPhone 18 Pro with `role=pro`, the iPhone SE
/// with `role=small`), read from the simulator, never from memory (CLAUDE.md, „Zielgeräte und iOS“). The photos are drawn
/// here (`picture`), never real ones. One trip goes through every picture, Roma 2024 of the fixture, with one line of facts
/// (critique 1, M6). Each picture as `PREVIEW_JPEG entwurf-…`, each measure as `SCREEN_FACT`; nothing here fails the run
/// (a red English pass would skip the German one), the measures say "ok" or "NOT OK".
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

    static var english: Bool { ScreenVariant.runLanguage == "en" }
    static var language: String { english ? "en" : "de" }
    /// The large iPhone (role pro): the states of the free films and the purchase are drawn there (critique 1, M7).
    static var large: Bool { device().size.width > 390 }

    /// Light, dark and the largest text size, in the run's language, at the device's size; in the German pass on the small
    /// iPhone also Increase Contrast, light and dark (critique 1, M10).
    static func variants() -> [ScreenVariant] {
        let device = device()
        let width = Int(device.size.width)
        func make(_ look: String, dark: Bool = false, largest: Bool = false, contrast: Bool = false) -> ScreenVariant {
            ScreenVariant(name: "\(Self.language)-\(look)-\(width)", width: device.size.width, height: device.size.height, top: device.top,
                          bottom: device.bottom, dark: dark, largest: largest, english: Self.english, increaseContrast: contrast)
        }
        var all = [make("light"), make("dark", dark: true), make("light-xxxl", largest: true)]
        if !Self.english && !Self.large {
            all += [make("light-contrast", contrast: true), make("dark-contrast", dark: true, contrast: true)]
        }
        return all
    }

    // MARK: The one trip and its facts

    /// Roma 2024, the trip of every picture (critique 1, M6).
    static let tripID = AlbumistID("screen-fixture-trip-0")
    /// København 2025, the newest trip: the big trip once the three free films are played (`FilmGate.mayOffer`).
    static let newestID = AlbumistID("screen-fixture-trip-2")

    /// The one line of a trip's facts (critique 1, M6): its time (the month, with the year only where the name does not say
    /// it, K2), then days, places and photos; what is missing falls away. A number and its word never part (K3). The
    /// fixture's trips are at one town each.
    static func facts(_ proposal: AlbumProposal, title: String) -> (when: String, rest: String) {
        let calendar = Calendar.current
        var rest: [String] = []
        var when = ""
        if let range = proposal.dateRange {
            let end = range.end.addingTimeInterval(-1) > range.start ? range.end.addingTimeInterval(-1) : range.start
            let year = calendar.component(.year, from: range.start)
            when = title.contains(String(year)) ? range.start.formatted(.dateTime.month(.wide))
                : range.start.formatted(.dateTime.month(.wide).year())
            let days = (calendar.dateComponents([.day], from: calendar.startOfDay(for: range.start), to: calendar.startOfDay(for: end)).day ?? 0) + 1
            rest.append(String(localized: "\(days) Tage"))
        }
        let places = 1
        rest.append(String(localized: "\(places) \(places.formatted()) Orte"))
        let photos = proposal.assetIDs.count
        rest.append(String(localized: "\(photos) \(photos.formatted()) Fotos"))
        return (when, Counted.join(rest.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }))
    }

    static func line(_ proposal: AlbumProposal, title: String) -> String {
        let parts = facts(proposal, title: title)
        return Counted.join([parts.when, parts.rest].filter { !$0.isEmpty })
    }

    /// The film's numbers of the same trip: as many days, places and photos as its line says.
    static func filmFacts(_ proposal: AlbumProposal) -> FilmFacts {
        var days = 1
        if let range = proposal.dateRange {
            let calendar = Calendar.current
            let end = range.end.addingTimeInterval(-1) > range.start ? range.end.addingTimeInterval(-1) : range.start
            days = (calendar.dateComponents([.day], from: calendar.startOfDay(for: range.start), to: calendar.startOfDay(for: end)).day ?? 0) + 1
        }
        return FilmFacts(days: days, places: 1, photos: proposal.assetIDs.count)
    }

    static func filmTrip(_ proposal: AlbumProposal) -> FilmTrip {
        FilmTrip(id: proposal.id, assets: proposal.assetIDs.sorted { $0.rawValue < $1.rawValue })
    }

    // MARK: E2, the start page

    /// The start page in the draft's order (D-16, D-17, version 2): the gear stays (S1), the big trip first with "Film
    /// abspielen" in the film's letters (M9), the other trips newest first without the big one (M2, K7), "Deine Welt", then
    /// one block "Alben in Fotos". At the device's size (the first look) and as one tall page (the order).
    @Test func startPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in Self.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await Self.warmUp()
        let device = Self.device()
        Self.say("SCREEN_FACT entwurf device '\(device.name)' \(Int(device.size.width))x\(Int(device.size.height)) top \(Int(device.top)) "
                 + "bottom \(Int(device.bottom))")
        for variant in Self.variants() {
            let model = ScreenFixture.model()
            let purchases = try Self.purchases(filmsUsed: 0)
            let view = ScreenTabs(selected: 0) { Self.draftStartPage(model, heroID: Self.tripID, reason: .mostFavorites) }.environment(purchases)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["startPage.hero.play"])
            Self.emit("entwurf-start-\(variant.name)", shown)
            Self.measureStart(shown, "entwurf-start \(variant.name)", voiceOver: variant.name.hasPrefix("de-light-") && !variant.largest
                              && !variant.increaseContrast)
            shown.close()
            guard !variant.largest, !variant.dark, !variant.increaseContrast else { continue }
            // The whole page, for its order.
            let tall = try await ScreenRendering.render(view, variant, height: 2_600, model: model, expecting: ["startPage.hero.play"])
            let bottom = (tall.elements().map(\.frame.maxY).filter { $0 < 2_500 }.max() ?? 1_600) + Theme.Spacing.xl
            Self.emit("entwurf-start-page-\(variant.name)", tall, to: bottom)
            tall.close()
        }
    }

    /// "Film abspielen", the free films' line and the gear against the tab bar when the page opens (D-16, M3, S1); the
    /// order VoiceOver reads (M10).
    static func measureStart(_ shown: RenderedScreen, _ name: String, voiceOver: Bool) {
        let elements = shown.elements()
        let play = elements.first { $0.identifier == "startPage.hero.play" }
        let line = elements.first { $0.identifier == "startPage.hero.freeFilms" }
        let gear = elements.first { $0.identifier == "overview.settings" }
        let barTop = shown.tabBar()?.minY ?? shown.bounds.height
        let playOK = (play?.frame.maxY ?? .infinity) <= barTop
        let lineOK = (line?.frame.maxY ?? .infinity) <= barTop
        let playText = "play maxY \(Int(play?.frame.maxY ?? -1)) " + (playOK ? "ok" : "NOT OK")
        let lineText = "free line maxY \(Int(line?.frame.maxY ?? -1)) " + (lineOK ? "ok" : "NOT OK")
        var gearText = "NOT FOUND"
        if let gear { gearText = "'\(gear.label)' at \(Int(gear.frame.minX)),\(Int(gear.frame.minY))" }
        say("SCREEN_FACT \(name): \(playText), \(lineText), tab bar minY \(Int(barTop)), gear \(gearText)")
        if voiceOver { sayOrder(elements, name) }
    }

    /// The order VoiceOver reads the screen in (the accessibility tree from the top), one line (critique 1, M10).
    static func sayOrder(_ elements: [ScreenChecks.Element], _ name: String) {
        let read = elements.filter { !$0.label.isEmpty }.map { "'\(String($0.label.prefix(60)))'" }
        say("SCREEN_FACT voiceover \(name): " + read.joined(separator: " > "))
    }

    /// The draft's start page from the app's own parts (version 2): the gear as today (S1), the big trip with the film's
    /// letters and one line of facts (M6, M9), the other trips newest first (M2, K7), "Deine Welt", the albums' block.
    static func draftStartPage(_ model: AppModel, heroID: AlbumistID, reason: TravelHero.Reason) -> some View {
        let trips = model.proposals.filter { $0.kind.area == .trips }
        let hero = trips.first { $0.id == heroID }
        let filmTrips = FilmTrips(trips.map { filmTrip($0) })
        let shelf = trips.filter { $0.id != heroID }.sorted { ($0.dateRange?.start ?? .distantPast) > ($1.dateRange?.start ?? .distantPast) }
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                if let hero {
                    let text = model.proposalCard(for: hero)
                    let parts = facts(hero, title: text.title)
                    TravelHeroCard(hero: TravelHero(trip: hero.id, reason: reason), proposal: hero, title: text.title, line: parts.rest,
                                   when: parts.when, covers: model.proposalCoverIDs(for: hero), hidesPreview: false, plays: true,
                                   free: FreeFilm(trip: filmTrip(hero), trips: filmTrips), onOpen: {}, onPlay: {})
                        .padding(.horizontal, Theme.Spacing.l)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    StartSectionHeader(title: Text("Deine Reisen"), showsAll: true)
                        .padding(.horizontal, Theme.Spacing.l)
                    CardShelf(share: 0.72) {
                        ForEach(shelf) { proposal in
                            tripCard(proposal, model: model, free: FreeFilm(trip: filmTrip(proposal), trips: filmTrips))
                        }
                    }
                }
                StartWorldTile(onOpen: {})
                    .padding(.horizontal, Theme.Spacing.l)
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    StartSectionHeader(title: Text("Alben in Fotos"))
                    StarterSetCard(set: Array(shelf.prefix(3))) {}
                }
                .padding(.horizontal, Theme.Spacing.l)
            }
            .padding(.top, Theme.Spacing.s)
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(Theme.background)
        .navigationTitle("Reisen")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            // S1: the one way to the settings stays where it is today (`OverviewView`).
            ToolbarItem(placement: .topBarTrailing) {
                Button {} label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Einstellungen")
                .accessibilityIdentifier("overview.settings")
            }
        }
    }

    /// A trip on the shelf as the draft has it: its photo with "▶", its name and its one line, no button.
    static func tripCard(_ proposal: AlbumProposal, model: AppModel, free: FreeFilm?) -> some View {
        let text = model.proposalCard(for: proposal)
        return StartProposalCard(proposal: proposal, text: text, covers: model.proposalCoverIDs(for: proposal), made: false, working: false,
                                 waits: false, style: .compact, onOpen: {}, onAction: {}, showsAction: false,
                                 subtitleLine: line(proposal, title: text.title), aspect: 4.0 / 3.0,
                                 accessory: AnyView(TripPlayButton(title: text.title, free: free) {}))
    }

    // MARK: E1, the trip's page, the film's start and end

    /// A trip's page that plays first (D-1, version 2): name and facts first, the film on its photo too (M1), the album's
    /// state as a calm line by its button, both buttons on one line or one above the other (M8), the bar as the system has
    /// it over a photo that starts under it (M4).
    @Test func tripPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in Self.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await Self.warmUp()
        for variant in Self.variants() {
            let model = ScreenFixture.model()
            guard let proposal = model.proposals.first(where: { $0.id == Self.tripID }) else {
                Self.say("SCREEN_FACT entwurf-trip \(variant.name): NOT OK, the fixture has no Roma 2024")
                continue
            }
            let title = model.proposalCard(for: proposal).title
            let play = PlayTrip(action: { _ in }, lines: [proposal.id: Self.line(proposal, title: title)])
            let view = ScreenTabs(selected: 0) { ProposalDetailView(proposal: proposal) }
                .environment(\.playTrip, play)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["proposal.play"])
            Self.emit("entwurf-trip-\(variant.name)", shown)
            let elements = shown.elements()
            let playButton = elements.first { $0.identifier == "proposal.play" }
            let album = elements.first { $0.identifier == "proposal.create" }
            let state = elements.first { $0.identifier == "proposal.albumState" }
            func at(_ element: ScreenChecks.Element?) -> String {
                guard let element else { return "NOT FOUND" }
                let frame = element.frame
                return "'\(element.label)' \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))"
            }
            let inView = [playButton, album].allSatisfy { ($0?.frame.maxY ?? .infinity) <= shown.bounds.height }
            Self.say("SCREEN_FACT entwurf-trip \(variant.name): play \(at(playButton)), album \(at(album)), state \(at(state)), "
                     + "both in view \(inView ? "ok" : "NOT OK")")
            if variant.name.hasPrefix("de-light-") && !variant.largest && !variant.increaseContrast {
                Self.sayOrder(elements, "entwurf-trip \(variant.name)")
            }
            shown.close()
        }
    }

    /// The film's title card (its start, as it stands with "Bewegung reduzieren": the numbers at once) and its end with the
    /// album as the next step (A97, D-5), for the same trip with the same numbers (M6), over its own photo; in the German
    /// pass on the large iPhone also the end once the album is made ("Album ansehen", M5).
    @Test func filmStartAndEnd() async throws {
        await Self.warmUp()
        let device = Self.device()
        let variant = ScreenVariant(name: "\(Self.language)-\(Int(device.size.width))", width: device.size.width, height: device.size.height,
                                    top: device.top, bottom: device.bottom, english: Self.english)
        let model = ScreenFixture.model()
        guard let proposal = model.proposals.first(where: { $0.id == Self.tripID }) else {
            Self.say("SCREEN_FACT entwurf-film \(variant.name): NOT OK, the fixture has no Roma 2024")
            return
        }
        let title = model.proposalCard(for: proposal).title
        let facts = Self.filmFacts(proposal)
        let when = Self.facts(proposal, title: title).when
        let request = FilmRequest(title: title, when: when, facts: facts, stops: [], home: nil, captions: [], given: [])
        let cover = model.proposalCoverIDs(for: proposal).first ?? AssetID("entwurf-film-end")
        let photo = Self.picture(cover, CGSize(width: device.size.width * 2, height: device.size.height * 2))
        let backdrop = Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill()
            } else {
                Color(white: 0.85)
            }
        }
        func end(_ word: LocalizedStringKey) -> AnyView {
            AnyView(FilmEndCard(title: title, when: when, facts: facts, buttons: 1, album: true, onClose: {}, onAgain: {}, onAlbum: {},
                                albumWord: word)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { backdrop.ignoresSafeArea() })
        }
        var cards: [(String, AnyView, String)] = [
            ("entwurf-film-start", AnyView(FilmTitleCard(request: request, player: nil, numbersAtOnce: true).background(FilmStyle.cover)),
             "worldmap.film.title"),
            ("entwurf-film-end", end("Album anlegen"), "worldmap.film.album"),
        ]
        if !Self.english && Self.large {
            cards.append(("entwurf-film-end-angelegt", end("Album ansehen"), "worldmap.film.album"))
        }
        for (name, view, expected) in cards {
            let shown = try await ScreenRendering.render(view, variant, model: AppModel(), expecting: [expected])
            Self.emit("\(name)-\(variant.name)", shown)
            let found = shown.elements().first { $0.identifier == expected }
            var top = "NOT FOUND"
            if let found { top = "\(Int(found.frame.minY))" }
            Self.say("SCREEN_FACT \(name) \(variant.name): \(expected) at y \(top) '\(found?.label ?? "-")'")
            shown.close()
        }
    }

    // MARK: The free films and the purchase (critique 1, M7; E30-21, E30-28)

    /// In the German pass on the large iPhone: the start page with one free film left, the start page once the three free
    /// films are played (the newest trip is the big one, "Film abspielen" and "▶" with the lock), and the purchase sheet
    /// a locked film opens.
    @Test func freeFilmsAndPurchase() async throws {
        guard !Self.english, Self.large else { return }
        ThumbnailCache.designPictures = { id, pixels in Self.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await Self.warmUp()
        let device = Self.device()
        let variant = ScreenVariant(name: "de-light-\(Int(device.size.width))", width: device.size.width, height: device.size.height,
                                    top: device.top, bottom: device.bottom)
        let states: [(String, Int, AlbumistID, TravelHero.Reason)] = [
            ("entwurf-zustand-einfilm", 2, Self.tripID, .mostFavorites),
            ("entwurf-zustand-gesperrt", 3, Self.newestID, .newest),
        ]
        for (name, used, heroID, reason) in states {
            let model = ScreenFixture.model()
            let purchases = try Self.purchases(filmsUsed: used)
            let view = ScreenTabs(selected: 0) { Self.draftStartPage(model, heroID: heroID, reason: reason) }.environment(purchases)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["startPage.hero.play"])
            Self.emit("\(name)-\(variant.name)", shown, quality: 0.45)
            let elements = shown.elements()
            let play = elements.first { $0.identifier == "startPage.hero.play" }
            let line = elements.first { $0.identifier == "startPage.hero.freeFilms" }
            Self.say("SCREEN_FACT \(name) \(variant.name): play '\(play?.label ?? "NOT FOUND")', line '\(line?.label ?? "NOT FOUND")'")
            shown.close()
        }
        let model = ScreenFixture.model()
        let played = try Self.purchases(filmsUsed: 3)
        let sheet = UnlockSheet(reason: .film).environment(played)
        let shown = try await ScreenRendering.render(sheet, variant, model: model, expecting: ["unlock.restore"])
        Self.emit("entwurf-zustand-kauf-\(variant.name)", shown, quality: 0.45)
        Self.say("SCREEN_FACT entwurf-zustand-kauf \(variant.name): \(shown.elements().count) elements")
        shown.close()
    }

    // MARK: Helpers

    /// The first picture of a run came cut in version 1: the simulator's own lines (`objc[…]: Class … is implemented in
    /// both …` once the accessibility library loads) went into the middle of its chunks. One screen drawn and a second's
    /// wait before the first picture lets them come out first.
    static var warmedUp = false

    static func warmUp() async {
        guard !warmedUp else { return }
        warmedUp = true
        let device = device()
        let variant = ScreenVariant(name: "warm-up", width: device.size.width, height: device.size.height, top: device.top, bottom: device.bottom)
        if let shown = try? await ScreenRendering.render(Text(verbatim: "Albumist"), variant, model: AppModel()) {
            shown.close()
        }
        try? await Task.sleep(for: .seconds(1))
        say("SCREEN_FACT entwurf warm-up done")
    }

    /// One whole line on the standard output with one write, after whatever `print` still holds (version 2): in version 1
    /// the simulator's messages went into the middle of `print`'s buffered lines, and the reader rejected the picture
    /// `entwurf-start-en-light-…` on both iPhones ("ambiguous or invalid chunks": its chunks 1 and 11 were cut by
    /// `objc[…]: Class … is implemented in both` and `[availability] Failed to get or decode unavailable reasons`).
    static func say(_ line: String) {
        fflush(nil)
        try? FileHandle.standardOutput.write(contentsOf: Data((line + "\n").utf8))
    }

    /// A picture as numbered `PREVIEW_JPEG` lines of 4,000 characters (as `AtlasRenderingTests.emit`), each written whole.
    static func emit(_ name: String, _ data: Data?) {
        guard let data else {
            say("PREVIEW_SKIPPED \(name): JPEG encoding failed")
            return
        }
        let text = data.base64EncodedString()
        let size = 4_000
        let total = (text.count + size - 1) / size
        var index = 0
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            say("PREVIEW_JPEG \(name) \(index + 1)/\(total) \(text[start..<end])")
            start = end
            index += 1
        }
    }

    static func emit(_ name: String, _ shown: RenderedScreen, quality: CGFloat = 0.5) {
        emit(name, shown.image().jpegData(compressionQuality: quality))
    }

    /// The part of a tall page down to `bottom`.
    static func emit(_ name: String, _ shown: RenderedScreen, to bottom: CGFloat) {
        let lower = min(shown.bounds.height, max(bottom, 1))
        let part = shown.image().cgImage?.cropping(to: CGRect(x: 0, y: 0, width: shown.bounds.width, height: lower))
        emit(name, part.map { UIImage(cgImage: $0) }?.jpegData(compressionQuality: 0.5))
    }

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
}
