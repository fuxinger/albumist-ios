import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// A148 B11, second part: what the views say against the reference values (`SortedCountReference`, written from the rules
/// alone; F8 checks only that every view says the same, so a count wrong in every view at once, mutant M10 „sortiert,
/// sobald ein Hauptbereich sortiert“, passed it). First level: how a photo's areas make its status and the ring (R1, R3–R8,
/// R22). From the app's status of the photo in each area the reference gets one suggestion per area that applies: made,
/// with Albumist's album holding the photo, where Albumist sorted it; open, with the user's album that fits it completely,
/// where it was sorted before; open otherwise. Which areas a photo needs and when an album makes it done (R9–R14 from the
/// suggestions and albums themselves) is the second level: the app's stand-ins and withheld suggestions (countries while
/// „Länder als eigene Alben“ is off, towns with too few photos) have no rule in REGEL.md yet.
extension LibraryRuleTests {
    static func referenceArea(_ area: OrganizationArea) -> ReferenceArea {
        switch area {
        case .places: .places
        case .trips: .trips
        case .frequentPlaces: .frequentPlaces
        case .peopleAndPets: .people
        case .messenger: .messenger
        case .screenshots: .screenshots
        case .imageCategories: .themes
        case .documents: .documents
        case .chronology: .chronology
        case .mediaTypes: .mediaTypes
        }
    }

    /// One photo as the reference reads it, or nil while a counted area still analyses it (the reference has no status
    /// for „Analyse läuft“).
    static func referenceLibrary(_ state: AssetOrganizationState, primary: Set<OrganizationArea>) -> ReferenceLibrary? {
        let id = state.assetID.rawValue
        var suggestions: [ReferenceSuggestion] = [], albums: [ReferenceAlbum] = []
        for (area, status) in state.areas.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            switch status {
            case .analysisPending where primary.contains(area): return nil
            case .notApplicable, .analysisImpossible, .ignored, .excluded, .analysisPending: continue
            case .organized, .preExisting, .proposed, .pendingConfirmation, .unorganized: break
            }
            let suggestion = "\(area.rawValue) \(id)"
            suggestions.append(ReferenceSuggestion(id: suggestion, area: referenceArea(area), placeKind: area == .places ? .town : nil,
                                                   photos: [id], maybePhotos: [], state: status == .organized ? .made : .open))
            if status == .organized {
                albums.append(ReferenceAlbum(id: "albumist " + suggestion, photos: [id], editable: true, madeByAlbumistFor: suggestion,
                                             matches: [:], shareOfSuggestion: [:]))
            } else if status == .preExisting {
                albums.append(ReferenceAlbum(id: "own " + suggestion, photos: [id], editable: true, madeByAlbumistFor: nil,
                                             matches: [suggestion: .alreadyComplete], shareOfSuggestion: [suggestion: 1]))
            }
        }
        let enabled = Set(state.areas.keys.map(referenceArea))
        let settings = ReferenceSettings(enabledAreas: enabled, countedAreas: Set(primary.map(referenceArea)), onlyYear: nil,
                                         countriesAsAlbums: true)
        let photo = ReferencePhoto(id: id, hasLocation: true, atHome: false, ignored: OrganizationStatusResolver.isIgnored(state),
                                   excluded: OrganizationStatusResolver.isExcluded(state), isScreenshot: false, year: nil)
        return ReferenceLibrary(settings: settings, photos: [photo], suggestions: suggestions, albums: albums)
    }

    /// The app's part of the ring as the reference names it; nil for „Analyse läuft“.
    static func referenceStatus(_ part: OrganizationStatusResolver.RingPart) -> ReferenceStatus? {
        switch part {
        case .sorted: .sorted
        case .partlySorted: .partlySorted
        case .unsorted: .unsorted
        case .pending: nil
        case .ignored: .ignored
        case .excluded: .excluded
        case .outsideMainAreas, .outsideScope: .notCounted
        }
    }

    /// Where the photo view and the ring after `step` differ from the reference, or nil.
    static func referenceAgrees(_ run: LibraryPropertyTests.SequenceRun, step: String) async throws -> String? {
        let pipeline = run.analysis.pipeline, settings = LibraryPropertyTests.Analysis.settings
        let managed = try await run.analysis.store.managedAlbums()
        let derived = try await pipeline.derivedLibrary(snapshot: try await pipeline.latestProposals(), settings: settings,
                                                        managed: managed, scope: .all, ownAlbums: Set(managed.map(\.albumID)))
        let resolver = OrganizationStatusResolver(primaryAreas: settings.primaryAreas)
        var wrong: [String] = [], sorted = 0, counted = 0, analysing = 0
        for state in derived.status.states.values.sorted(by: { $0.assetID.rawValue < $1.assetID.rawValue }) {
            let app = referenceStatus(resolver.ringPart(state))
            guard let library = referenceLibrary(state, primary: settings.primaryAreas) else {
                analysing += 1
                if app != nil { wrong.append("\(state.assetID.rawValue) is analysed, the app says \(app?.rawValue ?? "")") }
                continue
            }
            let want = SortedCountReference.count(library).perPhoto[state.assetID.rawValue]
            sorted += want == .sorted ? 1 : 0
            counted += [.sorted, .partlySorted, .unsorted].contains(want) ? 1 : 0
            if want != app, wrong.count < 3 {
                let areas = state.areas.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key.rawValue) \($0.value)" }
                wrong.append("\(state.assetID.rawValue) (\(areas.joined(separator: ", "))): the app says \(app?.rawValue ?? "Analyse läuft"), "
                             + "the rules \(want?.rawValue ?? "nothing")")
            }
        }
        let ring = derived.status.progress
        if ring.fully != sorted || ring.total - ring.pending != counted || ring.pending != analysing {
            wrong.append("the ring \(ring.fully) of \(ring.total) (\(ring.pending) analysing), the rules \(sorted) of \(counted) (\(analysing))")
        }
        return wrong.isEmpty ? nil : "B11 \(step): " + wrong.joined(separator: "; ")
    }
}
