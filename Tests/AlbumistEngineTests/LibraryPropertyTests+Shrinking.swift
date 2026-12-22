import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// A148: a red property makes its library smaller and reports it, as text and as JSON.
extension LibraryPropertyTests {
    /// Checks one property on the library of a seed. A red one is made smaller first (`Shrinker`), then reported with
    /// the small library, and written as JSON to `ALBUMIST_PROPERTY_FINDINGS` when that folder is set (campaigns keep
    /// it; the libraries are made up, no real photo is in them). `library`: another library than the seed's
    /// (`LibraryKindTests`), with `again` as the way to run it once more.
    static func expect(seed: Int, _ property: String, suite: String = "LibraryPropertyTests", library: Library? = nil,
                       again: String? = nil, _ check: @escaping (Library) async throws -> String?) async throws {
        let library = library ?? RandomLibraryTests.library(seed: seed)
        guard let violation = try await check(library) else { return }
        var shrinker = Shrinker(check: check, library: library, violation: violation)
        try await shrinker.run()
        let rerun = again ?? "ALBUMIST_PROPERTY_FIRST_SEED=\(seed) ALBUMIST_PROPERTY_SEEDS=1 swift test --filter \(suite)"
        Issue.record(Comment(rawValue: """
            \(property): \(violation). \(library.description)
            Smallest library still red after \(shrinker.checks) checks: \(shrinker.violation)
            \(shrinker.library.summary)
            Again: \(rerun)
            """))
        if let folder = ProcessInfo.processInfo.environment["ALBUMIST_PROPERTY_FINDINGS"] {
            let finding = Finding(seed: seed, property: property, violation: violation, small: shrinker)
            let name = property.prefix { $0 != "(" && $0 != "," }.lowercased().split(separator: " ").joined(separator: "-")
            try finding.json().write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(seed).json"))
        }
    }

    /// Makes a red library smaller while the property stays red: whole trips with their photos first, then the
    /// user's albums, then photos in ever smaller pieces (halves, quarters, ... single photos). Within a budget of
    /// checks and time (`ALBUMIST_PROPERTY_SHRINK_SECONDS`, 300 by default), so that a red case never holds a run long.
    struct Shrinker {
        let check: (Library) async throws -> String?
        private(set) var library: Library
        private(set) var violation: String
        private(set) var checks = 0
        let maximumChecks = 400
        let deadline: ContinuousClock.Instant

        init(check: @escaping (Library) async throws -> String?, library: Library, violation: String) {
            self.check = check
            self.library = library
            self.violation = violation
            let seconds = ProcessInfo.processInfo.environment["ALBUMIST_PROPERTY_SHRINK_SECONDS"].flatMap(Int.init) ?? 300
            deadline = .now + .seconds(seconds)
        }

        var spent: Bool { checks >= maximumChecks || ContinuousClock.now >= deadline }

        /// Takes the smaller library when the property is still red for it.
        mutating func attempt(_ smaller: Library) async throws -> Bool {
            guard !spent else { return false }
            checks += 1
            guard let found = try await check(smaller) else { return false }
            library = smaller
            violation = found
            return true
        }

        mutating func run() async throws {
            var index = 0
            while index < library.trips.count, !spent {
                if !(try await attempt(library.removing(Set(library.trips[index].photos)))) { index += 1 }
            }
            index = 0
            while index < library.albums.count, !spent {
                var smaller = library
                smaller.albums.remove(at: index)
                if !(try await attempt(smaller)) { index += 1 }
            }
            var pieces = 2
            while !spent, pieces <= library.assets.count {
                var removed = false
                for piece in Self.split(library.assets.map(\.id), into: pieces) where !spent {
                    if try await attempt(library.removing(Set(piece))) {
                        removed = true
                        break
                    }
                }
                if !removed { pieces *= 2 }
            }
        }

        /// `ids` in `count` pieces of nearly the same size, in their order (photos of a day stay together).
        static func split(_ ids: [AssetID], into count: Int) -> [[AssetID]] {
            let size = (ids.count + count - 1) / max(1, count)
            return stride(from: 0, to: ids.count, by: max(1, size)).map { Array(ids[$0..<min($0 + size, ids.count)]) }
        }
    }

    /// A photo of a red case, as the JSON names it: its own made-up id, date, place and whether it is a screenshot.
    struct FindingPhoto: Encodable {
        var id: String
        var date: String?
        var latitude: Double?
        var longitude: Double?
        var screenshot: Bool
    }

    /// A planned trip of a red case.
    struct FindingTrip: Encodable {
        var start: String
        var days: Int
        var photos: [String]
    }

    /// An album of the user in a red case.
    struct FindingAlbum: Encodable {
        var id: String
        var photos: [String]
    }

    /// A red case as JSON, for a regression test or the reference (format `albumist-a148-finding/1`).
    struct Finding: Encodable {
        var schema = "albumist-a148-finding/1"
        var seed: Int
        var property: String
        var violation: String
        var smallViolation: String
        var photos: [FindingPhoto]
        var trips: [FindingTrip]
        var albums: [FindingAlbum]

        init(seed: Int, property: String, violation: String, small: Shrinker) {
            self.seed = seed
            self.property = property
            self.violation = violation
            smallViolation = small.violation
            let stamp = ISO8601DateFormatter()
            photos = small.library.assets.map { asset in
                FindingPhoto(id: asset.id.rawValue, date: asset.creationDate.map(stamp.string(from:)), latitude: asset.location?.latitude,
                      longitude: asset.location?.longitude, screenshot: asset.subtypes.contains(.screenshot))
            }
            trips = small.library.trips.map {
                FindingTrip(start: RandomLibraryTests.iso($0.start), days: $0.days, photos: $0.photos.map(\.rawValue))
            }
            albums = small.library.albums.map { FindingAlbum(id: $0.id.rawValue, photos: $0.assetIDs.map(\.rawValue).sorted()) }
        }

        func json() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(self)
        }
    }
}

extension RandomLibraryTests.Library {
    /// The library without these photos: out of the trips (a trip without photos goes) and out of the albums.
    func removing(_ ids: Set<AssetID>) -> Self {
        var smaller = self
        smaller.assets.removeAll { ids.contains($0.id) }
        smaller.trips = trips.compactMap { trip in
            var trip = trip
            trip.photos.removeAll { ids.contains($0) }
            return trip.photos.isEmpty ? nil : trip
        }
        smaller.albums = albums.map { album in
            var album = album
            album.assetIDs.subtract(ids)
            return album
        }
        smaller.description = "\(smaller.assets.count) photos, \(smaller.trips.count) trips, \(smaller.albums.count) albums"
        return smaller
    }

    /// The photos in a few lines: how many on which day at which place (made-up places, rounded), the trips and the
    /// albums. At most 40 lines.
    var summary: String {
        let stamp = DateFormatter()
        stamp.calendar = Fixture.calendar
        stamp.timeZone = Fixture.utc
        stamp.dateFormat = "yyyy-MM-dd HH:mm"
        var lines: [String] = []
        var counts: [String: Int] = [:]
        for asset in assets {
            let place = asset.location.map { String(format: "%.2f,%.2f", $0.latitude, $0.longitude) } ?? "no place"
            let kind = asset.subtypes.contains(.screenshot) ? " screenshot" : ""
            let key = "\(asset.creationDate.map(stamp.string(from:)) ?? "no date") \(place)\(kind)"
            if counts[key] == nil { lines.append(key) }
            counts[key, default: 0] += 1
        }
        var text = lines.prefix(40).map { counts[$0, default: 1] > 1 ? "\($0) ×\(counts[$0, default: 1])" : $0 }
        if lines.count > 40 { text.append("… \(lines.count - 40) more") }
        text += trips.map { "trip from \(RandomLibraryTests.iso($0.start)), \($0.days) days, \($0.photos.count) photos" }
        text += albums.map { "album \($0.id.rawValue) with \($0.assetIDs.count) photos" }
        return "\(description)\n" + text.joined(separator: "\n")
    }
}
