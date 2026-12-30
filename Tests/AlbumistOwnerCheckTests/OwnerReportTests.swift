import Foundation
import Testing
import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistStore
import AlbumistTestSupport

/// What the report of the big self-test holds (A226), and above all what it never holds: no picture, no recognised text, no person, no
/// file name, no name of an album or a trip, no name the user gave, no identifier of Photos (promised to Fuchs on 27.12.2026).
struct OwnerReportTests {
    static let decided = Task { try await OwnerCheckWorld(decided: true) }
    static let report = Task {
        let world = try await decided.value
        var surroundings = world.surroundings()
        surroundings.edits = .init(seconds: 0, folder: FileManager.default.temporaryDirectory.appendingPathComponent("owner-report-\(UUID().uuidString)"),
                                   calendar: Fixture.calendar, now: { Fixture.date("2026-01-05 14:00") })
        return try await world.work.run(surroundings, made: OwnerCheckWorld.made)
    }

    static func json() async throws -> String { try #require(String(bytes: try await report.value.encoded(), encoding: .utf8)) }

    /// The planted words really are in the library and in Albumist's database, and none of them is in the report.
    @Test func noNameAndNoIdentifierIsInIt() async throws {
        let world = try await Self.decided.value, json = try await Self.json()
        let results = try await world.store.results(TextResult.self, kind: "text")
        #expect(results.values.contains { $0.text?.text.contains("Kontoauszug") == true }, "the planted text was never recognised")
        #expect(try await world.pipeline.recurringPlaceAnswers().places.first?.label == "Uroma")
        for secret in OwnerCheckWorld.secrets { #expect(!json.localizedCaseInsensitiveContains(secret), "\(secret)") }
        let proposals = try #require(try await world.pipeline.latestProposals())
        for proposal in proposals.proposals + proposals.dismissed {
            #expect(!json.contains(proposal.id.rawValue), "\(proposal.id)")
        }
    }

    /// Every field by its path. A new one is a decision: does it say more than time, place and kind?
    @Test func everyFieldIsKnown() async throws {
        let object = try JSONSerialization.jsonObject(with: Data(try await Self.json().utf8))
        var paths = Set<String>()
        func walk(_ value: Any, _ path: String) {
            if let object = value as? [String: Any] { for (key, value) in object { walk(value, path + "." + key) } }
            else if let list = value as? [Any] { if list.isEmpty { paths.insert(path) }; for value in list { walk(value, path + "[]") } }
            else { paths.insert(path) }
        }
        walk(object, "")
        let known = Set("""
        .schema .made .app.version .app.commit .app.device .app.system .app.language .diagnosis[]
        .library.schema .library.albums .library.assets[].id .library.assets[].kind .library.assets[].subtypes .library.assets[].subtypes[]
        .library.assets[].also[] .library.assets[].captured_at .library.assets[].clock .library.assets[].burst .library.assets[].ignored
        .library.assets[].excluded .library.assets[].location.lat .library.assets[].location.lon .library.assets[].location.accuracy
        .library.assets[].location.city .library.assets[].location.country .library.assets[].location.timezone
        .library.settings.scope_year .library.settings.trips .library.settings.cities .library.settings.months .library.settings.home_album
        .library.settings.main_areas .library.settings.main_areas[]
        .decisions.home.mode .decisions.home.place.lat .decisions.home.place.lon .decisions.home.since .decisions.home.former
        .decisions.home.former[].place.lat .decisions.home.former[].place.lon .decisions.home.former[].from .decisions.home.former[].until
        .decisions.home.detected.lat .decisions.home.detected.lon .decisions.home.regular .decisions.home.regular[].place.lat
        .decisions.home.regular[].place.lon .decisions.home.regular[].times[].start .decisions.home.regular[].times[].end
        .decisions.home.regular[].trips .decisions.home.regular[].answered
        .decisions.answers .decisions.answers[].place.lat .decisions.answers[].place.lon .decisions.answers[].often_here
        .decisions.breaks .decisions.breaks[] .decisions.joins .decisions.joins[].start .decisions.joins[].end
        .decisions.taken_out_of_trips .decisions.taken_out_of_trips[] .decisions.taken_out .decisions.taken_out[].suggestion
        .decisions.taken_out[].photos[] .decisions.declined .decisions.declined[] .decisions.declined_gone .decisions.renamed .decisions.albums
        .countries .countries[].code .countries[].on_ground .countries[].at_airport .countries[].in_flight .countries[].at_home .countries[].trips
        .countries[].why .waters .borders .borders[].said .borders[].near .borders[].photos .borders[].map_says_other .borders[].from_afar
        .borders[].map_doubts .checks[].how[]
        .shown.suggestions .shown.suggestions[].number .shown.suggestions[].kind .shown.suggestions[].state .shown.suggestions[].match
        .shown.suggestions[].photos .shown.suggestions[].photos[] .shown.suggestions[].maybe .shown.suggestions[].maybe[]
        .shown.suggestions[].cover .shown.suggestions[].start .shown.suggestions[].end
        .shown.others .shown.others[].name .shown.others[].count .shown.numbers[].name .shown.numbers[].count
        .checks[].code .checks[].is_fault .checks[].count .checks[].why .checks[].suggestions .checks[].suggestions[] .checks[].seconds
        .checks[].how[] .checks[].tried
        """.split(whereSeparator: \.isWhitespace).map(String.init))
        #expect(paths.subtracting(known).isEmpty, "\(paths.subtracting(known).sorted())")
        // The world is rich enough to fill nearly all of them.
        let never = known.subtracting(paths)
        #expect(never.isSubset(of: [
            ".library.settings.scope_year", ".library.assets[].location.timezone", ".library.settings.main_areas",
            ".decisions.home.since", ".decisions.home.former[].place.lat",
            ".decisions.home.former[].place.lon", ".decisions.home.former[].from", ".decisions.home.former[].until", ".decisions.answers",
            ".decisions.home.regular[].place.lat", ".decisions.home.regular[].place.lon", ".decisions.home.regular[].times[].start",
            ".decisions.home.regular[].times[].end", ".decisions.home.regular[].trips",
            ".decisions.home.regular[].answered",
            ".decisions.breaks[]", ".decisions.joins[].start", ".decisions.joins[].end", ".decisions.taken_out_of_trips[]", ".decisions.taken_out",
            ".decisions.declined", ".shown.suggestions", ".shown.suggestions[].photos", ".shown.suggestions[].maybe[]", ".shown.others",
            ".checks[].why", ".checks[].suggestions[]", ".checks[].how[]", ".countries",
            ".borders[].said", ".borders[].near", ".borders[].photos", ".borders[].map_says_other", ".borders[].from_afar", ".borders[].map_doubts",
        ]), "\(never.sorted())")
    }

    /// Every word of the photos' lines is a number, a time, a zone, a kind or a name the map service gave.
    @Test func everyWordOfAPhotoIsKnown() async throws {
        let photos = try await Self.report.value.library.assets
        let named: Set<String> = ["München", "Rom", "Basel", "Malcesine", "DE", "IT", "CH", "AU"]
        let kinds: Set<String> = ["screenshot", "live", "screen_recording", "panorama", "hdr", "depth", "slow_motion", "timelapse", "streamed", "spatial",
                                  "cinematic", "raw", "forwarded"]
        for (index, photo) in photos.enumerated() {
            #expect(photo.id == "f\(index + 1)")
            #expect(["photo", "video", "other"].contains(photo.kind) && kinds.isSuperset(of: photo.subtypes) && kinds.isSuperset(of: photo.also ?? []))
            if let time = photo.capturedAt { #expect(time.wholeMatch(of: /\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ/) != nil, "\(time)") }
            for zone in [photo.clock, photo.location?.timezone].compactMap(\.self) { #expect(TimeZone(identifier: zone) != nil, "\(zone)") }
            for name in [photo.location?.city, photo.location?.country].compactMap(\.self) { #expect(named.contains(name), "\(name)") }
        }
    }

    @Test func aPhotoSaysTimePlaceAndKind() async throws {
        let world = try await Self.decided.value, photos = try await Self.report.value.library.assets
        #expect(photos.count == world.assets.count)
        // Oldest first, the one without a date last.
        #expect(photos.last?.capturedAt == nil && photos.dropLast().allSatisfy { $0.capturedAt != nil })
        #expect(photos.compactMap(\.capturedAt) == photos.compactMap(\.capturedAt).sorted())
        let first = try #require(photos.first)
        #expect(first.capturedAt == "2025-01-01T12:00:00Z" && first.kind == "photo" && first.subtypes.isEmpty && first.also == nil)
        #expect(first.location?.city == "München" && first.location?.country == "DE")
        #expect(abs((first.location?.lat ?? 0) - Fixture.Places.munichHome.latitude) < 0.01)
        #expect(photos.prefix(5).map(\.burst) == [1, 1, 2, 2, nil])
        #expect(photos.contains { $0.subtypes == ["screenshot"] && $0.location == nil } && photos.contains { $0.kind == "video" && $0.also == ["slow_motion"] })
        #expect(photos.compactMap { $0.location?.accuracy } == [12])
        #expect(photos.filter(\.ignored).map(\.id) == ["f8"] && !photos.contains(where: \.excluded))
    }

    /// A name for a place that came from the picture or from the user is left out, and the place stays.
    @Test func onlyNamesOfTheMapService() {
        let photo = AssetSnapshot(id: "a", creationDate: Fixture.date("2025-01-01 12:00"), location: Fixture.Places.rome)
        for source in [PlaceSource.gpsReverseGeocoded, .gpsUnresolved, .contentInferred, .userAssigned] {
            let facts = AssetFacts(asset: photo, place: .init(isoCountryCode: "IT", country: "Italy", locality: "Uroma"), placeSource: source)
            let place = OwnerReport.Place(facts)
            #expect(place?.lat == Fixture.Places.rome.latitude, "\(source)")
            #expect((place?.city != nil) == (source == .gpsReverseGeocoded), "\(source)")
        }
    }

    @Test func whatTheUserDecided() async throws {
        let decisions = try await Self.report.value.decisions, shown = try await Self.report.value.shown
        let trips = shown.suggestions.filter { $0.kind == "trip" }
        #expect(decisions.home.mode == "confirmed" && decisions.home.place != nil && decisions.home.detected != nil)
        #expect(decisions.answers == [.init(place: .init(Fixture.Places.lakeVillage), oftenHere: true)])
        #expect(decisions.takenOut.count == 2 && decisions.takenOut.first?.suggestion == trips.first?.number && decisions.takenOut.last?.suggestion == nil)
        #expect(decisions.takenOut.last?.photos == [1])
        #expect(decisions.declined == trips.filter { $0.state == "declined" }.map(\.number) && decisions.declined.count == 1)
        #expect(decisions.declinedGone == 1 && decisions.renamed == 1 && decisions.albums == 1)
    }

    /// The suggestions by the numbers of their photos; those that would say what is on a photo are only counted.
    @Test func theSuggestionsAreNumbers() async throws {
        let world = try await Self.decided.value, report = try await Self.report.value
        let snapshot = try #require(try await world.pipeline.latestProposals())
        #expect(report.shown.suggestions.map(\.number) == Array(1...report.shown.suggestions.count))
        #expect(Set(report.shown.suggestions.map(\.kind)).isSubset(of: ["trip", "place", "often"]))
        let rome = try #require(report.shown.suggestions.first { $0.kind == "trip" })
        let photos = rome.photos.map { report.library.assets[$0 - 1] }
        #expect(photos.count >= 9 && photos.allSatisfy { $0.location?.city == "Rom" && $0.capturedAt?.hasPrefix("2025-05-0") == true })
        #expect(rome.cover.map(rome.photos.contains) == true)
        let others = snapshot.proposals.filter { ["documents", "chronology", "screenshots", "people"].contains($0.kind.area.rawValue) }.count
        #expect(report.shown.others.map(\.count).reduce(0, +) == others && others > 0)
    }

    /// The same library read in another order is the same report.
    @Test func theNumbersDoNotHangOnTheOrder() async throws {
        let world = try await Self.decided.value
        let snapshot = try #require(try await world.pipeline.latestProposals())
        let facts = try await world.pipeline.derivedLibrary(snapshot: snapshot, settings: world.settings, managed: [], scope: .all, ownAlbums: []).facts
        var library = OwnerLibrary(facts: facts, snapshot: snapshot)
        let first = OwnerReport(library, numbers: OwnerNumbers(library), checks: [], countries: .init(), diagnosis: [], app: OwnerCheckWorld.app,
                                made: OwnerCheckWorld.made)
        library.facts = facts.reversed()
        library.snapshot?.proposals.reverse()
        let second = OwnerReport(library, numbers: OwnerNumbers(library), checks: [], countries: .init(), diagnosis: [], app: OwnerCheckWorld.app,
                                made: OwnerCheckWorld.made)
        #expect(first == second && first.library.assets.count == world.assets.count)
    }

    @Test func itIsReadBackAsItWas() async throws {
        let report = try await Self.report.value
        #expect(try OwnerReport.decoded(report.encoded()) == report)
        #expect(report.schema == "albumist-owner-report/1" && report.library.schema == "a137-library/1"
                && report.diagnosis.prefix(2) == ["one line", "and another"])
    }
}
