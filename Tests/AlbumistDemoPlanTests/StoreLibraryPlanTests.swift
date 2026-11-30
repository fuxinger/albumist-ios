import Foundation
import Testing
import AlbumistCore
@testable import AlbumistDemoPlan

/// The App Store pictures' library (A83, Fuchs E30-14 of 1.12.2026): the free travel photos in
/// `design/store-photos/photos` and the plan `DemoLibrary.seed` writes them with
/// (`DemoLibraryPlan.storePlan`, `-AlbumistUITestStoreLibrary`). Every photo is in it once, with
/// a CC0 or public-domain licence on record, on the days of its trip and at a place of that trip.
@Suite("Store library plan")
struct StoreLibraryPlanTests {
    struct Licence: Decodable {
        var file: String
        var trip: String
        var licence: String
        var source: String
        var lat: Double?
        var lon: Double?
    }

    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "design/store-photos/photos")

    static func load() throws -> (licences: [Licence], photos: [DemoLibraryPlan.StorePhoto]) {
        let data = try Data(contentsOf: folder.appending(path: "LICENSES.json"))
        return (try JSONDecoder().decode([Licence].self, from: data),
                try JSONDecoder().decode([DemoLibraryPlan.StorePhoto].self, from: data))
    }

    @Test func everyPhotoHasAFreeLicenceOnRecord() throws {
        let (licences, _) = try Self.load()
        #expect(licences.count >= 140)
        #expect(Set(licences.map(\.file)).count == licences.count)
        for entry in licences {
            #expect(["CC0", "Public domain"].contains(entry.licence), "\(entry.file): \(entry.licence)")
            #expect(entry.source.hasPrefix("https://commons.wikimedia.org/wiki/File:"), "\(entry.file)")
            #expect(entry.file == entry.file.lowercased() && entry.file.hasSuffix(".jpg") && entry.file.hasPrefix(entry.trip + "-"))
        }
    }

    @Test func thePlanHasEveryPhotoOnceAndNothingElse() throws {
        let (_, photos) = try Self.load()
        let known = Set(DemoLibraryPlan.storeTrips.map(\.name) + [DemoLibraryPlan.storeHome])
        // A photo of an unknown trip would be left out without a word.
        for photo in photos { #expect(known.contains(photo.trip), "\(photo.file): trip \(photo.trip)") }
        let plan = DemoLibraryPlan.storePlan(photos).photos
        let files = plan.compactMap(\.file)
        #expect(files.sorted() == photos.map(\.file).sorted())
        #expect(plan.count == photos.count + DemoLibraryPlan.screenshots.count + DemoLibraryPlan.documents.count)
        #expect(plan.map(\.name) == plan.indices.map { DemoLibraryPlan.name(number: 1001 + $0, of: plan[$0].spec) })
        // The same plan every time.
        #expect(DemoLibraryPlan.storePlan(photos).photos.map(\.spec.date) == plan.map(\.spec.date))
        // Each trip has enough photos to show; the six big ones are suggested as trips (at least 10).
        for trip in DemoLibraryPlan.storeTrips {
            let count = photos.filter { $0.trip == trip.name }.count
            #expect(count >= (trip.days >= 5 ? 15 : 6), "\(trip.name): \(count) photos")
        }
    }

    @Test func eachPhotoIsOnTheDaysAndAtAPlaceOfItsTrip() throws {
        let (_, photos) = try Self.load()
        let plan = DemoLibraryPlan.storePlan(photos).photos
        let tripOf = Dictionary(uniqueKeysWithValues: photos.map { ($0.file, $0.trip) })
        var windows: [(String, Date, Date)] = []
        for trip in DemoLibraryPlan.storeTrips {
            let start = DemoLibraryPlan.date(trip.year, trip.month, trip.day, hour: 0, minute: 0)
            let end = DemoLibraryPlan.date(trip.year, trip.month, trip.day, plusDays: trip.days, hour: 0, minute: 0)
            windows.append((trip.name, start, end))
            for planned in plan where planned.file.flatMap({ tripOf[$0] }) == trip.name {
                guard case let .photo(spot, _, date) = planned.spec else { Issue.record("\(planned.name) is no photo"); continue }
                #expect(date >= start && date < end, "\(planned.file ?? ""): \(date)")
                #expect(DemoLibraryPlan.kilometres(spot, trip.spot) <= trip.radius, "\(planned.file ?? "")")
            }
        }
        // No two trips share a day.
        let sorted = windows.sorted { $0.1 < $1.1 }
        for (a, b) in zip(sorted, sorted.dropFirst()) { #expect(a.2 <= b.1, "\(a.0) and \(b.0) overlap") }
        // Everyday life is at home and never on a trip's day.
        for planned in plan where planned.file.flatMap({ tripOf[$0] }) == DemoLibraryPlan.storeHome {
            guard case let .photo(spot, _, date) = planned.spec else { continue }
            #expect(DemoLibraryPlan.kilometres(spot, DemoLibraryPlan.home) <= 80)
            #expect(!windows.contains { date >= $0.1 && date < $0.2 }, "\(planned.file ?? "") on a trip's day")
        }
    }

    @Test func ownPlacesFarFromTheTripAreNotTaken() {
        let reykjavik = DemoLibraryPlan.Spot(lat: 64.1466, lon: -21.9426)
        let far = DemoLibraryPlan.StorePhoto(file: "island-99.jpg", trip: "island", lat: 48.1, lon: 11.5)
        let near = DemoLibraryPlan.StorePhoto(file: "island-98.jpg", trip: "island", lat: 63.4186, lon: -19.006)
        let none = DemoLibraryPlan.StorePhoto(file: "island-97.jpg", trip: "island", lat: nil, lon: nil)
        #expect(DemoLibraryPlan.storeSpot(far, near: reykjavik, radius: 450).lat == reykjavik.lat)
        #expect(DemoLibraryPlan.storeSpot(near, near: reykjavik, radius: 450).lat == 63.4186)
        #expect(DemoLibraryPlan.storeSpot(none, near: reykjavik, radius: 450).lon == reykjavik.lon)
        #expect(abs(DemoLibraryPlan.kilometres(reykjavik, DemoLibraryPlan.Spot(lat: 63.4186, lon: -19.006)) - 165.4) < 1)
    }

    /// The fixed analysis results (`-AlbumistUITestAnalysedLibrary`) work for the store library too:
    /// the table of its plan covers exactly what the seed writes.
    @Test func theFixedResultsCoverTheStoreLibrary() throws {
        let (_, photos) = try Self.load()
        let plan = DemoLibraryPlan.storePlan(photos).photos
        let table = DemoLibraryPlan.analysisTable(plan)
        let written = plan.map { DemoLibraryPlanTests.written($0) }
        #expect(table.entries.count == plan.count)
        #expect(table.coverage(of: written) == nil)
        for asset in written { #expect(DemoAnalysis.looksLikeDemoPhoto(asset)) }
    }
}
