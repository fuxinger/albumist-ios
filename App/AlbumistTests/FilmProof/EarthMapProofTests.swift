import MapKit
import MetalKit
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// Mac proof (E30-133, Fuchs 23.12.2026: „Mann muss viel weiter rein zoomen können“): Apple's real map over the globe, on the page as
/// the app shows it, over a made-up travel life (`PassportFixture`) with the free photos next to this file (`FOTOS.md`). It says how far
/// apart the two put the same places, how long the map takes until it is drawn while nobody sees it yet, and plays the way down and
/// back for the recording. Only in the Mac proof (`FilmProofGate`): it needs the network, and its pictures show Apple's map.
@MainActor
@Suite("Mac proof: Apple's map comes over the globe", .serialized, .enabled(if: FilmProofGate.isOn))
struct EarthMapProofTests {
    private static let florence = GeoCoordinate(latitude: 43.7696, longitude: 11.2558)
    /// Near the equator and far north the two could differ by how each makes the earth round.
    private static let places = [florence, GeoCoordinate(latitude: 64.1466, longitude: -21.9426), GeoCoordinate(latitude: 13.7563, longitude: 100.5018)]

    @Test(.timeLimit(.minutes(10))) func fromTheGlobeDownToAStreet() async throws {
        let stage = try await EarthMapProofStage.open()
        defer { stage.close() }
        try await theMapGetsReadyUnseen(stage)
        try await bothShowTheSame(stage)
        try await theFingersGoDownAndBack(stage)
        try await thePlacesOpenTheCard(stage)
        try await standsStill(stage, "dark", dark: true)
        try await theRestCanBeRead(stage)
        // The switch off: the earth stands there at once, and the map is gone.
        stage.app.settings.privacy.allowOnlineGeocoding = false
        try await stage.wait(1)
        #expect(stage.map == nil && stage.earth.landing == 0 && !stage.earth.hasMap)
        stage.mark("switch off: map \(stage.map == nil ? "gone" : "there") landing=\(stage.earth.landing)")
        stage.earth.motion.jump(to: stage.earth.motion.frame.trip(at: Self.florence, radius: stage.earth.motion.frame.closest))
        stage.earth.needsPicture()
        stage.mark("still words, switch off")
        try await stage.wait(2)
        #expect(stage.earth.isAtEnd)
    }

    /// The map is made and drawn under the globe, before anybody goes nearer.
    private func theMapGetsReadyUnseen(_ stage: EarthMapProofStage) async throws {
        let earth = stage.earth, trip = try #require(earth.trips.first { $0.places.count == 2 && $0.mainCountry == "IT" })
        stage.mark("before memory=\(FilmMemory.megabytes() ?? 0) MB")
        earth.select(trip.id)
        let gaps = EarthMapProofGaps(), began = Date()
        for _ in 0..<150 where !earth.hasMap { try await stage.wait(0.1) }
        stage.mark("ready=\(earth.hasMap) after=\(Int(Date().timeIntervalSince(began) * 1_000)) ms made=\(stage.map != nil) \(gaps.stop()) "
                   + "memory=\(FilmMemory.megabytes() ?? 0) MB")
        #expect(earth.hasMap, "the map is not drawn while it is out of sight")
        guard !earth.hasMap else { return }
        // Is it only that nobody sees it? With a trace of it in sight, once more.
        stage.map?.superview?.alpha = 0.02
        for _ in 0..<150 where !earth.hasMap { try await stage.wait(0.1) }
        stage.mark("with alpha 0.02 ready=\(earth.hasMap) after=\(Int(Date().timeIntervalSince(began) * 1_000)) ms")
        earth.mapChanged(isThere: true)
    }

    /// The same nine places, on the globe and on Apple's map.
    private func bothShowTheSame(_ stage: EarthMapProofStage) async throws {
        let earth = stage.earth, frame = earth.motion.frame
        stage.mark("frame \(frame) insets=\(stage.window.safeAreaInsets) margins=\(stage.map?.layoutMargins ?? .zero) map=\(stage.map?.bounds ?? .zero)")
        // The map turns only where its camera is nearer than 1,000 km (`EarthFrame.turning`).
        let middle = (frame.closest * frame.landed).squareRoot(), near = frame.radius(across: 900_000), turned = frame.radius(across: 140_000)
        for (index, place) in Self.places.enumerated() {
            for (radius, heading) in [(frame.closest * 1.01, 0), (middle, 0), (frame.landed, 0), (near, 0), (turned, 50), (frame.town, -120),
                                      (frame.street, 0.0)] {
                earth.motion.jump(to: .init(middle: place, radius: radius, heading: heading))
                earth.needsPicture()
                try await stage.wait(0.7)
                guard let away = stage.away() else { Issue.record("no map"); return }
                stage.mark("match place=\(index) wide=\(Int(frame.meters(radius) / 1_000)) km heading=\(Int(heading)) landing=\(earth.landing) \(away)")
                #expect(away.most < 2, "place \(index), \(Int(frame.meters(radius))) m wide, heading \(heading): \(away)")
            }
        }
        #expect(stage.linkIsReached(), "no finger reaches Apple's legal link")
    }

    /// The recording's part: a trip from near, down to the street in one hold, turned there, and all the way back.
    private func theFingersGoDownAndBack(_ stage: EarthMapProofStage) async throws {
        let earth = stage.earth, frame = earth.motion.frame, home = frame.trip(at: Self.florence)
        // Two fingers on the photo's foot: they go down to the town, not beside it into the sea.
        let finger = frame.view(of: home.middle, radius: home.radius).point(of: Self.florence).point
        earth.motion.jump(to: frame.trip(at: Self.florence))
        earth.needsPicture()
        try await stage.wait(2)
        for share in [0.25, 0.5, 0.75] {
            earth.motion.jump(to: frame.trip(at: Self.florence, radius: frame.closest * pow(frame.landed / frame.closest, share)))
            earth.needsPicture()
            stage.mark("still landing=\(earth.motion.landing)")
            try await stage.wait(2.6)
        }
        earth.motion.jump(to: frame.trip(at: Self.florence))
        earth.needsPicture()
        try await stage.wait(1)
        try await stage.pinch(to: frame.street * 4, at: finger, seconds: 7)
        #expect(earth.landing == 1 && stage.map != nil)
        try await stage.wait(2)
        try await stage.pinch(to: frame.town, turning: -1.2, at: finger, seconds: 3)
        #expect(earth.heading != 0)
        try await stage.wait(1.5)
        try await stage.pinch(to: frame.whole, at: finger, seconds: 6)
        #expect(earth.landing == 0 && earth.heading == 0)
        try await stage.wait(1.5)
    }

    /// Near, both places of the trip have their photo; one of them unfolds the card with its photos, and a card flies to its trip.
    private func thePlacesOpenTheCard(_ stage: EarthMapProofStage) async throws {
        let earth = stage.earth, frame = earth.motion.frame
        let trip = try #require(earth.trips.first { $0.places.count == 2 && $0.mainCountry == "IT" })
        let other = try #require(earth.trips.first { $0.mainCountry == "PT" })
        earth.select(trip.id, radius: frame.radius(across: 120_000))
        try await stage.wait(3)
        stage.markPins()
        // The lower one: the card would come up over it.
        let pin = try #require(earth.pins.pins.filter { $0.trip == trip.id }.max { $0.y < $1.y })
        stage.mark("tap place=\(pin.place ?? -1) foot=\(Int(pin.y)) current=\(pin.isCurrent)")
        if let id = earth.tap(atX: pin.x, y: pin.y - pin.lift) { earth.unfold(id) }
        try await stage.wait(3.5)
        let large = try #require(earth.pins.pins.first { $0.isCurrent })
        stage.mark("still card from=\(Int(earth.motion.frame.bottom)) estimated=\(Int(earth.motion.frame.unfolded().bottom)) foot=\(Int(large.y))")
        #expect(earth.isUnfolded && earth.chosenPlace == pin.place && earth.landing == 1)
        #expect(large.place == pin.place && earth.motion.frame.shows(large), "the tapped place is out of sight")
        earth.fold()
        try await stage.wait(1.5)
        stage.mark("flight to another trip")
        earth.select(other.id)
        try await stage.wait(4)
        #expect(earth.landing == 1 && earth.current == other.id)
        try await standsStill(stage, "light", dark: false)
    }

    private func standsStill(_ stage: EarthMapProofStage, _ name: String, dark: Bool) async throws {
        let earth = stage.earth, frame = earth.motion.frame
        stage.window.overrideUserInterfaceStyle = dark ? .dark : .light
        for radius in [frame.near, (frame.closest * frame.landed).squareRoot(), frame.landed, frame.radius(across: 900_000), frame.town, frame.street * 2] {
            earth.motion.jump(to: frame.trip(at: Self.florence, radius: radius))
            earth.needsPicture()
            stage.mark("still \(name) wide=\(Int(frame.meters(radius))) m landing=\(earth.motion.landing)")
            try await stage.wait(2.6)
        }
    }

    /// The buttons over the map at the largest text and with more contrast, and the words while the map is still on its way.
    private func theRestCanBeRead(_ stage: EarthMapProofStage) async throws {
        let earth = stage.earth
        for (name, size, contrast) in [("largest", UIContentSizeCategory.accessibilityExtraExtraExtraLarge, UIAccessibilityContrast.normal),
                                       ("contrast", .large, .high)] {
            stage.window.traitOverrides.preferredContentSizeCategory = size
            stage.window.traitOverrides.accessibilityContrast = contrast
            try await stage.wait(1)
            earth.motion.jump(to: earth.motion.frame.trip(at: Self.florence, radius: earth.motion.frame.street * 2))
            earth.needsPicture()
            stage.mark("still \(name), dark, on a street")
            try await stage.wait(2.6)
        }
        stage.window.traitOverrides.accessibilityContrast = .normal
        earth.mapChanged(isThere: false, atOnce: true)
        earth.motion.jump(to: earth.motion.frame.trip(at: Self.florence, radius: earth.motion.frame.closest))
        earth.needsPicture()
        // The map is made and has its pictures: it would be back at once.
        for _ in 0..<20 {
            earth.mapChanged(isThere: false, atOnce: true)
            earth.needsPicture()
            try await stage.wait(0.1)
        }
        stage.mark("still words, map on its way: \(earth.isAtEnd)")
    }
}
