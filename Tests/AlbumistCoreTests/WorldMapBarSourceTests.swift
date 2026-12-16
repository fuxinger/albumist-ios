import Foundation
import Testing
import AlbumistTestSupport

/// The bar over the map offers "Alle Reisen" only when it has something to do (Fuchs' iPhone, 16.12.2026, Z246: "Was
/// genau macht der Button deine Welt? Der führt zu nichts"). Before, "Deine Welt" stood in the middle of the bar at all
/// times, looked like the map's title, and at all trips did nothing one could see. The gap: no test looked whether the
/// bar's button did anything. The screen is `WorldMapUITests.worldMap` (gone at all trips, there with a trip chosen,
/// gone again after its tap) and `sheetKeepsItsEdge` (there after a move by hand); this checks the app's wiring on Linux.
@Suite("The map's bar offers all trips only when there is something to go back from")
struct WorldMapBarSourceTests {
    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    /// "Alle Reisen" stands in `if showsAll`, named for what it shows, never under Apple's 44 points, and as tall as the
    /// close button, so the bar keeps its height (the map frames below it) when the button comes and goes.
    @Test func theBarShowsAllTripsOnlyWhenAsked() throws {
        let bar = try Self.code("App/Albumist/Map/World/WorldMapTopBar.swift")
        let shown = try #require(AppSource.body(of: ["var body", "if showsAll"], in: bar))
        #expect(shown.contains(#".accessibilityIdentifier("worldmap.all")"#), "\(shown)")
        #expect(shown.contains(#"Label("Alle Reisen", systemImage: "globe.europe.africa")"#), "\(shown)")
        #expect(shown.contains(".frame(minHeight: side)"), "\(shown)")
        #expect(!bar.contains(#""Deine Welt""#), "the bar's button looked like the map's title")
        #expect(bar.contains("private var side: CGFloat { max(44, buttonSide) }"))
        let body = try #require(AppSource.body(of: "var body", in: bar))
        #expect(body.contains(#"Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: side, height: side)"#), "\(body)")
        // Two buttons: close, and "Alle Reisen" (above, inside `if showsAll`).
        #expect(AppSource.calls(of: "accessibilityIdentifier(", in: body).count == 2, "\(body)")
        #expect(body.contains(#".accessibilityIdentifier("worldmap.close")"#), "\(body)")
    }

    /// The map offers it while the sheet shows a choice, after any move of its own (a trip, a country, a place, a zoom)
    /// and after a move by hand; only `showAll` comes back to all trips, and only when the map moved.
    @Test func theMapSaysWhenThereIsSomethingToGoBackFrom() throws {
        let view = try Self.code("App/Albumist/Map/World/WorldMapView.swift")
        let shows = try #require(AppSource.body(of: "private var showsAllTrips: Bool", in: view))
        #expect(shows.filter { !$0.isWhitespace } == "{selection!=.home||!framedAll||position.positionedByUser}", "\(shows)")
        #expect(view.contains("WorldMapTopBar(showsAll: showsAllTrips, onClose:"))
        let show = try #require(AppSource.body(of: "private func show(", in: view))
        let guarded = try #require(show.range(of: "else { return false }"))
        let left = try #require(show.range(of: "framedAll = false"))
        let moved = try #require(show.range(of: "position = camera"))
        #expect(guarded.upperBound <= left.lowerBound && left.upperBound <= moved.lowerBound, "\(show)")
        let all = try #require(AppSource.body(of: "private func showAll", in: view))
        #expect(all.filter { !$0.isWhitespace }.hasSuffix("animated:animated){framedAll=true}}"), "\(all)")
        // No other place says the map shows all trips, or that it left them.
        #expect(view.components(separatedBy: "framedAll = true").count - 1 == 2, "the state's start and `showAll`")
        #expect(view.components(separatedBy: "framedAll = false").count - 1 == 1, "`show`")
        #expect(view.contains("@State private var framedAll = true"))
    }
}
