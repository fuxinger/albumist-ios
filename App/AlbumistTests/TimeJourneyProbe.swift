import QuartzCore
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistMap
@testable import Albumist

/// „Deine Zeitreise“ (A195, E30-143) as it runs over the start page, in the app's own tabs on the simulator's own screen: for the recording
/// of the Mac proof (mode film), so Fuchs sees the lights move. It says how evenly the pictures came (`SCREEN_FACT journey …`) and fails when
/// the show does not begin, does not end or does not find the card it lands on. The photos are the free ones of the film's proof
/// (`FilmProof/FOTOS.md`), the years and countries made up.
///
/// One of the picture tests, so that it never has the screen together with them.
extension ScreenImageTests {
    @Test(.enabled(if: FilmProofGate.isOn), arguments: [false, true])
    func theJourneyRunsOverTheStartPage(isDark: Bool) async throws { try await TimeJourneyProbe.play(isDark: isDark) }
}

@MainActor
enum TimeJourneyProbe {
    struct Year {
        var year: Int
        var place: TimeJourney.Place
        var photos: [String]
    }

    static let italy = TimeJourney.Place(german: "Italien", english: "Italy")
    static let years = [
        Year(year: 2016, place: .init(german: "Dänemark", english: "Denmark"), photos: ["kopenhagen", "siena", "lissabon-bica"]),
        Year(year: 2018, place: italy, photos: ["siena-dom", "montepulciano", "pienza", "montalcino", "asciano"]),
        Year(year: 2019, place: .init(german: "Frankreich", english: "France"), photos: ["paris", "florenz", "lissabon-gasse"]),
        Year(year: 2022, place: .init(german: "Portugal", english: "Portugal"),
             photos: ["lissabon-morgen", "lissabon-tram", "lissabon-abend", "lissabon-balkon"]),
        Year(year: 2025, place: italy, photos: ["san-quirico-zypressen", "san-gimignano", "florenz-ponte-vecchio", "monticchiello"]),
    ]
    /// Photos a year, as a library of 14,776 may have them.
    private static let perYear = [2014: 310, 2015: 620, 2016: 1_180, 2017: 890, 2018: 1_730, 2019: 2_050, 2020: 960, 2021: 1_240, 2022: 1_910,
                                  2023: 1_400, 2024: 1_120, 2025: 1_366]

    /// `begins`: before the show is seen, with the photos by their ids. `looks`: about twenty times a second until it is over.
    static func play(isDark: Bool, years: [Year] = Self.years, begins: (TimeJourneyShow, [AssetID: UIImage]) throws -> Void = { _, _ in },
                     looks: (TimeJourneyShow, UIWindow) -> Void = { _, _ in }) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("time-journey-\(UUID().uuidString)", isDirectory: true)
        let model = try PassportFixture.modelWithMap(in: folder), look = isDark ? "dark" : "light"
        let (stops, images) = try stops(of: years)
        let show = TimeJourneyShow(.firstAnalysis, pictures: JourneyPictures(source: { id, _ in
            images[id].map { .image($0, screenshot: false) } ?? .missing
        }))
        try begins(show, images)
        var ended = false
        show.onEnd = {
            ended = true
            model.timeJourney = nil
        }

        let window = UIWindow(windowScene: scene)
        window.overrideUserInterfaceStyle = isDark ? .dark : .light
        try showFound(in: model, width: window.bounds.width, scale: scene.traitCollection.displayScale)
        // As on a new iPhone: no shelf was ever drawn before this one, and the journey is on its way.
        CardShelfMetrics.lastShelfWidth = 0
        let store = TimeJourneyStore.shared
        TimeJourneyStore.shared = TimeJourneyStore(defaults: try #require(UserDefaults(suiteName: folder.lastPathComponent)), isAllowed: false)
        TimeJourneyStore.shared.becomes(.shown)
        // Light: as on a new iPhone, the journey first and the shelf under it. Dark: as after a Pause, over a page that stands there already.
        if !isDark { model.timeJourney = show }
        window.rootViewController = UIHostingController(rootView: ScreenTabs(selected: 0) { OverviewView() }.modifier(JourneyOverTheApp())
            .environment(model).environment(Purchases.shared))
        window.makeKeyAndVisible()
        defer {
            model.timeJourney = nil
            window.isHidden = true
            window.rootViewController = nil
            TimeJourneyStore.shared = store
            UserDefaults.standard.removePersistentDomain(forName: folder.lastPathComponent)
            try? FileManager.default.removeItem(at: folder)
        }

        if isDark {
            try await Task.sleep(for: .seconds(1.5))
            model.timeJourney = show
        }
        try await reads(show, stops: stops)
        #expect(await until(15) { show.moment.clock != nil }, "\(look): the flight did not begin")
        var looked = 240
        let isOver = await until(60) {
            looked += 1
            show.report(looked: looked)
            looks(show, window)
            return ended
        }
        #expect(isOver, "\(look): the show did not end")
        #expect(show.layout?.top == window.safeAreaInsets.top && window.safeAreaInsets.top > 0, "\(look): it stands under the clock")
        #expect(show.landsOn != nil, "\(look): it did not find the first trip's card at \(String(describing: show.firstCard))")
        print("SCREEN_FACT journey \(look): \(show.pace.line), still \(show.isStill), landed on \(String(describing: show.landsOn))")
        try? await Task.sleep(for: .seconds(2))
    }

    /// The library is read in about six seconds, then the first photos are looked at.
    private static func reads(_ show: TimeJourneyShow, stops: [TimeJourney.Stop]) async throws {
        let all = perYear.values.reduce(0, +)
        for part in 1...60 {
            show.report(read: all * part / 60, of: all)
            try await Task.sleep(for: .milliseconds(100))
        }
        show.request.onNews(JourneyNews(journey: TimeJourney(stops: stops), isOver: true, photosPerYear: perYear, looked: 240))
    }

    /// The years with their photos.
    private static func stops(of years: [Year]) throws -> ([TimeJourney.Stop], [AssetID: UIImage]) {
        var images: [AssetID: UIImage] = [:]
        let stops = try years.map { stop in
            let photos = try stop.photos.enumerated().map { number, name in
                let image = try #require(FilmProofTests.photo(named: name), "no photo \(name)"), id = AssetID("journey-\(stop.year)-\(number)")
                images[id] = image
                return TimeJourney.Photo(id: id, aspect: image.size.width / image.size.height)
            }
            return TimeJourney.Stop(year: stop.year, places: [stop.place], photos: photos)
        }
        return (stops, images)
    }

    /// The page as the show finds it: the first analysis runs, and „Schon gefunden“ shows the trips so far, each with a photo.
    private static func showFound(in model: AppModel, width: CGFloat, scale: CGFloat) throws {
        model.analysis.lastReport = nil
        model.analysis.isRunning = true
        (model.analysis.stage, model.analysis.completed, model.analysis.total) = (.content, 240, 14_776)
        model.analysisCounts = AppModel.AnalysisCounts(photos: 14_776, analyzed: 240)
        model.updateCard()
        // In the card's own size (`CardShelf`, `CoverPhoto`): the simulator's library is empty.
        let card = CardShelfMetrics.cardWidth(shelf: width, margin: Theme.Spacing.l, share: 0.72)
        let pixels = CGSize(width: card * scale, height: (card * 3 / 4).rounded(.up) * scale)
        // No larger than the card needs: the cache keeps few large ones, and the second round had none.
        let photos = try ["florenz", "lissabon-tram", "kopenhagen", "siena"].map { name in
            let photo = try #require(FilmProofTests.photo(named: name)), part = max(pixels.width / photo.size.width, pixels.height / photo.size.height)
            let size = CGSize(width: photo.size.width * part, height: photo.size.height * part), format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
        }
        for (trip, photo) in zip(model.proposals.filter { $0.kind == .trip }, photos) {
            for id in model.proposalCoverIDs(for: trip).prefix(2) { ThumbnailCache.shared.keepCover(photo, screenshot: false, for: id, pixels: pixels) }
        }
    }

    private static func until(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }
}
