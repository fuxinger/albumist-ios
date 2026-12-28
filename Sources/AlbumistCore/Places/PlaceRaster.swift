/// The raster cells places are looked up in: one request to the geocoder for each, answered for one photo of it.
///
/// Near a border one answer for a whole cell of 5 km gave the photos of two countries the same one: St Peter's Square became Italy,
/// the other bank of the Rhine Switzerland (BEFUNDE Z630). At a border (`isAtABorder`) only photos within
/// `PlaceResolutionPolicy.borderCellMeters` of each other share an answer, and it decides the country, not the map. Measured on 57
/// real libraries: 4 instead of 50 of 107,577 photos in the wrong country, for 98 instead of 91 lookups in each on average.
public struct PlaceRaster: Sendable {
    /// The cells of this pass away from borders, and at one.
    public let cellMeters: Double, borderCellMeters: Double
    private let map: OfflineWorldMap?
    /// By cells of `matchMeters`: all photos of one have the same answer here.
    private var matches: [GeoCell: OfflineWorldMap.Match] = [:]
    private var doubts: [GeoCell: Bool] = [:]
    private static let matchMeters = 100.0
    /// How near a border counts as one. Of the photos the map calls certain, 30 of 211 lie in another country 1.5 to 2 km from its
    /// nearest border, none of 104,000 farther away; at random points of Europe's borders 5 of 100 did up to 3 km, 1 of 100 beyond.
    private static let borderMeters = 3_000.0
    /// Where the map draws a country as tiny, it may draw it far too large: Monaco with 30 km² instead of 2, the French town Cap-d'Ail in it
    /// and more than 3 km from the drawn border (BEFUNDE Z737). There a border counts from farther away.
    private static let tinyCountryBorderMeters = 10_000.0
    /// On water that belongs to no country of the map: how near the land of two has to be. A lake or strait between them is up to 14 km
    /// wide (Lake Constance, Lake Geneva, Gibraltar), the open sea is not meant (E30-106 rule 4).
    private static let sharedWaterMeters = 10_000.0

    public init(map: OfflineWorldMap?, policy: PlaceResolutionPolicy, refining: Bool) {
        self.map = map
        cellMeters = policy.cellMeters(refining: refining)
        borderCellMeters = min(policy.borderCellMeters, cellMeters)
    }

    /// The cell the photo's place is looked up in.
    public mutating func cell(_ c: GeoCoordinate) -> GeoCell {
        GeoCell(c, sizeMeters: isAtABorder(c) ? borderCellMeters : cellMeters)
    }

    public func isAtABorder(_ cell: GeoCell) -> Bool { cell.sizeMeters == borderCellMeters && borderCellMeters < cellMeters }

    /// Another country is near, or the map knows none near a coast (its islands and harbours are drawn coarsely) or between two
    /// countries, or it names a base or a buffer zone that is no country (Dhekelia on Cyprus, BEFUNDE Z737). Out at sea no border is
    /// near, and a ferry's photos would ask for one place after the other. A disputed area stays one, whatever is near.
    public mutating func isAtABorder(_ c: GeoCoordinate) -> Bool {
        let cell = GeoCell(c, sizeMeters: Self.matchMeters)
        if let known = doubts[cell] { return known }
        var isInDoubt = false
        if let map, let match = match(c), match.disputedArea == nil {
            if let country = match.country {
                let meters = map.isDrawnTiny(country) ? Self.tinyCountryBorderMeters : Self.borderMeters
                isInDoubt = !match.countryIsCertain || country.isoCode.isEmpty || map.isNearABorder(cell.center, within: meters)
            } else {
                isInDoubt = !map.isOpenWater(cell.center) || map.isNearABorder(cell.center, within: Self.sharedWaterMeters)
            }
        }
        doubts[cell] = isInDoubt
        return isInDoubt
    }

    /// The map's answer for the 100 m cell of `c`, asked for the cell's middle: one answer for every photo of the cell,
    /// whichever comes first. Asked for the photo that came first, it changed between runs where the border margin runs
    /// through the cell (Z229: the first run looks up the photos in their order, a later one, for photos that wait for
    /// their towns, first the photo nearest the middle of the photos in their online cell; 45 photos of a trip lost
    /// their region).
    mutating func match(_ c: GeoCoordinate) -> OfflineWorldMap.Match? {
        guard let map else { return nil }
        let cell = GeoCell(c, sizeMeters: Self.matchMeters)
        if let known = matches[cell] { return known }
        let match = map.lookup(cell.center)
        matches[cell] = match
        return match
    }
}
