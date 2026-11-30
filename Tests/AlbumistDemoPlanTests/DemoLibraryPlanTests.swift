import Foundation
import Testing
import AlbumistCore
@testable import AlbumistDemoPlan

/// The fixed analysis results of the UI tests (`DemoAnalysis`, rebuild stage S4) against what
/// `DemoLibrary.seed` writes: the plan here is the very file the app's seed writes from
/// (`App/Albumist/Platform/DemoLibraryPlan.swift`), so a change to the demo library that the
/// table does not follow is red on Linux (second review round 1, finding 1).
@Suite("Demo library plan and the fixed results' table")
struct DemoLibraryPlanTests {
    static let plan = DemoLibraryPlan.plan().photos
    static let table = DemoLibraryPlan.analysisTable(plan)

    /// A photo as the seed writes it into Photos (`DemoLibrary.save`): its name, date and, for a
    /// trip photo or one at home, a place near its spot.
    static func written(_ planned: DemoLibraryPlan.Planned, named: Bool = true) -> AssetSnapshot {
        let location: GeoCoordinate?
        if case let .photo(spot, _, _) = planned.spec { location = GeoCoordinate(latitude: spot.lat, longitude: spot.lon) } else { location = nil }
        return AssetSnapshot(id: AssetID(planned.name), creationDate: planned.spec.date, location: location,
                             originalFilename: named ? planned.name : nil)
    }

    @Test func thePlanIsTheDemoLibrary() {
        let trips = DemoLibraryPlan.trips.reduce(0) { $0 + $1.photos }
        // `DemoLibrary.expectedCount` without the video.
        #expect(Self.plan.count == trips + 45 + 12 + DemoLibraryPlan.screenshots.count + DemoLibraryPlan.documents.count)
        #expect(Self.plan.count == 240)
        #expect(Self.plan.map(\.name) == Self.plan.indices.map { DemoLibraryPlan.name(number: 1001 + $0, of: Self.plan[$0].spec) })
        #expect(Set(Self.plan.map(\.name)).count == Self.plan.count)
        // The same plan every time, and the generator goes on where the plan left it.
        let again = DemoLibraryPlan.plan()
        #expect(again.photos.map(\.name) == Self.plan.map(\.name))
        #expect(again.photos.map(\.spec.date) == Self.plan.map(\.spec.date))
    }

    @Test func theTableHasEveryPhotoTheSeedWritesAndNothingElse() throws {
        #expect(Self.table.entries.count == Self.plan.count)
        for (index, planned) in Self.plan.enumerated() {
            let entry = Self.table.entries[index]
            #expect(entry.index == index && entry.name == planned.name && entry.date == planned.spec.date)
            switch (planned.spec, entry.kind) {
            case (.photo, .photo): break
            case let (.screenshot(lines, _), .screenshot(fixed)): #expect(lines == fixed)
            case let (.document(lines, _), .document(fixed)): #expect(lines == fixed)
            default: Issue.record("\(planned.name): the table has another kind")
            }
        }
        // Every written photo finds its own entry, with its name and without one (a read without
        // file details decides by date and place alone).
        for (index, planned) in Self.plan.enumerated() {
            #expect(Self.table.entry(for: Self.written(planned))?.index == index, "\(planned.name)")
            #expect(Self.table.entry(for: Self.written(planned, named: false))?.index == index, "\(planned.name) without its name")
            #expect(DemoAnalysis.looksLikeDemoPhoto(Self.written(planned)))
        }
        // The library as the seed writes it covers the table exactly.
        #expect(Self.table.coverage(of: Self.plan.map { Self.written($0) }) == nil)
    }

    /// A seed and a table that drifted apart are refused, never silently analysed with Vision.
    @Test func aDriftBetweenSeedAndTableIsRefused() throws {
        let written = Self.plan.map { Self.written($0) }
        // One photo less in Photos.
        #expect(Self.table.coverage(of: Array(written.dropLast())) == .incomplete(found: 239, expected: 240))
        // A photo the seed wrote at another time: its name is a demo name, its entry is not there.
        var moved = written
        moved[5].creationDate = moved[5].creationDate?.addingTimeInterval(3600)
        #expect(Self.table.coverage(of: moved) == .unmatchedDemoPhoto(name: Self.plan[5].name))
        #expect(Self.table.required(for: moved[5]).map { if case .failure = $0 { true } else { false } } == true)
        // A photo past the table's end (a seed that writes more).
        var more = written
        more.append(AssetSnapshot(id: "extra", creationDate: Date(timeIntervalSince1970: 0), location: written[0].location,
                                  originalFilename: "IMG_1241.JPG"))
        #expect(Self.table.coverage(of: more) == .unmatchedDemoPhoto(name: "IMG_1241.JPG"))
        // The simulator's own photos and a large library's are not demo photos: Vision, no refusal.
        for name in ["IMG_0001.JPG", "IMG_0006.HEIC", "IMG_20001.JPG", "IMG_2000.MOV", "Albumist-Beispiel-001.jpg"] {
            let other = AssetSnapshot(id: AssetID(name), creationDate: Date(timeIntervalSince1970: 0), originalFilename: name)
            #expect(!DemoAnalysis.looksLikeDemoPhoto(other), "\(name)")
            #expect(Self.table.required(for: other) == nil, "\(name)")
        }
    }

    /// The stamp of this plan's results is accepted; one from a plan with a changed photo is not.
    @Test func theStampFollowsThePlan() throws {
        let stamp = DemoAnalysis.Stamp(table: Self.table).encoded()
        #expect(try DemoAnalysis.verify(stored: stamp, against: Self.table).get() != nil)
        var changed = Self.plan
        changed[0].spec = .photo(DemoLibraryPlan.home, spread: 0.03, date: changed[0].spec.date.addingTimeInterval(60))
        let refused = DemoAnalysis.verify(stored: stamp, against: DemoLibraryPlan.analysisTable(changed))
        if case .success = refused { Issue.record("a stamp of another plan was accepted") }
    }
}
