import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

// Draft B of the design initiative (A151, 16.12.2026; probe branch `claude/mac-proof-entwurf-b` only, never on main): the
// "Reisebuch", a second, completely different proposal beside draft A (`EntwurfImageTests`). Version 3 answers the blind
// critique (Fable, 16.12.2026, FABLE-1 to FABLE-22). Same fixture, same trip (Roma 2024), same drawn photos
// (`EntwurfImageTests.picture`), same devices and variants as draft A, so both can lie side by side; beside them a made-up
// library of 30 trips (FABLE-4) and a trip of 1,284 photos (FABLE-1). Each picture as `PREVIEW_JPEG entwurfB-…`, each measure
// as `SCREEN_FACT`; nothing here fails the run, the measures say "ok" or "NOT OK". Three suites, one proof each per iPhone (the
// motion on the large one only): a job's log keeps 400 lines of pictures and measures (`mac-proof.yml`), and all would not fit.

/// The book as the draft shows it, and the measures of its pictures.
@MainActor
enum EntwurfBBook {
    typealias A = EntwurfImageTests

    // MARK: The fixture's trips as the book shows them

    /// The tint of a drawn photo, read as the app reads a kept cover (`PhotoTints.sample`).
    static func tint(of id: AssetID?) -> PhotoTint? {
        guard let id, let image = A.picture(id, CGSize(width: 96, height: 96)), let cg = image.cgImage else { return nil }
        return PhotoTints.sample(cg)
    }

    /// The fixture's trips by year, newest first, each year with what it holds ("2 Reisen · 7 Tage"); each trip's colour from
    /// its own photos, never that of the trip before it in the book (version 3, FABLE-13, `TripPalette.from(_:after:)`). The
    /// trips by id too, for the bookmark, the trip's page and the film.
    static func book(_ model: AppModel) -> (chapters: [DraftChapter], trips: [AlbumistID: DraftTrip]) {
        let calendar = Calendar.current
        let all = model.proposals.filter { $0.kind.area == .trips }
        let filmTrips = FilmTrips(all.map { A.filmTrip($0) })
        var dated: [(trip: DraftTrip, start: Date, days: Int)] = []
        for proposal in all {
            guard let range = proposal.dateRange else { continue }
            let title = model.proposalCard(for: proposal).title
            let parts = A.facts(proposal, title: title)
            var photos = Array(model.proposalCoverIDs(for: proposal).prefix(3))
            for id in proposal.assetIDs.sorted(by: { $0.rawValue < $1.rawValue }) where photos.count < 3 && !photos.contains(id) {
                photos.append(id)
            }
            let tint = tint(of: photos.first)
            let trip = DraftTrip(id: proposal.id, title: title, when: parts.when, rest: parts.rest, line: A.line(proposal, title: title),
                                 photos: photos, tint: tint, palette: TripPalette.from(tint),
                                 free: FreeFilm(trip: A.filmTrip(proposal), trips: filmTrips))
            let end = range.end.addingTimeInterval(-1) > range.start ? range.end.addingTimeInterval(-1) : range.start
            dated.append((trip, range.start, LocalTime.days(from: range.start, to: end, in: calendar.timeZone) + 1))
        }
        dated.sort { $0.start > $1.start }
        var previous: TripPalette?
        for index in dated.indices {
            let palette = TripPalette.from(dated[index].trip.photos.map { tint(of: $0) }, after: previous)
            dated[index].trip.palette = palette
            previous = palette
        }
        var chapters: [DraftChapter] = []
        for entry in dated {
            let year = calendar.component(.year, from: entry.start)
            guard chapters.last?.year != year else { continue }
            let inYear = dated.filter { calendar.component(.year, from: $0.start) == year }
            chapters.append(DraftChapter(year: year, summary: summary(trips: inYear.count, days: inYear.reduce(0) { $0 + $1.days }),
                                         trips: inYear.map(\.trip)))
        }
        return (chapters, Dictionary(dated.map { ($0.trip.id, $0.trip) }, uniquingKeysWith: { first, _ in first }))
    }

    /// "2 Reisen · 7 Tage".
    static func summary(trips: Int, days: Int) -> String {
        String(localized: "\(trips) Reisen") + " · " + String(localized: "\(days) Tage")
    }

    /// The trip's days as its page shows them, numbered from its first day (version 3, FABLE-20: "Tag 2").
    static func days(_ model: AppModel, _ proposal: AlbumProposal) -> [DraftDay] {
        let photoDays = model.proposalPhotoDays(for: proposal)
        let first = photoDays.compactMap(\.day).min() ?? 0
        return photoDays.enumerated().map { index, day in
            DraftDay(number: day.day.map { $0 - first + 1 } ?? index + 1, title: day.title, countText: day.countText, ids: day.ids,
                     upright: Set(day.ids.filter { Self.upright($0) }))
        }
    }

    /// Every third drawn photo counts as taken upright (in the app: the asset's pixel size; FABLE-14).
    nonisolated static func upright(_ id: AssetID) -> Bool {
        var hash: UInt64 = 1_469_598_103_934_665_603
        for byte in id.rawValue.utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        return hash % 3 == 0
    }

    /// Where the album goes, in the words of the trip's page today ("Kommt als neues Album in „Reisen › …“").
    static func destination(_ model: AppModel, _ proposal: AlbumProposal) -> String {
        ProposalDetailText(card: model.proposalCard(for: proposal), days: model.proposalPhotoDays(for: proposal),
                           words: model.proposalWords).destination
    }

    /// The device's screen is short (the iPhone SE): the start page's cards lower, also in the page's long picture (FABLE-11).
    static var shortScreen: Bool { A.device().size.height < 760 }

    static func startPage(_ chapters: [DraftChapter], bookmark: DraftTrip?, reason: TravelHero.Reason, suggestions: Int) -> some View {
        let reasonText: Text = switch reason {
        case .mostFavorites: Text("Deine Reise mit den meisten Lieblingsfotos")
        case .mostPhotos: Text("Deine Reise mit den meisten Fotos")
        case .newest: Text("Neueste Reise")
        }
        return EntwurfBStartPage(bookmark: bookmark, reason: reasonText, isOffer: reason.isOffer, chapters: chapters, firstAlbums: 3,
                                 suggestions: suggestions, shortScreen: shortScreen)
    }

    /// The trip's page in the tabs as the app pushes it (its tab bar hidden), with the purchase of the picture.
    static func tripPage(_ trip: DraftTrip, _ days: [DraftDay], _ destination: String, _ purchases: Purchases, made: Bool = false,
                         atEnd: Bool = false) -> some View {
        ScreenTabs(selected: 0) {
            EntwurfBTripPage(trip: trip, days: days, destination: destination, albumMade: made, startAtEnd: atEnd)
        }
        .environment(purchases)
    }

    // MARK: A big library and a big trip (made up, drawn photos, German only: the German pass draws them)

    static let german = Locale(identifier: "de_DE")

    /// 30 trips in eight years, four of them in the newest (FABLE-4: how long the start page gets with a lot); the third trip of
    /// the newest year without a colour of its own, as a trip whose photos give none (FABLE-13). Places anyone knows.
    static func bigBook() -> [DraftChapter] {
        let towns = ["Lisboa", "Porto", "Sevilla", "Kraków", "Wien", "Paris", "Edinburgh", "Napoli", "Bergen", "Praha", "Venezia",
                     "Dubrovnik", "Amsterdam", "Barcelona", "Stockholm", "Athína"]
        let years: [(year: Int, trips: Int)] = [(2025, 4), (2024, 4), (2023, 5), (2022, 3), (2021, 2), (2020, 3), (2019, 5), (2018, 4)]
        let calendar = Calendar(identifier: .gregorian)
        var chapters: [DraftChapter] = []
        var previous: TripPalette?
        var index = 0
        for (year, count) in years {
            var trips: [DraftTrip] = []
            var allDays = 0
            for slot in 0..<count {
                let days = 3 + index * 5 % 9
                let spots = 1 + index * 3 % 7
                let photoCount = 40 + index * 37 % 260
                let start = calendar.date(from: DateComponents(year: year, month: max(1, 11 - slot * 2 - index % 2), day: 4)) ?? Date()
                let when = start.formatted(.dateTime.month(.wide).locale(german))
                let parts = ["\(days) Tage", spots == 1 ? "1 Ort" : "\(spots) Orte", "\(photoCount.formatted(.number.locale(german))) Fotos"]
                let rest = Counted.join(parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") })
                let photos = (1...3).map { AssetID("gross-\(index)-\($0)") }
                var palette = TripPalette.from(photos.map { tint(of: $0) }, after: previous)
                if year == 2025 && slot == 2 { palette = .neutral }
                previous = palette
                trips.append(DraftTrip(id: AlbumistID("gross-\(index)"), title: "\(towns[index % towns.count]) \(year)", when: when, rest: rest,
                                       line: Counted.join([when, rest]), photos: photos, tint: tint(of: photos.first), palette: palette, free: nil))
                allDays += days
                index += 1
            }
            chapters.append(DraftChapter(year: year, summary: "\(count) Reisen · \(allDays) Tage", trips: trips))
        }
        return chapters
    }

    /// "Portugal 2025": 1,284 photos in 12 days (FABLE-1: the album's step must not wait at the end of such a page).
    static func bigTrip() -> (trip: DraftTrip, days: [DraftDay], destination: String) {
        let counts = [64, 131, 98, 156, 87, 120, 143, 77, 109, 96, 118, 85]
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: 2025, month: 5, day: 3)) ?? Date()
        let format = DateFormatter()
        format.locale = german
        format.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        var days: [DraftDay] = []
        for (index, count) in counts.enumerated() {
            let ids = (0..<count).map { AssetID("portugal-\(index)-\($0)") }
            let date = calendar.date(byAdding: .day, value: index, to: start) ?? start
            days.append(DraftDay(number: index + 1, title: format.string(from: date),
                                 countText: "\(count.formatted(.number.locale(german))) Fotos", ids: ids,
                                 upright: Set(ids.filter { Self.upright($0) })))
        }
        let photos = [days[0].ids[3], days[4].ids[7], days[9].ids[2]]
        let total = counts.reduce(0, +)
        let rest = Counted.join(["12 Tage", "9 Orte", "\(total.formatted(.number.locale(german))) Fotos"]
            .map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") })
        let trip = DraftTrip(id: AlbumistID("gross-portugal"), title: "Portugal 2025", when: "Mai", rest: rest, line: Counted.join(["Mai", rest]),
                             photos: photos, tint: tint(of: photos.first), palette: TripPalette.from(photos.map { tint(of: $0) }, after: nil),
                             free: nil)
        return (trip, days, "Kommt als neues Album in „Reisen › Portugal“")
    }

    // MARK: Measures

    /// Where the first screen ends: the tab bar's top where one shows, else the home bar's.
    static func firstScreenEnd(_ shown: RenderedScreen) -> CGFloat {
        let bar = ScreenTree.views(in: shown.window, of: UITabBar.self).first { !$0.isHidden && $0.alpha > 0.01 }
        let barTop = bar.map { $0.convert($0.bounds, to: nil).minY } ?? .infinity
        return min(barTop, shown.bounds.height - shown.variant.bottom)
    }

    /// An element's place and size: "id 'label' y 120–164 343×44 in view, size ok".
    static func place(_ elements: [ScreenChecks.Element], _ identifier: String, bottom: CGFloat, minimum: CGFloat = 0) -> String {
        guard let found = elements.first(where: { $0.identifier == identifier }) else { return "\(identifier) NOT FOUND" }
        let frame = found.frame
        var verdict = frame.maxY <= bottom + 0.5 ? "in view" : "below the first screen"
        if minimum > 0 {
            verdict += frame.width >= minimum - 0.5 && frame.height >= minimum - 0.5 ? ", size ok" : ", NOT OK under \(Int(minimum)) pt"
        }
        return "\(identifier) '\(String(found.label.prefix(48)))' y \(Int(frame.minY))–\(Int(frame.maxY)) "
            + "\(Int(frame.width))×\(Int(frame.height)) \(verdict)"
    }

    static func sayVoiceOver(_ name: String, _ elements: [ScreenChecks.Element]) {
        let read = elements.filter { !$0.label.isEmpty }.map { "'\(String($0.label.prefix(60)))'" }
        A.say("SCREEN_FACT voiceover \(name): " + read.joined(separator: " > "))
    }

    /// The bookmark, the free films' line, the first year and its cards against the tab bar; the page's length (FABLE-4).
    static func measureStart(_ shown: RenderedScreen, _ name: String, voiceOver: Bool) {
        let elements = shown.elements()
        let end = firstScreenEnd(shown)
        let marks = ["entwurfB.bookmark.trip", "entwurfB.bookmark.play", "entwurfB.bookmark.freeFilms", "entwurfB.year", "entwurfB.card",
                     "entwurfB.card.play", "overview.settings"]
        let sizes: [String: CGFloat] = ["entwurfB.bookmark.trip": 44, "entwurfB.bookmark.play": 44, "entwurfB.card.play": 44]
        A.say("SCREEN_FACT \(name): first screen ends at y \(Int(end)), page \(Int(shown.bounds.height + shown.overflow())) pt; "
              + marks.map { place(elements, $0, bottom: end, minimum: sizes[$0] ?? 0) }.joined(separator: "; "))
        let cards = elements.filter { $0.identifier == "entwurfB.card" }
        A.say("SCREEN_FACT \(name): cards " + cards.map { "'\($0.label)' y \(Int($0.frame.minY))–\(Int($0.frame.maxY))" }.joined(separator: ", "))
        if voiceOver { sayVoiceOver(name, elements) }
    }

    /// "Film abspielen" and "Album anlegen" on the first screen, their size and contrast from the pixels; the page's length.
    static func measureTrip(_ shown: RenderedScreen, _ name: String, voiceOver: Bool) {
        let elements = shown.elements()
        let end = firstScreenEnd(shown)
        let marks = ["entwurfB.trip.play", "entwurfB.trip.album", "entwurfB.albumState", "entwurfB.day"]
        let sizes: [String: CGFloat] = ["entwurfB.trip.play": 44, "entwurfB.trip.album": 44]
        A.say("SCREEN_FACT \(name): first screen ends at y \(Int(end)), page \(Int(shown.bounds.height + shown.overflow())) pt; "
              + marks.map { place(elements, $0, bottom: end, minimum: sizes[$0] ?? 0) }.joined(separator: "; "))
        let picture = shown.image(scale: 2)
        A.say("SCREEN_FACT \(name): contrast " + ["entwurfB.trip.play", "entwurfB.trip.album"].map { contrast(picture, elements, $0) }
            .joined(separator: "; "))
        if voiceOver { sayVoiceOver(name, elements) }
    }

    /// Whether the trip's name is in the bar once its title is scrolled away (FABLE-16), and the album at the page's end.
    static func measureEnd(_ shown: RenderedScreen, _ name: String, title: String) {
        let elements = shown.elements()
        let bar = shown.navigationBar() ?? .zero
        let inBar = elements.contains { $0.label == title && $0.frame.intersects(bar) }
        A.say("SCREEN_FACT \(name): name in the bar \(inBar ? "ok" : "NOT OK, not there"); "
              + ["entwurfB.trip.albumState", "entwurfB.trip.create"].map { place(elements, $0, bottom: firstScreenEnd(shown), minimum: 0) }
                .joined(separator: "; "))
    }

    /// The film's last card: its buttons (44 pt at least, FABLE-2), how far its lowest element is from the screen's end
    /// (FABLE-19), the contrast of each button from the pixels (FABLE-17).
    static func measureFilmEnd(_ shown: RenderedScreen, _ name: String, made: Bool) {
        let elements = shown.elements()
        let end = shown.bounds.height - shown.variant.bottom
        var buttons = ["entwurfB.film.album", "entwurfB.film.again", "entwurfB.film.done"]
        if made { buttons.append("entwurfB.undo") }
        let lowest = elements.map(\.frame.maxY).max() ?? 0
        A.say("SCREEN_FACT \(name): page \(Int(shown.bounds.height + shown.overflow())) pt, lowest element ends at y \(Int(lowest)), "
              + "\(Int(end - lowest)) pt above the screen's end; " + place(elements, "entwurfB.albumState", bottom: end) + "; "
              + buttons.map { place(elements, $0, bottom: end, minimum: 44) }.joined(separator: "; "))
        let picture = shown.image(scale: 2)
        A.say("SCREEN_FACT \(name): contrast " + buttons.map { contrast(picture, elements, $0) }.joined(separator: "; "))
    }

    /// "id 4.9:1 ok" from the screen's pixels.
    static func contrast(_ picture: UIImage, _ elements: [ScreenChecks.Element], _ identifier: String) -> String {
        guard let frame = elements.first(where: { $0.identifier == identifier })?.frame else { return "\(identifier) NOT FOUND" }
        guard let ratio = contrast(picture, frame) else { return "\(identifier) not measured" }
        return "\(identifier) \(String(format: "%.1f", ratio)):1 \(ratio >= 4.5 ? "ok" : "NOT OK, under 4.5:1")"
    }

    /// The contrast of a button's words against its own ground, read from the pixels inside it (version 3: Apple's button
    /// styles in the trip's colour, whose colours on iOS 27 only the screen shows): the most common colour is its ground,
    /// the tenth pixel farthest from it in lightness its words (one stray pixel is no word). WCAG's relative luminance.
    static func contrast(_ picture: UIImage, _ frame: CGRect) -> Double? {
        guard let image = picture.cgImage, frame.width > 8, frame.height > 8, let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            return nil
        }
        let scale = CGFloat(image.width) / max(picture.size.width, 1)
        let inner = frame.insetBy(dx: min(frame.height / 2, frame.width / 4), dy: min(3, frame.height / 4))
        let rect = CGRect(x: inner.minX * scale, y: inner.minY * scale, width: inner.width * scale, height: inner.height * scale).integral
        guard let part = image.cropping(to: rect), part.width > 0, part.height > 0 else { return nil }
        let width = part.width
        let height = part.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        func bin(_ start: Int) -> Int {
            let red = Int(pixels[start] >> 4)
            let green = Int(pixels[start + 1] >> 4)
            let blue = Int(pixels[start + 2] >> 4)
            return red << 8 | green << 4 | blue
        }
        var bins = [Int](repeating: 0, count: 4_096)
        for start in stride(from: 0, to: pixels.count, by: 4) { bins[bin(start)] += 1 }
        guard let mode = bins.indices.max(by: { bins[$0] < bins[$1] }) else { return nil }
        var lights: [Double] = []
        lights.reserveCapacity(width * height)
        var ground = 0.0
        var inGround = 0.0
        for start in stride(from: 0, to: pixels.count, by: 4) {
            let light = luminance(pixels[start], pixels[start + 1], pixels[start + 2])
            lights.append(light)
            if bin(start) == mode {
                ground += light
                inGround += 1
            }
        }
        ground /= max(inGround, 1)
        let farthest = lights.sorted { abs($0 - ground) > abs($1 - ground) }
        let words = farthest[min(9, farthest.count - 1)]
        return (max(ground, words) + 0.05) / (min(ground, words) + 0.05)
    }

    nonisolated static func luminance(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Double {
        func linear(_ value: UInt8) -> Double {
            let share = Double(value) / 255
            return share <= 0.040_45 ? share / 12.92 : pow((share + 0.055) / 1.055, 2.4)
        }
        return 0.212_6 * linear(red) + 0.715_2 * linear(green) + 0.072_2 * linear(blue)
    }

    /// Each trip's colour, the weakest contrast of its words (`TripPalette.weakestContrast`) and whether it looks like the trip
    /// before it in the book (FABLE-13: Lisboa and Dolomiti shared one blue); of a big book only its newest year in full.
    static func sayPalettes(_ chapters: [DraftChapter], _ book: String, inFull: Int = .max) {
        let trips = chapters.flatMap(\.trips)
        var alike = 0
        for (index, trip) in trips.enumerated() {
            let palette = trip.palette
            let before = index > 0 ? trips[index - 1] : nil
            let same = before.map { palette.looksLike($0.palette) } ?? false
            if same { alike += 1 }
            guard index < inFull else { continue }
            let neighbour = before.map { same ? "NOT OK, looks like '\($0.title)'" : "ok beside '\($0.title)'" } ?? "first"
            let hue = palette.hue.map { String(format: "hue %.0f", $0) } ?? "no hue (neutral)"
            A.say("SCREEN_FACT entwurfB palette \(book) '\(trip.title)': band \(hex(palette.bandLight))/\(hex(palette.bandDark)) ink "
                  + "\(hex(palette.inkLight))/\(hex(palette.inkDark)) deep \(hex(palette.deep)) \(hue) weakest "
                  + "\(String(format: "%.2f", palette.weakestContrast)):1 \(palette.weakestContrast >= 4.5 ? "ok" : "NOT OK"); \(neighbour)")
        }
        A.say("SCREEN_FACT entwurfB palette \(book): \(alike) of \(max(trips.count - 1, 0)) neighbours alike \(alike == 0 ? "ok" : "NOT OK")")
    }

    static func hex(_ color: SRGB) -> String {
        String(format: "#%02X%02X%02X", Int((color.red * 255).rounded()), Int((color.green * 255).rounded()),
               Int((color.blue * 255).rounded()))
    }

    // MARK: Long pages

    /// The lowest element of a tall page above its bars, and a margin: where its picture ends.
    static func pageEnd(_ tall: RenderedScreen, _ elements: [ScreenChecks.Element]) -> CGFloat {
        let barTop = tall.tabBar()?.minY ?? tall.bounds.height
        let lowest = elements.map(\.frame.maxY).filter { $0 < barTop - 1 && $0 < tall.bounds.height - 60 }.max() ?? tall.bounds.height
        return min(tall.bounds.height, lowest + Theme.Spacing.xl)
    }

    /// The whole page at once (`height` tall, nothing scrolls), cut where it ends: its length and where `marks` are.
    static func tallPage(_ view: some View, _ variant: ScreenVariant, height: CGFloat, model: AppModel, name: String,
                         expecting: [String], marks: [String], quality: CGFloat = 0.4) async throws {
        let tall = try await ScreenRendering.render(view, variant, height: height, model: model, expecting: expecting)
        let elements = tall.elements()
        let end = pageEnd(tall, elements)
        let found = marks.map { mark in
            let all = elements.filter { $0.identifier == mark }
            guard let first = all.first else { return "\(mark) NOT FOUND" }
            return "\(mark) ×\(all.count), first at y \(Int(first.frame.minY))"
        }
        A.say("SCREEN_FACT \(name): picture \(Int(end)) pt of \(Int(height)); " + found.joined(separator: "; "))
        emitTall(name, tall, to: end, quality: quality)
        tall.close()
    }

    /// The part of a tall page down to `bottom`, at `quality` (the log keeps 400 lines).
    static func emitTall(_ name: String, _ shown: RenderedScreen, to bottom: CGFloat, quality: CGFloat) {
        let picture = shown.image()
        let lower = min(shown.bounds.height, max(bottom, 1))
        let part = picture.cgImage?.cropping(to: CGRect(x: 0, y: 0, width: shown.bounds.width * picture.scale,
                                                        height: lower * picture.scale))
        A.emit(name, part.map { UIImage(cgImage: $0) }?.jpegData(compressionQuality: quality))
    }
}

// MARK: - The start page and the free films

/// The start page (light, dark, the largest text; English; Increase Contrast on the small iPhone), its whole page and a library
/// of 30 trips; the free films' states on both iPhones, light and dark (FABLE-3).
@Suite("Draft B, start page", .serialized)
@MainActor
struct EntwurfBImageTests {
    typealias A = EntwurfImageTests
    typealias B = EntwurfBBook

    @Test func startPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        let device = A.device()
        A.say("SCREEN_FACT entwurfB device '\(device.name)' \(Int(device.size.width))x\(Int(device.size.height)) top \(Int(device.top)) "
              + "bottom \(Int(device.bottom)) shortScreen \(B.shortScreen)")
        B.sayPalettes(B.book(ScreenFixture.model()).chapters, "fixture")
        for variant in A.variants() {
            let model = ScreenFixture.model()
            let book = B.book(model)
            let purchases = try A.purchases(filmsUsed: 0)
            let view = ScreenTabs(selected: 0) {
                B.startPage(book.chapters, bookmark: book.trips[A.tripID], reason: .mostFavorites, suggestions: model.proposals.count)
            }.environment(purchases)
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["entwurfB.bookmark.play"])
            A.emit("entwurfB-start-\(variant.name)", shown)
            B.measureStart(shown, "entwurfB-start \(variant.name)",
                           voiceOver: variant.name.hasPrefix("de-light-") && !variant.largest && !variant.increaseContrast)
            shown.close()
            // At the largest text the first trip's card lies below the first screen: its picture too (FABLE-18).
            if !A.english && variant.largest {
                try await B.tallPage(view, variant, height: 2_400, model: model, name: "entwurfB-start-page-\(variant.name)",
                                     expecting: ["entwurfB.bookmark.play"], marks: ["entwurfB.bookmark.trip", "entwurfB.card"],
                                     quality: 0.35)
            }
            // The whole page and the big library in the German pass only (the job's log keeps 400 lines).
            guard !A.english, !variant.largest, !variant.dark, !variant.increaseContrast else { continue }
            try await B.tallPage(view, variant, height: 3_200, model: model, name: "entwurfB-start-page-\(variant.name)",
                                 expecting: ["entwurfB.bookmark.play"],
                                 marks: ["entwurfB.card", "entwurfB.yearRow", "entwurfB.world", "entwurfB.moreTrips"])
            let big = B.bigBook()
            B.sayPalettes(big, "big", inFull: 4)
            let bigView = ScreenTabs(selected: 0) {
                B.startPage(big, bookmark: big.dropFirst(2).first?.trips.first, reason: .mostFavorites, suggestions: 58)
            }.environment(purchases)
            let bigShown = try await ScreenRendering.render(bigView, variant, model: model, expecting: ["entwurfB.bookmark.play"])
            A.emit("entwurfB-start-gross-\(variant.name)", bigShown)
            B.measureStart(bigShown, "entwurfB-start-gross \(variant.name)", voiceOver: false)
            bigShown.close()
            try await B.tallPage(bigView, variant, height: 3_600, model: model, name: "entwurfB-start-gross-page-\(variant.name)",
                                 expecting: ["entwurfB.bookmark.play"],
                                 marks: ["entwurfB.card", "entwurfB.moreTrips", "entwurfB.yearRow", "entwurfB.world"], quality: 0.35)
        }
    }

    /// One free film left (the bookmark's line), and all three played: no bookmark, the line and "Vollversion ansehen", a small
    /// lock on every "▶" (FABLE-5). German, both iPhones, light and dark (FABLE-3).
    @Test func freeFilms() async throws {
        guard !A.english else { return }
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        let device = A.device()
        for dark in [false, true] {
            let variant = ScreenVariant(name: "de-\(dark ? "dark" : "light")-\(Int(device.size.width))", width: device.size.width,
                                        height: device.size.height, top: device.top, bottom: device.bottom, dark: dark)
            for (name, used) in [("entwurfB-zustand-einfilm", 2), ("entwurfB-zustand-gesperrt", 3)] {
                let model = ScreenFixture.model()
                let book = B.book(model)
                let purchases = try A.purchases(filmsUsed: used)
                let view = ScreenTabs(selected: 0) {
                    B.startPage(book.chapters, bookmark: book.trips[A.tripID], reason: .mostFavorites, suggestions: model.proposals.count)
                }.environment(purchases)
                let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["entwurfB.bookmark.play"])
                A.emit("\(name)-\(variant.name)", shown, quality: 0.45)
                let elements = shown.elements()
                let end = B.firstScreenEnd(shown)
                let plays = elements.filter { $0.identifier == "entwurfB.card.play" }.map { "'\($0.label)'" }
                A.say("SCREEN_FACT \(name) \(variant.name): " + B.place(elements, "entwurfB.bookmark.play", bottom: end, minimum: 44) + "; "
                      + B.place(elements, "entwurfB.bookmark.freeFilms", bottom: end) + "; ▶ " + plays.joined(separator: ", "))
                shown.close()
            }
        }
    }
}

// MARK: - The trip's page and the film

/// The trip's page (light, dark, the largest text; English; Increase Contrast on the small iPhone), its whole page, its end
/// with the name in the bar, the album made, a trip of 1,284 photos; the film's first and last card at the largest text and
/// with Increase Contrast (FABLE-3) and the album made; their motion in `EntwurfBMotionImageTests`.
@Suite("Draft B, trip and film", .serialized)
@MainActor
struct EntwurfBTripImageTests {
    typealias A = EntwurfImageTests
    typealias B = EntwurfBBook

    @Test func tripPage() async throws {
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        for variant in A.variants() {
            let model = ScreenFixture.model()
            guard let proposal = model.proposals.first(where: { $0.id == A.tripID }), let trip = B.book(model).trips[A.tripID] else {
                A.say("SCREEN_FACT entwurfB-trip \(variant.name): NOT OK, the fixture has no Roma 2024")
                continue
            }
            let days = B.days(model, proposal)
            let destination = B.destination(model, proposal)
            let purchases = try A.purchases(filmsUsed: 0)
            let page = B.tripPage(trip, days, destination, purchases)
            let shown = try await ScreenRendering.render(page, variant, model: model, expecting: ["entwurfB.trip.play"])
            A.emit("entwurfB-trip-\(variant.name)", shown)
            B.measureTrip(shown, "entwurfB-trip \(variant.name)",
                          voiceOver: variant.name.hasPrefix("de-light-") && !variant.largest && !variant.increaseContrast)
            shown.close()
            guard !A.english, !variant.largest, !variant.dark, !variant.increaseContrast else { continue }
            A.say("SCREEN_FACT entwurfB-trip days: " + days.map { "Tag \($0.number) \($0.ids.count) photos, \($0.upright.count) upright" }
                .joined(separator: "; "))
            try await B.tallPage(page, variant, height: 3_600, model: model, name: "entwurfB-trip-page-\(variant.name)",
                                 expecting: ["entwurfB.trip.play"],
                                 marks: ["entwurfB.trip.album", "entwurfB.albumState", "entwurfB.day", "entwurfB.photo", "entwurfB.day.all",
                                         "entwurfB.trip.create"], quality: 0.35)
            // Its end: the name in the bar (FABLE-16); the album made (FABLE-10).
            let end = try await ScreenRendering.render(B.tripPage(trip, days, destination, purchases, atEnd: true), variant, model: model,
                                                       expecting: ["entwurfB.trip.create"])
            A.emit("entwurfB-trip-ende-\(variant.name)", end)
            B.measureEnd(end, "entwurfB-trip-ende \(variant.name)", title: trip.title)
            end.close()
            let made = try await ScreenRendering.render(B.tripPage(trip, days, destination, purchases, made: true), variant, model: model,
                                                        expecting: ["entwurfB.undo"])
            A.emit("entwurfB-trip-angelegt-\(variant.name)", made)
            let madeElements = made.elements()
            let madeEnd = B.firstScreenEnd(made)
            A.say("SCREEN_FACT entwurfB-trip-angelegt \(variant.name): "
                  + [("entwurfB.trip.album", 44), ("entwurfB.albumState", 0), ("entwurfB.undo", 44)]
                    .map { B.place(madeElements, $0.0, bottom: madeEnd, minimum: CGFloat($0.1)) }.joined(separator: "; "))
            made.close()
            // A trip of 1,284 photos in 12 days (FABLE-1).
            let big = B.bigTrip()
            let bigPage = B.tripPage(big.trip, big.days, big.destination, purchases)
            let bigShown = try await ScreenRendering.render(bigPage, variant, model: model, expecting: ["entwurfB.trip.play"])
            A.emit("entwurfB-trip-gross-\(variant.name)", bigShown)
            B.measureTrip(bigShown, "entwurfB-trip-gross \(variant.name)", voiceOver: false)
            bigShown.close()
            try await B.tallPage(bigPage, variant, height: 2_400, model: model, name: "entwurfB-trip-gross-page-\(variant.name)",
                                 expecting: ["entwurfB.trip.play"], marks: ["entwurfB.day", "entwurfB.photo", "entwurfB.day.all"],
                                 quality: 0.35)
        }
    }

    @Test func film() async throws {
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        let device = A.device()
        func look(_ name: String, largest: Bool = false, contrast: Bool = false) -> ScreenVariant {
            ScreenVariant(name: "\(A.language)\(name)-\(Int(device.size.width))", width: device.size.width, height: device.size.height,
                          top: device.top, bottom: device.bottom, largest: largest, english: A.english, increaseContrast: contrast)
        }
        var looks = [look("")]
        if !A.english {
            looks.append(look("-xxxl", largest: true))
            if !A.large { looks.append(look("-contrast", contrast: true)) }
        }
        let model = ScreenFixture.model()
        guard let proposal = model.proposals.first(where: { $0.id == A.tripID }), let trip = B.book(model).trips[A.tripID] else {
            A.say("SCREEN_FACT entwurfB-film: NOT OK, the fixture has no Roma 2024")
            return
        }
        let destination = B.destination(model, proposal)
        let last = B.days(model, proposal).last?.ids.last
        for variant in looks {
            let title = try await ScreenRendering.render(EntwurfBFilmTitle(trip: trip), variant, model: AppModel(),
                                                         expecting: ["entwurfB.film.title"])
            A.emit("entwurfB-film-start-\(variant.name)", title)
            A.say("SCREEN_FACT entwurfB-film-start \(variant.name): "
                  + B.place(title.elements(), "entwurfB.film.title", bottom: title.bounds.height - variant.bottom))
            title.close()
            let end = try await ScreenRendering.render(EntwurfBFilmEnd(trip: trip, lastPhoto: last, destination: destination), variant,
                                                       model: AppModel(), expecting: ["entwurfB.film.album"])
            A.emit("entwurfB-film-end-\(variant.name)", end)
            B.measureFilmEnd(end, "entwurfB-film-end \(variant.name)", made: false)
            end.close()
        }
        guard !A.english, A.large, let base = looks.first else { return }
        let made = try await ScreenRendering.render(EntwurfBFilmEnd(trip: trip, lastPhoto: last, destination: destination, albumMade: true),
                                                    base, model: AppModel(), expecting: ["entwurfB.film.album"])
        A.emit("entwurfB-film-end-angelegt-\(base.name)", made)
        B.measureFilmEnd(made, "entwurfB-film-end-angelegt \(base.name)", made: true)
        made.close()
    }
}

// MARK: - The film's cards in motion

/// The film's first and last card in motion (FABLE-9): single pictures a tenth of the way apart (the first card 0, the title
/// page, to 1, its photo grown, to 2, the photo over the whole screen; the last card 0, the film's last picture, to 1, the
/// page), from which a short film is put together outside the app; "ruhig" with "Bewegung reduzieren" (the photo fades in,
/// nothing grows or moves). German, the large iPhone; a recording of the real motion comes with the build.
@Suite("Draft B, motion", .serialized)
@MainActor
struct EntwurfBMotionImageTests {
    typealias A = EntwurfImageTests
    typealias B = EntwurfBBook

    @Test func motion() async throws {
        guard !A.english, A.large else { return }
        ThumbnailCache.designPictures = { id, pixels in A.picture(id, pixels) }
        defer { ThumbnailCache.designPictures = nil }
        await A.warmUp()
        let device = A.device()
        let variant = ScreenVariant(name: "de-\(Int(device.size.width))", width: device.size.width, height: device.size.height,
                                    top: device.top, bottom: device.bottom)
        let model = ScreenFixture.model()
        guard let proposal = model.proposals.first(where: { $0.id == A.tripID }), let trip = B.book(model).trips[A.tripID] else {
            A.say("SCREEN_FACT entwurfB-bewegung: NOT OK, the fixture has no Roma 2024")
            return
        }
        let destination = B.destination(model, proposal)
        let last = B.days(model, proposal).last?.ids.last
        var frames: [(card: String, progress: CGFloat, calm: Bool)] = []
        for step in 0...20 { frames.append(("start", CGFloat(step) / 10, false)) }
        for step in 0...10 { frames.append(("ende", CGFloat(step) / 10, false)) }
        for step in 0...4 { frames.append(("start", CGFloat(step) / 2, true)) }
        for step in 0...2 { frames.append(("ende", CGFloat(step) / 2, true)) }
        let started = Date()
        for frame in frames {
            let view: AnyView = frame.card == "start"
                ? AnyView(EntwurfBFilmTitle(trip: trip, progress: frame.progress, calm: frame.calm))
                : AnyView(EntwurfBFilmEnd(trip: trip, lastPhoto: last, destination: destination, progress: frame.progress, calm: frame.calm))
            let shown = try await ScreenRendering.render(view, variant, model: AppModel(), expecting: [])
            let step = String(format: "%03ld", Int((frame.progress * 100).rounded()))
            A.emit("entwurfB-bewegung-\(frame.card)\(frame.calm ? "-ruhig" : "")-\(step)-\(variant.name)", shown, quality: 0.4)
            shown.close()
        }
        A.say("SCREEN_FACT entwurfB-bewegung \(variant.name): \(frames.count) pictures in \(Int(Date().timeIntervalSince(started))) s, "
              + "drawn one by one (a recording of the real motion comes with the build)")
    }
}
