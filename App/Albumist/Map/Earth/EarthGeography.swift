import Foundation
import AlbumistCore
import AlbumistMap
import AlbumistWorldMap

/// The countries whose colour the user has seen come: on the iPhone only, like all settings. Only what is new comes again.
@MainActor
final class EarthSeen {
    static let key = "world.seenCountries"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var codes: Set<String> { Set(defaults.stringArray(forKey: Self.key) ?? []) }

    func add(_ codes: [String]) {
        let all = self.codes.union(codes)
        if all != self.codes { defaults.set(all.sorted(), forKey: Self.key) }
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
