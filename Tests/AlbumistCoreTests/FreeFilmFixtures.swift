import Foundation
@testable import AlbumistCore

/// The iPhones' marks in the tests of the free films (`FreeFilmLedger.Slot.device`).
enum FilmDevice {
    static let here = "device-here"
    static let newPhone = "device-new"
}

/// The trips and taps the tests of the free films share (E30-21): `FreeFilmsTests`,
/// `FreeFilmRecognitionTests` and `FreeFilmHistoryTests`.
protocol FilmFixtures {}

extension FilmFixtures {
    static var here: String { FilmDevice.here }
    static var newPhone: String { FilmDevice.newPhone }

    /// A trip of `count` photos named `name-0`, `name-1`, …; its id as the analysis makes it, the
    /// hash of its first photo (`TripDetector`).
    static func trip(_ name: String, _ count: Int = 20, sample: Bool = false) -> FilmTrip {
        trip(name, photos: (0..<count).map { "\(name)-\($0)" }, sample: sample)
    }

    static func trip(_ name: String, photos: [String], id: AlbumistID? = nil, sample: Bool = false) -> FilmTrip {
        FilmTrip(id: id ?? .stable("trip", photos[0]), assets: photos.map { AssetID($0) }, isSample: sample)
    }

    /// Plays `trips` one after the other on this iPhone without the unlock.
    static func played(_ trips: [FilmTrip], among all: [FilmTrip]? = nil) -> FreeFilmLedger {
        var ledger = FreeFilmLedger()
        _ = ledger.taps(trips, in: FilmTrips(all ?? trips))
        return ledger
    }

    /// `count` times the same decision, to compare with what `taps` returned.
    static func each(_ decision: FilmDecision, _ count: Int) -> [FilmDecision] {
        Array(repeating: decision, count: count)
    }
}

extension FreeFilmLedger {
    /// Taps "Abspielen" on each of `trips` in turn, all in the same analysis, and returns what
    /// each tap did (`#expect` cannot call a mutating method itself).
    mutating func taps(_ trips: [FilmTrip], in shelf: FilmTrips, device: String? = FilmDevice.here,
                       purchase: PurchaseState = .locked) -> [FilmDecision] {
        trips.map { admit($0, in: shelf, device: device, purchase: purchase) }
    }

    /// Taps each of `trips` in turn on this iPhone without the unlock, each in an analysis that
    /// holds only that trip.
    mutating func tapsAlone(_ trips: [FilmTrip]) -> [FilmDecision] {
        trips.map { admit($0, in: FilmTrips([$0]), device: FilmDevice.here, purchase: .locked) }
    }
}
