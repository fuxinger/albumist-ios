import Foundation
import SwiftUI
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// "Selbsttest" in the settings (A157, E30-112) in each of its states, in the suite "Screen images" (serialized: one window
/// drawn at a time): the pictures of the PR (`PREVIEW_JPEG screen-selfcheck-…`), checked as every screen.
extension ScreenImageTests {
    enum SelfCheckState: String, CaseIterable {
        case first, fine, hints, early, trip, future, fault, never

        /// How many of the five lines have a tick, where the page shows them.
        var ticks: Int? {
            switch self {
            case .first, .fault: 4
            case .fine: 5
            case .never: 0
            case .hints, .early, .trip, .future: nil
            }
        }

        /// What only this state shows.
        var expected: [String] {
            switch self {
            case .trip: ["selfCheck.openTrip", "selfCheck.confirm"]
            case .future: ["selfCheck.confirm"]
            case .hints, .early: ["selfCheck.trip", "selfCheck.photos"]
            case .fault: ["diagnostics.share"]
            case .first, .fine, .never: ["selfCheck.topic.sameAgain"]
            }
        }
    }

    @Test(arguments: ScreenVariant.forThisRun)
    func theSelfCheckInEachState(_ variant: ScreenVariant) async throws {
        for state in SelfCheckState.allCases {
            let (model, trip) = try Self.selfCheckModel(state)
            let view = NavigationRoot {
                switch state {
                case .trip: SelfCheckTripView(ref: ProposalRef(trip))
                case .future: SelfCheckPhotosView()
                default: SelfCheckView()
                }
            }
            let name = "selfcheck-\(state.rawValue)-\(variant.name)"
            let small = try await ScreenRendering.render(view, variant, model: model, expecting: state.expected)
            ScreenRendering.emit("screen-\(name)", small)
            small.close()
            // As tall as the page: a list makes no row below the window. With the symbols above the words the largest letters need 2,900 points
            // for the fault, whose button is the last row (BEFUNDE Z759).
            let height: CGFloat = variant.largest ? 6_000 : 2_600
            let shown = try await ScreenRendering.render(view, variant, height: height, model: model, expecting: state.expected)
            defer { shown.close() }
            let elements = shown.elements()
            print("SCREEN_TREE \(name): \(elements.map { "'\($0.label)' #\($0.identifier) \($0.frame)" })")
            let past = Int(shown.overflow())
            for id in state.expected {
                #expect(elements.contains { $0.identifier == id }, "\(name): \(id) was not read back; the page runs \(past) pt past \(Int(height))")
            }
            let ticks = elements.filter { $0.identifier.hasPrefix("selfCheck.topic.") && ($0.label.contains("Geprüft") || $0.label.contains("Checked")) }.count
            if let wanted = state.ticks { #expect(ticks == wanted, "\(name): \(ticks) ticks") }
            // Hints before the first night: „bisher“, as no line may say more than was looked at.
            if state == .early {
                let soFar = variant.english ? "Everything else is fine so far" : "Alles andere ist bisher in Ordnung"
                #expect(elements.contains { $0.label.contains(soFar) }, "\(name)")
            }
            let findings = ScreenChecks.findings(in: elements, screen: shown.bounds, english: variant.english, bars: shown.bars(),
                                                 fonts: ScreenRendering.lineFonts(variant))
            for finding in findings {
                print("SCREEN_FAIL \(name) | \(finding)")
                Issue.record("\(name): \(finding)")
            }
            if findings.isEmpty { print("SCREEN_OK \(name)") }
        }
    }

    /// A camera with a wrong year leaves thousands of photos dated in the future: the page makes those it shows, not all of them
    /// (a grid inside a row of a `List` did not say so; second check of 22.12.2026). On the 852 points of the window there are
    /// at most nine rows of four, and the grid makes some more ahead.
    @Test func thousandsOfPhotosOfTheFutureAreMadeAsTheyAreSeen() async throws {
        let (model, _) = try Self.selfCheckModel(.future, future: 5_000)
        #expect(model.selfCheckSummary.futurePhotos.count == 5_000)
        let variant = try #require(ScreenVariant.forThisRun.first)
        let started = ContinuousClock.now
        let shown = try await ScreenRendering.render(NavigationRoot { SelfCheckPhotosView() }, variant, model: model, expecting: ["selfCheck.confirm"])
        defer { shown.close() }
        let made = shown.elements().count
        print("SELFCHECK_FUTURE 5000 photos: \(made) elements, \(started.duration(to: .now))")
        #expect((10..<400).contains(made), "\(made) elements for what fits on one screen")
    }

    /// The report the user can share says nothing of the library, whatever the self-check found: no name of a trip or an album,
    /// no place, no photo. `SelfCheckRecordTests` holds the lines of the self-check alone; this is the whole report.
    @Test func theDiagnosticReportNamesNothingOfTheLibrary() async throws {
        let (model, trip) = try Self.selfCheckModel(.hints)
        let report = await model.diagnosticReport(device: "iPhone", system: "iOS")
        #expect(report.contains("Albumist diagnostic report"))
        var names = Set(model.proposals.flatMap { [$0.title] + $0.folderPath }).union(model.facts.map(\.id.rawValue)).union([trip.id.rawValue])
        for place in model.facts.compactMap(\.place) {
            names.formUnion([place.country, place.administrativeArea, place.locality, place.subLocality, place.areaOfInterest].compactMap(\.self))
        }
        names.remove("")
        #expect(names.count > 5, "the library of the screens has names to look for")
        for name in names { #expect(!report.contains(name), "the report contains '\(name)'") }
    }

    /// The screens' library with photos at home during two of its trips, and a record in this state; the trip is one of the two.
    /// `future`: how many photos are dated in the future, all of them besides three made for it.
    static func selfCheckModel(_ state: SelfCheckState, future: Int = 3) throws -> (AppModel, AlbumProposal) {
        let model = ScreenFixture.model()
        var facts = model.facts
        let trips = model.proposals.prefix(2).map { proposal in
            let taken = facts.filter { proposal.assetIDs.contains($0.id) }
            let dates = taken.compactMap(\.asset.creationDate)
            let profile = Trip.Profile(centroid: taken.first?.asset.location ?? Fixture.Places.rome, maxDistanceFromHomeMeters: 700_000,
                                       distinctStops: 1, kind: .shortTrip)
            return Trip.make(id: proposal.id, start: dates.min() ?? .now, end: dates.max() ?? .now, geotaggedAssetIDs: taken.map(\.id), profile: profile)
        }
        for trip in trips {
            for (index, hours) in [9.0, 32, 33, 34, 35, 36].enumerated() {
                let asset = AssetSnapshot(id: AssetID("home-\(trip.id.rawValue)-\(index)"), creationDate: trip.start.addingTimeInterval(hours * 3_600),
                                          location: Fixture.Places.munichHome)
                facts.append(AssetFacts(asset: asset, atHome: true))
            }
        }
        for index in 3..<max(3, future) {
            facts.append(AssetFacts(asset: AssetSnapshot(id: AssetID("future-\(index)"), creationDate: .now.addingTimeInterval(4e8 + Double(index)))))
        }
        model.setFactsForTesting(facts)
        model.setTripsForTesting(trips)
        model.snapshot?.datedAfterwards = Set(facts.suffix(future).map(\.id))
        var record = SelfCheckRecord()
        if state != .never {
            var day = SelfCheckFindings()
            for kind in SelfCheckKind.allCases where !kind.isAtNight { day.note(kind, count: 0) }
            day.skip([.secondRunDiffers], .nothingToCompare)
            if [.hints, .early, .trip, .future].contains(state) {
                day.note(.photosAtHomeDuringTrip, at: trips.map(\.id))
                day.note(.datedAfterTheAnalysis, count: 3)
            }
            if state == .fault { day.note(.unsortedListDiffers, count: 2) }
            record.add(day, pass: .init(build: "1.0 (1)", photos: facts.count, seconds: 0.4, date: .now.addingTimeInterval(-7_200)))
        }
        if [.fine, .fault, .hints, .trip, .future].contains(state) {
            var night = SelfCheckFindings()
            for kind in SelfCheckKind.night { night.note(kind, count: 0) }
            record.add(night, pass: .init(build: "1.0 (1)", photos: facts.count, seconds: 4, date: .now.addingTimeInterval(-3_600)), atNight: true)
        }
        model.selfCheck.showForTesting(record)
        return (model, try #require(model.proposals.first))
    }
}
