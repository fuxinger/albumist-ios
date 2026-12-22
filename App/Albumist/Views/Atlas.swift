import SwiftUI
import AlbumistCore
import AlbumistWorldMap

/// Country outlines for the small maps of a place (`PlaceLocatorMap`), decoded once from the offline map and kept in memory, and
/// the disputed areas painted as unvisited land over them (`AtlasShapes`). The passport's map is finer (`PassportGeography`).
@MainActor
final class AtlasOutlines {
    static let shared = AtlasOutlines()
    typealias Country = AtlasShape
    private(set) var countries: [Country] = []
    private var loading: Task<[Country], Never>?

    func load(from map: OfflineWorldMap?) async -> [Country] {
        if !countries.isEmpty { return countries }
        if let loading { return await loading.value }
        let task = Task.detached(priority: .userInitiated) { () -> [Country] in
            guard let map = map ?? (try? WorldMapResource.load()) else { return [] }
            return AtlasShapes.make(from: map, minimumStepDegrees: 0.3)
        }
        loading = task
        countries = await task.value
        loading = nil
        return countries
    }
}

enum AtlasStyle {
    static func countryName(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }
}
