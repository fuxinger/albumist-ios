import CoreGraphics
import Foundation
import MapKit
import Testing
import UIKit
@testable import Albumist
import AlbumistCore
import AlbumistMap

/// Film review of 4.12.2026, P31: Apple's logo and legal link stay clear of the light line (`FilmMap.attributionFrames`,
/// `FilmLightView.keepClear`), also when MapKit's own views are not found (a new iOS names them differently) or are not
/// laid out yet (the first search runs in `FilmPlayer.init`, before the map is in a window). Only on the Mac (MapKit), and
/// only in the Mac proof, as the other probes here (`FilmProofGate`).
@MainActor
@Suite("Film review 4.12.2026: Apple's logo and legal link stay clear", .enabled(if: FilmProofGate.isOn))
struct FilmAttributionTests {
    /// The iPhone 18 Pro's screen in points (CLAUDE.md, „Zielgeräte und iOS“).
    static let size = CGSize(width: 402, height: 874)

    static func map() -> FilmMap {
        let stops = FilmProofTests.stops
        // The new film's light line (E30-42): today's film has the map's own line, over which the map keeps its logo free.
        let flight = TripFlight(stops: stops, home: nil, lens: FilmLens(width: size.width, height: size.height), edition: .journey)
        let pictures = FilmPictures(ids: stops.map { _ in [AssetID]() }, pixels: size, given: [UIImage?](repeating: nil, count: stops.count))
        return FilmMap(flight: flight, supports: flight.lightSupports(), pictures: pictures, size: size)
    }

    /// Before the map is in a window (as at the first search): whatever the search finds, something at the bottom is
    /// kept clear; nothing found gives the fallback strip over the bottom safe area.
    @Test func theLineAlwaysKeepsOffTheBottom() {
        let map = Self.map()
        map.view.frame = CGRect(origin: .zero, size: Self.size)
        let frames = map.attributionFrames(map.attributionSubframes())
        print("FILM_ATTRIBUTION unlaid=\(frames)")
        #expect(!frames.isEmpty, "nothing kept clear: the light line may run over Apple's logo and legal link")
    }

    /// In a window and laid out, the search finds the logo and the legal link at the bottom of the map. Before the window
    /// it may find other frames or none, which is why the search goes on every half second (a fix that stopped after the
    /// first find would keep those).
    @Test func theLogoAndLegalLinkAreFoundInTheWindow() async throws {
        let map = Self.map()
        let before = map.attributionFrames(map.attributionSubframes())
        let window = UIWindow(frame: CGRect(origin: .zero, size: Self.size))
        window.addSubview(map.view)
        window.isHidden = false
        map.view.layoutIfNeeded()
        try await Task.sleep(for: .seconds(1))
        let after = map.attributionFrames(map.attributionSubframes())
        print("FILM_ATTRIBUTION before=\(before) after=\(after) same=\(before == after)")
        #expect(!after.isEmpty, "in the window nothing found")
        #expect(after.allSatisfy { $0.minY > Self.size.height * 0.75 }, "not at the bottom: \(after)")
        window.isHidden = true
    }
}
