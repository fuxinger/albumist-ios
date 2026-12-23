import Foundation
import AlbumistCore
import AlbumistMap
import AlbumistWorldMap

/// The countries whose colour the user has seen come: on the iPhone only, like all settings. Only what is new comes again. The sample
/// photos have a memory of their own, as the passport's moments have (`PassportMomentStore`).
@MainActor
final class EarthSeen {
    static let own = "world.seenCountries", samples = "world.seenCountries.samples"
    private let defaults: UserDefaults
    private let hasSamples: @MainActor () -> Bool
    private var key: String { hasSamples() ? Self.samples : Self.own }

    init(defaults: UserDefaults = .standard, hasSamples: @escaping @MainActor () -> Bool = { SamplePhotos.shared.arePresent }) {
        self.defaults = defaults
        self.hasSamples = hasSamples
    }

    var codes: Set<String> { Set(defaults.stringArray(forKey: key) ?? []) }

    func add(_ codes: [String]) {
        let all = self.codes.union(codes)
        if all != self.codes { defaults.set(all.sorted(), forKey: key) }
    }
}

/// The countries' shapes for the globe: what a tap hits, how large each is and how far its land reaches from where its colour starts.
struct EarthGeography: Sendable {
    var shapes: [AtlasShape]
    var halfWidths: [String: Double] = [:]
    var reaches: [String: Double] = [:]

    /// Off the main thread.
    static func make(map: OfflineWorldMap, story: EarthStory) -> EarthGeography {
        var made = EarthGeography(shapes: AtlasShapes.make(from: map))
        let areas = CountryGeometry(map: map).squareKilometers
        for visit in story.visits {
            made.halfWidths[visit.code] = EarthStory.halfWidth(squareKilometers: areas[visit.code])
            made.reaches[visit.code] = EarthStory.whole(from: visit.place, rings: made.shapes.filter { $0.code == visit.code }.flatMap(\.rings))
        }
        return made
    }
}
