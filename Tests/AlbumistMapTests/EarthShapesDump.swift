import Foundation
import Testing
import AlbumistCore
import AlbumistWorldMap

/// The countries' shapes as the app draws them, written out for `scripts/earth/build_earth_mask.py`: the globe's mask is painted from
/// the same shapes as the passport's map, disputed areas included. Runs only when asked
/// (`EARTH_SHAPES_OUT=/tmp/shapes.json swift test --filter EarthShapesDump`).
struct EarthShapesDump {
    static let out = ProcessInfo.processInfo.environment["EARTH_SHAPES_OUT"]

    struct Shape: Encodable {
        var code: String
        var area: String?
        var over: [String]
        /// Longitude and latitude, one after the other.
        var rings: [[Double]]
    }

    @Test(.enabled(if: out != nil)) func writesTheShapes() throws {
        let map = try WorldMapResource.load()
        var shapes = AtlasShapes.make(from: map, minimumStepDegrees: 0).map { shape in
            Shape(code: shape.code, area: shape.disputedArea, over: shape.neutralOver.sorted(),
                  rings: shape.rings.map { $0.flatMap { [$0.longitude, $0.latitude] } })
        }
        // The flat maps leave the Antarctic out; on the globe it is land.
        shapes += map.regions.filter { $0.level == .country && $0.isoCode == "AQ" }.map { region in
            Shape(code: "", area: nil, over: [], rings: map.outline(of: region).map { $0.flatMap { [$0.longitude, $0.latitude] } })
        }
        try JSONEncoder().encode(shapes).write(to: URL(fileURLWithPath: #require(Self.out)))
    }
}
