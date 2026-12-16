import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// Draft B of the design initiative (A151, 16.12.2026; probe branch `claude/mac-proof-entwurf-b` only, never on main): the
/// "Reisebuch", a second, completely different proposal beside draft A (`EntwurfImageTests`): the start page with the film
/// offer as a bookmark and the trips as chapters by year, each with three photos and its colour from its own photos; the
/// trip's page from top to bottom; the film's first and last card. Same fixture, same trip (Roma 2024), same drawn photos
/// (`EntwurfImageTests.picture`), same devices and variants as draft A, so both can lie side by side. Each picture as
/// `PREVIEW_JPEG entwurfB-…`, each measure as `SCREEN_FACT`; nothing here fails the run, the measures say "ok" or "NOT OK".
@Suite("Draft B", .serialized)
@MainActor
struct EntwurfBImageTests {
    typealias A = EntwurfImageTests

    // MARK: The fixture's trips as the draft shows them

    /// The tint of a drawn photo, read as the app reads a kept cover (`PhotoTints.sample`).
    static func tint(of id: AssetID?) -> PhotoTint? {
        guard let id, let image = A.picture(id, CGSize(width: 96, height: 96)), let cg = image.cgImage else { return nil }
        return PhotoTints.sample(cg)
    }

    static func trips(_ model: AppModel) -> [DraftTrip] {
        let all = model.proposals.filter { $0.kind.area == .trips }
        let filmTrips = FilmTrips(all.map { A.filmTrip($0) })
        return all.map { proposal in
            let title = model.proposalCard(for: proposal).title
            let parts = A.facts(proposal, title: title)
            var photos = Array(model.proposalCoverIDs(for: proposal).prefix(3))
            for id in proposal.assetIDs.sorted(by: { $0.rawValue < $1.rawValue }) where photos.count < 3 && !photos.contains(id) {
                photos.append(id)
            }
            let tint = tint(of: photos.first)
            return DraftTrip(id: proposal.id, title: title, when: parts.when, rest: parts.rest, line: A.line(proposal, title: title),
                             photos: photos, tint: tint, palette: TripPalette.from(tint),
                             free: FreeFilm(trip: A.filmTrip(proposal), trips: filmTrips))
        }
    }

    /// The trips by year, newest first, each year with what it holds ("2 Reisen · 7 Tage").
    static func chapters(_ model: AppModel, _ trips: [DraftTrip]) -> [DraftChapter] {
        let calendar = Calendar.current
        var starts: [AlbumistID: Date] = [:]
        var days: [AlbumistID: Int] = [:]
        for proposal in model.proposals where proposal.kind.area == .trips {
            guard let range = proposal.dateRange else { continue }
            starts[proposal.id] = range.start
            let end = range.end.addingTimeInterval(-1) > range.start ? range.end.addingTimeInterval(-1) : range.start
            days[proposal.id] = LocalTime.days(from: range.start, to: end, in: calendar.timeZone) + 1
        }
        let dated = trips.filter { starts[$0.id] != nil }.sorted { starts[$0.id]! > starts[$1.id]! }
        var years: [Int] = []
        for trip in dated {
            let year = calendar.component(.year, from: starts[trip.id]!)
            if !years.contains(year) { years.append(year) }
        }
        return years.map { year in
            let inYear = dated.filter { calendar.component(.year, from: starts[$0.id]!) == year }
            let count = inYear.count
            let total = inYear.reduce(0) { $0 + (days[$1.id] ?? 0) }
            let summary = String(localized: "\(count) Reisen") + " · " + String(localized: "\(total) Tage")
            return DraftChapter(year: year, summary: summary, trips: inYear)
        }
    }

    static func draftStartPage(_ model: AppModel, bookmarkID: AlbumistID, reason: TravelHero.Reason) -> some View {
        let trips = trips(model)
        let bookmark = trips.first { $0.id == bookmarkID }
        let reasonText: Text = switch reason {
        case .mostFavorites: Text("Deine Reise mit den meisten Lieblingsfotos")
        case .mostPhotos: Text("Deine Reise mit den meisten Fotos")
        case .newest: Text("Neueste Reise")
        }
        return EntwurfBStartPage(bookmark: bookmark, reason: reasonText, isOffer: reason.isOffer, chapters: chapters(model, trips),
                                 firstAlbums: 3, suggestions: model.proposals.count)
    }

    // MARK: The start page

    @Test func startPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        let device = A.device()
        A.say("SCREEN_FACT entwurfB device '\(device.name)' \(Int(device.size.width))x\(Int(device.size.height)) top \(Int(device.top)) "
              + "bottom \(Int(device.bottom))")
        Self.sayPalettes(ScreenFixture.model())
        for variant in A.variants() {
            let model = ScreenFixture.model()
            let purchases = try A.purchases(filmsUsed: 0)
            let view = ScreenTabs(selected: 0) { Self.draftStartPage(model, bookmarkID: A.tripID, reason: .mostFavorites) }.environment(purchases)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["entwurfB.bookmark.play"])
            A.emit("entwurfB-start-\(variant.name)", shown)
            Self.measureStart(shown, "entwurfB-start \(variant.name)",
                              voiceOver: variant.name.hasPrefix("de-light-") && !variant.largest && !variant.increaseContrast)
            shown.close()
            // The whole page in the German pass only (the job's log keeps 400 lines of pictures and measures).
            guard !A.english, !variant.largest, !variant.dark, !variant.increaseContrast else { continue }
            let tall = try await ScreenRendering.render(view, variant, height: 3_000, model: model, expecting: ["entwurfB.bookmark.play"])
            let bottom = (tall.elements().map(\.frame.maxY).filter { $0 < 2_900 }.max() ?? 1_800) + Theme.Spacing.xl
            Self.emitTall("entwurfB-start-page-\(variant.name)", tall, to: bottom, quality: 0.4)
            tall.close()
        }
    }

    /// The bookmark's "Abspielen", the free films' line and the first chapter's first card against the tab bar when the
    /// page opens; the order VoiceOver reads.
    static func measureStart(_ shown: RenderedScreen, _ name: String, voiceOver: Bool) {
        let elements = shown.elements()
        let tabTop = shown.tabBar()?.minY ?? shown.bounds.height
        func at(_ identifier: String) -> String {
            guard let found = elements.first(where: { $0.identifier == identifier }) else { return "\(identifier) NOT FOUND" }
            let frame = found.frame
            let inView = frame.maxY <= tabTop + 0.5
            return "\(identifier) '\(String(found.label.prefix(40)))' y \(Int(frame.minY))–\(Int(frame.maxY)) \(inView ? "ok" : "below the tab bar")"
        }
        A.say("SCREEN_FACT \(name): tab bar y \(Int(tabTop)); " + ["entwurfB.bookmark.play", "entwurfB.bookmark.freeFilms",
                                                                 "entwurfB.year", "entwurfB.card", "entwurfB.card.play",
                                                                 "overview.settings"].map(at).joined(separator: "; "))
        if voiceOver {
            let read = elements.filter { !$0.label.isEmpty }.map { "'\(String($0.label.prefix(60)))'" }
            A.say("SCREEN_FACT voiceover \(name): " + read.joined(separator: " > "))
        }
    }

    /// Each trip's colour and the weakest contrast of its text, as worked out (`TripPalette.weakestContrast`).
    static func sayPalettes(_ model: AppModel) {
        for trip in trips(model) {
            let palette = trip.palette
            func hex(_ color: SRGB) -> String {
                String(format: "#%02X%02X%02X", Int((color.red * 255).rounded()), Int((color.green * 255).rounded()),
                       Int((color.blue * 255).rounded()))
            }
            let neutral = palette == TripPalette.neutral ? " (neutral, no colour of its own)" : ""
            A.say("SCREEN_FACT entwurfB palette '\(trip.title)': band \(hex(palette.bandLight))/\(hex(palette.bandDark)) ink "
                  + "\(hex(palette.inkLight))/\(hex(palette.inkDark)) deep \(hex(palette.deep)) weakest "
                  + "\(String(format: "%.2f", palette.weakestContrast)):1 \(palette.weakestContrast >= 4.5 ? "ok" : "NOT OK")\(neutral)")
        }
    }

    /// The part of a tall page down to `bottom`, at `quality` (the whole pages are long; the log keeps 400 lines).
    static func emitTall(_ name: String, _ shown: RenderedScreen, to bottom: CGFloat, quality: CGFloat) {
        let picture = shown.image()
        let lower = min(shown.bounds.height, max(bottom, 1))
        let part = picture.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: shown.bounds.width * picture.scale,
                                                        height: lower * picture.scale))
        A.emit(name, part.map { UIImage(cgImage: $0) }?.jpegData(compressionQuality: quality))
    }

    // MARK: The trip's page

    @Test func tripPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        for variant in A.variants() {
            let model = ScreenFixture.model()
            guard let proposal = model.proposals.first(where: { $0.id == A.tripID }),
                  let trip = Self.trips(model).first(where: { $0.id == A.tripID }) else {
                A.say("SCREEN_FACT entwurfB-trip \(variant.name): NOT OK, the fixture has no Roma 2024")
                continue
            }
            let purchases = try A.purchases(filmsUsed: 0)
            let days = model.proposalPhotoDays(for: proposal)
            let view = ScreenTabs(selected: 0) { EntwurfBTripPage(trip: trip, days: days) }.environment(purchases)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["entwurfB.trip.play"])
            A.emit("entwurfB-trip-\(variant.name)", shown)
            let elements = shown.elements()
            let play = elements.first { $0.identifier == "entwurfB.trip.play" }
            let inView = (play?.frame.maxY ?? .infinity) <= shown.bounds.height - variant.bottom
            A.say("SCREEN_FACT entwurfB-trip \(variant.name): play '\(play?.label ?? "NOT FOUND")' y \(Int(play?.frame.minY ?? -1))–"
                  + "\(Int(play?.frame.maxY ?? -1)) \(inView ? "ok" : "NOT OK, not in view"); days \(days.count)")
            if variant.name.hasPrefix("de-light-") && !variant.largest && !variant.increaseContrast {
                let read = elements.filter { !$0.label.isEmpty }.map { "'\(String($0.label.prefix(60)))'" }
                A.say("SCREEN_FACT voiceover entwurfB-trip \(variant.name): " + read.joined(separator: " > "))
            }
            shown.close()
            guard !A.english, !variant.largest, !variant.dark, !variant.increaseContrast else { continue }
            let tall = try await ScreenRendering.render(view, variant, height: 3_400, model: model, expecting: ["entwurfB.trip.play"])
            let tallElements = tall.elements()
            let create = tallElements.first { $0.identifier == "entwurfB.trip.create" }
            let bottom = (create?.frame.maxY ?? (tallElements.map(\.frame.maxY).filter { $0 < 3_300 }.max() ?? 2_000)) + Theme.Spacing.xl
            A.say("SCREEN_FACT entwurfB-trip-page \(variant.name): album '\(create?.label ?? "NOT FOUND")' at y \(Int(create?.frame.minY ?? -1)), "
                  + "page \(Int(bottom)) pt")
            Self.emitTall("entwurfB-trip-page-\(variant.name)", tall, to: bottom, quality: 0.35)
            tall.close()
        }
    }

    // MARK: The film's first and last card

    @Test func filmStartAndEnd() async throws {
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        let device = A.device()
        let variant = ScreenVariant(name: "\(A.language)-\(Int(device.size.width))", width: device.size.width, height: device.size.height,
                                    top: device.top, bottom: device.bottom, english: A.english)
        let model = ScreenFixture.model()
        guard let trip = Self.trips(model).first(where: { $0.id == A.tripID }) else {
            A.say("SCREEN_FACT entwurfB-film \(variant.name): NOT OK, the fixture has no Roma 2024")
            return
        }
        var cards: [(String, AnyView, String)] = [
            ("entwurfB-film-start", AnyView(EntwurfBFilmTitle(trip: trip)), "entwurfB.film.title"),
            ("entwurfB-film-end", AnyView(EntwurfBFilmEnd(trip: trip, albumWord: "Album anlegen")), "entwurfB.film.album"),
        ]
        if !A.english && A.large {
            cards.append(("entwurfB-film-end-angelegt", AnyView(EntwurfBFilmEnd(trip: trip, albumWord: "Album ansehen")), "entwurfB.film.album"))
        }
        for (name, view, expected) in cards {
            let shown = try await ScreenRendering.render(view, variant, model: AppModel(), expecting: [expected])
            A.emit("\(name)-\(variant.name)", shown)
            let found = shown.elements().first { $0.identifier == expected }
            A.say("SCREEN_FACT \(name) \(variant.name): \(expected) at y \(Int(found?.frame.minY ?? -1)) '\(found?.label ?? "NOT FOUND")'")
            shown.close()
        }
    }

    // MARK: The free films (E30-21, E30-28)

    /// In the German pass on the large iPhone: one free film left, and all three played (the newest trip in the bookmark,
    /// its "Abspielen" and every "▶" with the lock). The purchase sheet is the same as in draft A.
    @Test func freeFilms() async throws {
        guard !A.english, A.large else { return }
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        let device = A.device()
        let variant = ScreenVariant(name: "de-light-\(Int(device.size.width))", width: device.size.width, height: device.size.height,
                                    top: device.top, bottom: device.bottom)
        let states: [(String, Int, AlbumistID, TravelHero.Reason)] = [
            ("entwurfB-zustand-einfilm", 2, A.tripID, .mostFavorites),
            ("entwurfB-zustand-gesperrt", 3, A.newestID, .newest),
        ]
        for (name, used, bookmarkID, reason) in states {
            let model = ScreenFixture.model()
            let purchases = try A.purchases(filmsUsed: used)
            let view = ScreenTabs(selected: 0) { Self.draftStartPage(model, bookmarkID: bookmarkID, reason: reason) }.environment(purchases)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["entwurfB.bookmark.play"])
            A.emit("\(name)-\(variant.name)", shown, quality: 0.45)
            let elements = shown.elements()
            let play = elements.first { $0.identifier == "entwurfB.bookmark.play" }
            let line = elements.first { $0.identifier == "entwurfB.bookmark.freeFilms" }
            A.say("SCREEN_FACT \(name) \(variant.name): play '\(play?.label ?? "NOT FOUND")', line '\(line?.label ?? "NOT FOUND")'")
            shown.close()
        }
    }
}
