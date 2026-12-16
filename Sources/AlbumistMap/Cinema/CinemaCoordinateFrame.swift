import Foundation
import AlbumistCore

/// Dreidimensionaler Vektor in lokalem ENU-Meterraum (x = Ost, y = Nord, z = Höhe ü. M.).
/// Bewusst ohne `simd`-Abhängigkeit, damit der gesamte Cinema-Kern identisch unter Linux und iOS baut.
public struct CinemaVec3: Hashable, Codable, Sendable {
    public var east: Double
    public var north: Double
    public var up: Double

    public init(east: Double, north: Double, up: Double) {
        self.east = east
        self.north = north
        self.up = up
    }

    public static let zero = CinemaVec3(east: 0, north: 0, up: 0)

    public var isFinite: Bool { east.isFinite && north.isFinite && up.isFinite }

    public var length: Double {
        (east * east + north * north + up * up).squareRoot()
    }

    public var horizontalLength: Double {
        (east * east + north * north).squareRoot()
    }

    public func distance(to other: CinemaVec3) -> Double {
        (self - other).length
    }

    public func horizontalDistance(to other: CinemaVec3) -> Double {
        (self - other).horizontalLength
    }

    public func normalized() -> CinemaVec3 {
        let len = length
        guard len > 1e-9 else { return .zero }
        return CinemaVec3(east: east / len, north: north / len, up: up / len)
    }

    public static func + (lhs: CinemaVec3, rhs: CinemaVec3) -> CinemaVec3 {
        CinemaVec3(east: lhs.east + rhs.east, north: lhs.north + rhs.north, up: lhs.up + rhs.up)
    }

    public static func - (lhs: CinemaVec3, rhs: CinemaVec3) -> CinemaVec3 {
        CinemaVec3(east: lhs.east - rhs.east, north: lhs.north - rhs.north, up: lhs.up - rhs.up)
    }

    public static func * (lhs: CinemaVec3, scalar: Double) -> CinemaVec3 {
        CinemaVec3(east: lhs.east * scalar, north: lhs.north * scalar, up: lhs.up * scalar)
    }

    public static func lerp(_ a: CinemaVec3, _ b: CinemaVec3, t: Double) -> CinemaVec3 {
        a + (b - a) * t
    }
}

/// Lokaler metrischer ENU-Rahmen um einen WGS84-Ankerpunkt (Geodetic -> ECEF -> ENU + Bogenlängen-Skalierung),
/// deckungsgleich im Dezimeterbereich mit `gdalwarp +proj=aeqd +datum=WGS84` über das gesamte 61,44-km-Raster.
public struct CinemaCoordinateFrame: Hashable, Codable, Sendable {
    public var origin: GeoCoordinate
    public var extentMeters: Double

    private let originX: Double
    private let originY: Double
    private let originZ: Double
    private let sinLat0: Double
    private let cosLat0: Double
    private let sinLon0: Double
    private let cosLon0: Double
    private let localRadiusMeters: Double

    private static let wgs84A = 6_378_137.0
    private static let wgs84F = 1.0 / 298.257223563
    private static let wgs84E2 = wgs84F * (2.0 - wgs84F)

    public init(origin: GeoCoordinate, extentMeters: Double = 61_440.0) {
        self.origin = origin
        self.extentMeters = extentMeters
        let lat0 = origin.latitude * .pi / 180.0
        let lon0 = origin.longitude * .pi / 180.0
        self.sinLat0 = sin(lat0)
        self.cosLat0 = cos(lat0)
        self.sinLon0 = sin(lon0)
        self.cosLon0 = cos(lon0)

        let w = (1.0 - Self.wgs84E2 * sinLat0 * sinLat0).squareRoot()
        let primeN = Self.wgs84A / w
        let meridianM = Self.wgs84A * (1.0 - Self.wgs84E2) / (w * w * w)
        self.localRadiusMeters = (primeN * meridianM).squareRoot()

        let ecef = Self.geodeticToECEF(latRad: lat0, lonRad: lon0)
        self.originX = ecef.x
        self.originY = ecef.y
        self.originZ = ecef.z
    }

    /// Standardrahmen für `tuscany_poc.albdem` (Anker 43.0750° N, 11.6100° E; 61,44 km Seitenlänge).
    public static let tuscanyPoC = CinemaCoordinateFrame(
        origin: GeoCoordinate(latitude: 43.0750, longitude: 11.6100),
        extentMeters: 61_440.0
    )

    /// Projiziert eine WGS84-Koordinate und Meereshöhe über exakte ECEF->ENU-Transformation
    /// inklusive geodätischer Bogenlängen-Korrektur (Meridiankonvergenz-frei).
    public func project(_ coordinate: GeoCoordinate, altitudeMeters: Double = 0) -> CinemaVec3 {
        let p = Self.geodeticToECEF(
            latRad: coordinate.latitude * .pi / 180.0,
            lonRad: coordinate.longitude * .pi / 180.0
        )
        let dx = p.x - originX
        let dy = p.y - originY
        let dz = p.z - originZ

        let east = -sinLon0 * dx + cosLon0 * dy
        let north = -sinLat0 * cosLon0 * dx - sinLat0 * sinLon0 * dy + cosLat0 * dz

        // Sehnenlänge -> geodätische Bogenlänge (aeqd): theta / sin(theta) ≈ 1 + r² / (6 R²)
        let r2 = east * east + north * north
        let arcScale = 1.0 + r2 / (6.0 * localRadiusMeters * localRadiusMeters)
        return CinemaVec3(east: east * arcScale, north: north * arcScale, up: altitudeMeters)
    }

    /// Rechnet einen lokalen ENU-Punkt in normierte Texturkoordinaten `[0, 1] × [0, 1]` um
    /// (`u = 0` West, `v = 0` Nord — identisch zur PNG-Speicherordnung von `prepare_tuscany_albdem.py`).
    public func textureUV(for point: CinemaVec3) -> (u: Double, v: Double) {
        let half = extentMeters * 0.5
        let u = (point.east + half) / extentMeters
        let v = (half - point.north) / extentMeters
        return (u, v)
    }

    /// Prüft, ob ein Punkt innerhalb des abgedeckten DEM-Rasters liegt.
    public func contains(_ point: CinemaVec3, marginMeters: Double = 0) -> Bool {
        let limit = extentMeters * 0.5 - marginMeters
        return abs(point.east) <= limit && abs(point.north) <= limit
    }

    private static func geodeticToECEF(latRad: Double, lonRad: Double) -> (x: Double, y: Double, z: Double) {
        let sLat = sin(latRad)
        let cLat = cos(latRad)
        let n = wgs84A / (1.0 - wgs84E2 * sLat * sLat).squareRoot()
        return (
            x: n * cLat * cos(lonRad),
            y: n * cLat * sin(lonRad),
            z: n * (1.0 - wgs84E2) * sLat
        )
    }
}
