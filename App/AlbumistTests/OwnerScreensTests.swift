#if ALBUMIST_OWNER
import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// The big self-test opens the app's pages by itself (A228, third part): each planted fault is found on a page of its own, a sound page is
/// quiet, and every kind of page of the app opens and is read. The rules and the report are tested on Linux (`OwnerScreenTests`).
@MainActor @Suite("Owner screens", .serialized)
struct OwnerScreensTests {
    typealias Rule = OwnerScreen.Rule

    /// Twenty rows that fit, and one more with `row`.
    static func list(@ViewBuilder _ row: @escaping @MainActor () -> some View) -> OwnerPage {
        OwnerPage {
            AnyView(NavigationStack {
                List {
                    ForEach(0..<40, id: \.self) { Text(verbatim: "Zeile \($0)") }
                    row()
                    Text(verbatim: "Ein langer Satz darf über mehrere Zeilen laufen, so lange er ganz dasteht, auch mit der größten Schrift des iPhones.")
                }
                .navigationTitle(Text(verbatim: "Liste"))
            })
        }
    }

    static func measured(_ page: OwnerPage, empty: Double = 3, loading: Double = 6) async throws -> OwnerScreen {
        let window = try #require(OwnerScreensWindow())
        defer { window.close() }
        let (opening, readings) = try #require(await OwnerScreenProbe(window, longest: (empty, loading)) { true }.measure(page))
        return OwnerScreen(stop: .init(page: .albums), opened: Date(), build: "1", seconds: 1, opening: opening, readings: readings)
    }

    /// What the simulator's Mac is slow at says nothing about the page.
    static func rules(_ screen: OwnerScreen, _ name: String) -> Set<Rule> {
        print("OWNERSCREENS_\(name) \(screen.faults.map { "\($0.rule.rawValue): \($0.words)" }) | \(line(screen))")
        return Set(screen.faults.map(\.rule)).subtracting([.frames, .stands, .late])
    }

    static func line(_ screen: OwnerScreen) -> String {
        let opening = screen.opening, scroll = opening.scroll
        return "shown \(opening.shown ?? -1) ready \(opening.ready ?? -1) stand \(opening.stand) screens \(opening.screens) "
            + "scroll \(scroll.map { "\($0.seconds) s, \($0.pictures) pictures, \($0.hitches) hitches, lost \($0.lost), longest \($0.longest)" } ?? "none") "
            + "covers \(opening.covers.asked)/\(opening.covers.sharp)/\(opening.covers.noneSharp)/\(opening.covers.silent) "
            + screen.readings.map { "\($0.look.rawValue): \($0.screens) screens \($0.texts) texts, cut \(cuts($0))" }.joined(separator: ", ")
    }

    /// Lines, letters that show, size and screen of each.
    private static func cuts(_ reading: OwnerScreen.Reading) -> String {
        reading.cuts.isEmpty ? "none" : reading.cuts.map { "\($0.lines)/\($0.letters)/\($0.width)x\($0.lineHeight)@\($0.screen)" }.joined(separator: " ")
    }

    // MARK: Planted faults

    @Test func aSoundPageIsQuiet() async throws {
        let screen = try await Self.measured(Self.list { Text(verbatim: "Kurz") })
        #expect(Self.rules(screen, "SOUND").isEmpty)
        #expect(screen.opening.screens > 1.5 && (screen.opening.scroll?.pictures ?? 0) > 20)
        // Rows of the same width are one shape.
        #expect(screen.readings.map(\.look) == [.light, .largest] && screen.readings.allSatisfy { $0.isWhole && $0.texts >= 8 && $0.screens > 1 })
        #expect((screen.readings.last?.screens ?? 0) > (screen.readings.first?.screens ?? 0), "the largest letters make it longer")
    }

    @Test func aCutTextIsFound() async throws {
        let long = "Ein sehr langer Name, der nie in eine Zeile passt, auch nicht auf dem breitesten iPhone, das es gibt"
        let screen = try await Self.measured(Self.list { Text(verbatim: long).lineLimit(1) })
        #expect(Self.rules(screen, "CUT") == [.cut, .cutLargest])
        #expect(screen.readings.allSatisfy { $0.cuts.count == 1 && $0.cuts[0].lines == 1 && $0.cuts[0].letters < long.count && $0.cuts[0].screen > 1 })
    }

    @Test func aPageThatStaysEmptyIsFound() async throws {
        let screen = try await Self.measured(OwnerPage { AnyView(NavigationStack { Color(uiColor: .systemBackground) }) })
        #expect(Self.rules(screen, "EMPTY") == [.empty])
    }

    @Test func aPageThatNeverStopsLoadingIsFound() async throws {
        let screen = try await Self.measured(Self.list { ProgressView() }, loading: 3)
        #expect(Self.rules(screen, "LOADING").isEmpty, "the row lies far below the screen")
        let spinner = try await Self.measured(OwnerPage { AnyView(NavigationStack { VStack { Text(verbatim: "Einen Moment"); ProgressView() } }) }, loading: 3)
        // While the page is laid out, its words are "…" for a moment.
        #expect(Self.rules(spinner, "SPINNER") == [.loading])
    }

    @Test func anAppThatStandsIsFound() async throws {
        let stands = try await Self.measured(OwnerPage {
            AnyView(NavigationStack {
                Text(verbatim: "Da").onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Thread.sleep(forTimeInterval: 1.4) } }
            })
        })
        _ = Self.rules(stands, "STANDS")
        #expect(stands.faults.map(\.rule).contains(.stands) && stands.opening.stand >= 1_300)
        let stutters = try await Self.measured(Self.list { SlowRow() })
        _ = Self.rules(stutters, "STUTTERS")
        #expect(stutters.faults.map(\.rule).contains(.frames) && (stutters.opening.scroll?.longest ?? 0) >= 400)
    }

    private struct SlowRow: View {
        var body: some View {
            Thread.sleep(forTimeInterval: 0.45)
            return Text(verbatim: "Langsam")
        }
    }

    @Test func aTitlePhotoWithoutAPhotoIsFound() async throws {
        let screen = try await Self.measured(OwnerPage {
            AnyView(NavigationStack { VStack { Text(verbatim: "Titelbild"); CoverPhoto(ids: [AssetID("no-such-photo")]) } })
        }, loading: 20)
        #expect(Self.rules(screen, "COVER").isSubset(of: [.covers, .loading]))
        #expect(screen.opening.covers.asked == 1 && screen.opening.covers.sharp == 0)
    }

    // MARK: The app's pages

    /// Every kind of page this library has once: it opens, shows something and is read.
    @Test func everyPageOpens() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("OwnerScreensTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try PassportFixture.modelWithMap(in: folder), all = OwnerPages.all(model), window = try #require(OwnerScreensWindow())
        defer { window.close() }
        var kinds = Set<OwnerScreen.Page>()
        for stop in all where kinds.insert(stop.page).inserted {
            let page = try #require(OwnerPages.page(stop, model)), begun = ContinuousClock.now
            var probe = OwnerScreenProbe(window) { true }
            probe.onCut = { look, screen in Self.keepsPicture(of: window.page, "\(stop.page.rawValue) \(look == .largest ? "largest" : "light") \(screen)") }
            let (opening, readings) = try #require(await probe.measure(page))
            window.empties()
            let screen = OwnerScreen(stop: stop, opened: Date(), build: "1", seconds: 1, opening: opening, readings: readings)
            print("OWNERSCREENS_PAGE \(stop.page.rawValue) \(begun.duration(to: .now)): \(Self.line(screen)) | \(screen.faults.map(\.rule.rawValue))")
            #expect(opening.shown != nil && opening.ready != nil && readings.count == 2 && readings.allSatisfy { $0.texts > 0 }, "\(stop.page)")
            // Its name waits unseen in the bar, on one line: no fault (`OwnerBarTitle`).
            if stop.page == .trip { Self.expectsNoCut(screen) }
            // Rows with a symbol: 16 texts were one letter and "…" with the largest letters (finding Z701).
            if [.settings, .selfTest].contains(stop.page) { #expect(readings.allSatisfy { $0.cuts.isEmpty }, "\(Self.line(screen))") }
        }
        try await wholeScene(model, window)
        #expect(kinds.isSuperset(of: [.start, .suggestions, .trip, .albums, .unsorted, .history, .search, .settings, .passport, .globe]), "\(kinds)")
    }

    /// "Only reported, counted" (Fuchs 29.11.2026; finding Z714, Mac proofs 52247219131 and 52253933137): with the largest letters a trip's page
    /// tells of one line that ends in "…" and that its picture does not show, in one of these two shapes (German, English). Any other cut text
    /// stays red, and from 4 January 2027 on this one too.
    private static func expectsNoCut(_ screen: OwnerScreen) {
        let known: Set = [OwnerScreen.Cut(lines: 1, letters: 14, width: 357, lineHeight: 63, screen: 1),
                          OwnerScreen.Cut(lines: 1, letters: 12, width: 340, lineHeight: 63, screen: 1)]
        let light = screen.readings.first?.cuts ?? [], largest = screen.readings.last?.cuts ?? []
        let isKnown = light.isEmpty && largest.count == 1 && known.isSuperset(of: largest)
        if isKnown { print("OWNERSCREENS_KNOWN Z714 \(line(screen))") }
        withKnownIssue("Z714: a trip's page tells of a cut line that its picture does not show", isIntermittent: true) {
            #expect(screen.readings.allSatisfy { $0.cuts.isEmpty }, "\(line(screen))")
        } when: {
            isKnown && Date() < Date(timeIntervalSince1970: 1_799_017_200)
        }
    }

    /// Only in a Mac proof: the pages with cut texts once more with the largest letters for the whole app, as in the settings of iOS, not only
    /// for the page. Cut there too, it is the page and not how the self-test opens it.
    private func wholeScene(_ model: AppModel, _ window: OwnerScreensWindow) async throws {
        guard FilmProofGate.isOn, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        scene.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        defer { scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self) }
        for stop in OwnerPages.all(model) where [.settings, .selfTest].contains(stop.page) {
            let page = try #require(OwnerPages.page(stop, model))
            let (opening, readings) = try #require(await OwnerScreenProbe(window) { true }.measure(page))
            window.empties()
            let screen = OwnerScreen(stop: stop, opened: Date(), build: "1", seconds: 1, opening: opening, readings: readings)
            print("OWNERSCREENS_WHOLE \(stop.page.rawValue): \(Self.line(screen))")
        }
    }

    /// Only in a Mac proof (`FilmProofGate`): the page with a cut text as a small picture in the log. Everything on it is made up.
    private static func keepsPicture(of page: UIView?, _ name: String) {
        guard FilmProofGate.isOn, let page else { return }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let picture = UIGraphicsImageRenderer(bounds: page.bounds, format: format).jpegData(withCompressionQuality: 0.3) { _ in
            page.drawHierarchy(in: page.bounds, afterScreenUpdates: false)
        }
        let name = name.replacingOccurrences(of: " ", with: "_")
        var rest = Substring(picture.base64EncodedString()), part = 0
        while !rest.isEmpty {
            part += 1
            print("OWNERPICTURE \(name) \(part) \(rest.prefix(3_000))")
            rest = rest.dropFirst(3_000)
        }
        print("OWNERPICTURE \(name) end \(part)")
    }

    /// The whole way: each page is kept as soon as it was read, a stop keeps what is left for the next time, and nothing of a page can be tapped.
    @Test func itGoesOnWhereItStopped() async throws {
        let name = "OwnerScreensTests-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let stops: [OwnerScreen.Stop] = [.init(page: .albums), .init(page: .search), .init(page: .history)]
        let first = OwnerScreens(defaults: defaults, build: "1")
        first.open(stops, page: { stop in
            if stop.page == .search { first.stop() }
            return Self.list { Text(verbatim: "Da") }
        })
        #expect(first.isOpen)
        while first.isOpen { try await Task.sleep(for: .milliseconds(100)) }
        #expect(first.kept.items.map(\.stop.page) == [.albums])

        let next = OwnerScreens(defaults: defaults, build: "1"), all = LockedBox(false)
        #expect(next.kept.left(of: stops.map(\.id)) == ["search", "history"])
        next.open(stops.suffix(2), page: { _ in Self.list { Text(verbatim: "Da") } }, done: { all.value = $0 })
        while next.isOpen { try await Task.sleep(for: .milliseconds(100)) }
        #expect(all.value && next.kept.left(of: stops.map(\.id)).isEmpty && UIApplication.shared.isIdleTimerDisabled == false)

        let window = try #require(OwnerScreensWindow())
        defer { window.close() }
        window.shows(Button { } label: { Text(verbatim: "Nie") }, largest: false)
        #expect(window.page?.isUserInteractionEnabled == false)
    }
}
#endif
