import Foundation
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// What one analysis left, written as `a148-world-observation/1`: `base` is `a137-result/1` as the A137 export of the
/// research repo writes it (`kampagnen/referenz-v1-swift`), the rest what the app decided on the way.
extension WorldExportTests {
    /// What the night's refinement reported and the facts it left (`Observed.night`).
    struct Night {
        var report: AnalysisPipeline.Report
        var facts: [AssetFacts]
    }

    struct Observed {
        var settings: OrganizationSettings
        var report: AnalysisPipeline.Report
        var snapshot: ProposalSnapshot?
        var facts: [AssetFacts]
        var recurring: RecurringPlaceReport?
        var overrides: [UserOverride]
        var detectedHome: DetectedHome?
        var home: HomeSettings
        var lookups: [WorldGeocoder.Call]
        /// The photos of the library after the run, read back from it.
        var inventory: [AssetID]
        var library: Library
        var clock: Date
        /// What the library is (`Manifest.dataClass`); written into the file and into `base`.
        var dataClass = "synthetic"
        /// The night's refinement after the first analysis (`WorldExportTests.night`), or nil.
        var night: Night?
        /// The sharp rules on this library (`WorldExportTests.rules`), or nil.
        var rules: RuleReport?
        /// Every trip's film (`WorldExportTests.films`), or nil.
        var films: FilmReport?

        var proposals: [AlbumProposal] { snapshot?.proposals ?? [] }

        /// The day on the photo's own clock, as the app shows it (`AssetFacts.wallClock`).
        func day(_ facts: AssetFacts) -> String? {
            facts.wallClock(or: Fixture.calendar.timeZone).map { date in
                let c = LocalTime.wallCalendar(Fixture.calendar).dateComponents([.year, .month, .day], from: date)
                return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            }
        }

        func json(row: Row, commit: String) throws -> Data {
            var object: [String: Any] = [
                "schema": "a148-world-observation/1", "data_class": dataClass, "app_commit": commit, "case": row.name,
                "fixture_sha256": row.fixtureSha256, "base": base(fixture: row.fixtureSha256),
                "run": run(), "home": homeJSON(), "core_trips": coreTrips(), "home_ids": ids(facts.filter(\.atHome).map(\.id)),
                "home_airport_ids": homeAtAnAirport(),
                "proposals": proposals.map(proposal), "lookups": lookups.map(lookup), "local_days": localDays(),
                "all_ids": ids(inventory), "questions": questionsJSON(), "evaluation_clock": Self.instant(clock),
                "bursts_sha256": row.burstsSha256 ?? NSNull(), "night": nightJSON(), "rules": rules.map(\.json) ?? NSNull(),
            ]
            if let films { object["films"] = films.json }
            return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        }

        static func instant(_ date: Date) -> String {
            let f = ISO8601DateFormatter()
            f.timeZone = Fixture.utc
            return f.string(from: date)
        }

        func ids<S: Sequence>(_ values: S) -> [String] where S.Element == AssetID { values.map(\.rawValue).sorted() }

        func run() -> [String: Any] {
            run(report, facts: facts).merging(["proposals": proposals.count, "snapshot": snapshot != nil]) { first, _ in first }
        }

        func run(_ report: AnalysisPipeline.Report, facts: [AssetFacts]) -> [String: Any] {
            [
                "paused_because": report.pausedBecause.map { "\($0)" } ?? NSNull(),
                "online_requests": report.onlineRequests, "places_pending_online": report.placesPendingOnline,
                "facts": facts.count,
            ]
        }

        /// The night's run as `run`, with the days and trips it left (`local_days`, `core_trips`); null without one.
        func nightJSON() -> Any {
            guard let night else { return NSNull() }
            let run = run(night.report, facts: night.facts).merging(["other_country": otherCountry(night.facts)]) { first, _ in first }
            return ["run": run, "local_days": localDays(night.facts),
                    "core_trips": coreTrips(night.facts)] as [String: Any]
        }

        /// Photos the app keeps in another country than the library's own place lookup says: where its map is certain it takes
        /// no town of another country and asks again every night (`PlaceResolution.merge`).
        func otherCountry(_ facts: [AssetFacts]) -> Int {
            let told = Dictionary(library.assets.map { (AssetID($0.id), $0.location?.country) }) { first, _ in first }
            return facts.filter { fact in
                guard let told = told[fact.id] ?? nil, let kept = fact.place?.isoCountryCode else { return false }
                return told.count == 2 && told != kept
            }.count
        }

        func homeJSON() -> [String: Any] {
            var detected: Any = NSNull()
            if let home = detectedHome {
                detected = ["lat": home.center.latitude, "lon": home.center.longitude, "photo_days": home.photoDays] as [String: Any]
            }
            return ["mode": home.currentMode.rawValue, "detected": detected]
        }

        /// The photos at home that were taken at an airport: the only ones of home a trip may hold, on its way out and back
        /// (E30-91, R4). Which trip holds which of them is the harness's question.
        func homeAtAnAirport() -> [String] {
            let places = Dictionary(library.assets.map { (AssetID($0.id), $0.location) }) { first, _ in first }
            return ids(facts.filter { fact in
                guard fact.atHome, let place = places[fact.id] ?? nil else { return false }
                return Airports.airport(at: GeoCoordinate(latitude: place.lat, longitude: place.lon)) != nil
            }.map(\.id))
        }

        /// The trips of the detection (before any suggestion), each as its photos.
        func coreTrips() -> [[String]] { coreTrips(facts) }

        func coreTrips(_ facts: [AssetFacts]) -> [[String]] {
            let groups = Dictionary(grouping: facts.filter { $0.tripID != nil }, by: { $0.tripID! })
            return groups.values.map { ids($0.map(\.id)) }.sorted { $0.lexicographicallyPrecedes($1) }
        }

        func proposal(_ p: AlbumProposal) -> [String: Any] {
            [
                "kind": "\(p.kind)", "title": p.title, "folder_path": p.folderPath, "members": ids(p.assetIDs),
                "optional_members": ids(p.optionalAssetIDs), "place_keys": p.placeKeys.map(\.description).sorted(),
                "made_of_trips": p.madeOfTrips ?? NSNull(), "requires_user_name": p.requiresUserName,
            ]
        }

        func lookup(_ call: WorldGeocoder.Call) -> [String: Any] {
            [
                "lat": call.coordinate.latitude, "lon": call.coordinate.longitude, "known": call.known,
                "city": call.answer?.locality ?? NSNull(), "country": call.answer?.isoCountryCode ?? call.answer?.country ?? NSNull(),
            ]
        }

        func localDays() -> [String: String] { localDays(facts) }

        func localDays(_ facts: [AssetFacts]) -> [String: String] {
            Dictionary(facts.compactMap { f in day(f).map { (f.id.rawValue, $0) } }, uniquingKeysWith: { first, _ in first })
        }

        /// "Bist du hier öfter?" as the app shows it: on a trip, or on an album that gathers trips to one place
        /// (`AppModel.recurringPlaceQuestion`; the A137 export reads them the same way).
        func shownQuestions() -> [AlbumistID: Set<AssetID>] {
            guard let recurring else { return [:] }
            let tripOf = Dictionary(facts.compactMap { f in f.tripID.map { (f.id, $0) } }, uniquingKeysWith: { first, _ in first })
            let tripFolder = Labels(settings.titleLanguage).folder(for: .trips)
            var shown: [AlbumistID: Set<AssetID>] = [:]
            for p in proposals where p.kind == .trip || p.isMadeOfTrips(legacyTripFolder: tripFolder) {
                guard let question = recurring.question(for: p, tripOf: { tripOf[$0] }) else { continue }
                shown[question.id, default: []].formUnion(p.assetIDs)
            }
            return shown
        }

        func questionsJSON() -> [[String: Any]] {
            shownQuestions().sorted { $0.key.rawValue < $1.key.rawValue }.map { ["members": ids($0.value)] }
        }
    }
}
