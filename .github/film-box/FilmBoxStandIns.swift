import AVFoundation
import SwiftUI
import UIKit
import AlbumistCore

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
