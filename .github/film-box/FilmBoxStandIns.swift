import AVFoundation
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

// What the trip film asks of the rest of the app, as far as a film with given photos needs it. Whatever draws a pixel comes
// from the app itself (`film_box.py`, `PIECES`); here is only what a recording never uses: the photo library, the purchase,
// the start page's offer, the UI runs' geometry watch, and XCTest's few names in the probes.

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    func cover(for id: AssetID, pixels: CGSize) async -> CoverFetch { .missing }
}

/// The album's sample films are given (`TravelBookRequest.Given.films`).
enum PhotoMotion {
    struct Found: @unchecked Sendable {
        let film: AVAsset
        let isLivePhoto: Bool
    }

    @MainActor
    static func load(_ id: AssetID) async -> Found? { nil }

    static func done(_ found: Found) {}
}

/// The box's films are silent (E30-146): their requests have no sound (`FilmRequest.sound`), and nothing is listened to.
@MainActor
enum LiveAudio {
    static let isReady = false
    static func prepare() {}
    static func settled() async {}
}

enum FilmSoundListener {
    struct Answer: Sendable {
        var samples: [Float]?
        var listened = 0
        var refused: [FilmOwnSound.Refusal: Int] = [:]
    }

    static var obstacle: String? { "film box" }
    static func listen(to stop: FilmSoundTrip.Stop, at place: GeoCoordinate, wanted: Double) async -> Answer { Answer() }
}

@MainActor
final class Purchases {
    static let shared = Purchases()

    func claimFilm(_ trip: FilmTrip, in trips: FilmTrips) {}
}

@MainActor
final class FilmOfferStore {
    static let shared = FilmOfferStore()

    func filmPlayed() {}
}

/// Nor the app behind the film: without it no trip can be shared as a picture (A68), and the closing titles stand as before.
@MainActor @Observable
final class AppModel {}

struct TripShareSheet: View {
    var trip: AlbumistID
    var body: some View { EmptyView() }
}

enum SheetSize { case page }

extension View {
    func sheetSize(_ size: SheetSize) -> some View { self }
}

/// The box has no globe that would hold memory under the film.
@MainActor
enum EarthRenderer {
    static let megabytes = 0
    static func makeRoom() {}
}

/// Nor a report of what the app did as iOS ended it.
@MainActor
final class AppStateReporter {
    static let shared = AppStateReporter()

    /// A film that is played again keeps what the one before it had, as in the app (`TripFlightView.leave`).
    struct States {
        var films = 0
        var showsAFilm: Bool { films > 0 }
    }
    private(set) var states = States()

    func film(appears: Bool) { states.films = max(0, states.films + (appears ? 1 : -1)) }
}

/// Nor the self-test that plays every film (`OwnerFilms`): no film of the box has one watching.
@MainActor
final class OwnerFilmWatch {
    func plays(_ player: FilmPlayer) {}
    func ended(_ film: FilmMeasurement) {}
}

@MainActor
enum GeometryCycleWatch {
    static func note(_ site: StaticString, _ value: some Equatable) {}

    nonisolated static func noteTransform<Value: Equatable>(_ site: StaticString, _ value: Value) -> Value { value }
}

@MainActor
enum FilmBoxChecks {
    static var failures: [String] = []
}

@MainActor
class XCTestCase {}

struct XCTSkip: Error {
    let reason: String

    init(_ reason: String) { self.reason = reason }
}

struct FilmBoxMissing: Error {
    let line: UInt
}

func XCTUnwrap<Value>(_ value: Value?, _ message: String = "", line: UInt = #line) throws -> Value {
    guard let value else { throw FilmBoxMissing(line: line) }
    return value
}

@MainActor
func XCTAssertEqual<Value: Equatable>(_ first: Value, _ second: Value, _ message: String = "", line: UInt = #line) {
    if first != second { FilmBoxChecks.failures.append("line \(line): \(first) is not \(second) \(message)") }
}
