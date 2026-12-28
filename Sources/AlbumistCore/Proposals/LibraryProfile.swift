import Foundation

/// What the suggestions need to know about the library as a whole.
///
/// - Where everyday photos are taken. That country, region or town is never an album of its
///   own: on the first iPhone (15.11.) "Deutschland" held 3,000 of 5,700 photos, which is the
///   whole library again, not something anyone would look for in an album list. It also keeps
///   trip names useful: a weekend in the home region is not called "Bayern".
/// - How big the library is. A theme of 15 photos stands out among 2,000, not among 50,000,
///   so the minimum sizes of themes, screenshot and document albums grow with it.
///
/// Internal to the suggestions and never shown. It decides for the dates the user left to the
/// detection in "Dein Zuhause"; a home the user chose decides for its dates (`HomeContext`).
public struct LibraryProfile: Sendable, Hashable {
    /// Countries, regions and towns (as place keys at their level) of the everyday photos.
    public var everydayPlaces: Set<PlaceKey>
    /// Where somebody who has moved lives now, before that is a quarter of all everyday photos.
    public var newHome: NewHome?
    /// Photos and videos that are not screenshots or screen recordings.
    public var photoCount: Int
    public var screenshotCount: Int
    /// Shot of each photo that shares one with others: its burst, 30 frames of the same jump make no trip and no theme, or the
    /// same picture loaded again (`SameShot`, Z711). See `shots(in:)`.
    public var shotOf: [AssetID: String]

    /// A place holding at least this share of the photos taken outside trips is "where the user
    /// lives". A quarter, so somebody living near a border (or who moved) has two.
    static let everydayShare = 0.25
    /// Fewer photos outside trips than this say nothing about where someone lives. Small on
    /// purpose: twelve photos taken at home make "Deutschland" no better an album.
    static let minimumEverydayPhotos = 5

    public init(everydayPlaces: Set<PlaceKey> = [], newHome: NewHome? = nil, photoCount: Int = 0, screenshotCount: Int = 0,
                shotOf: [AssetID: String] = [:]) {
        self.everydayPlaces = everydayPlaces
        self.newHome = newHome
        self.photoCount = photoCount
        self.screenshotCount = screenshotCount
        self.shotOf = shotOf
    }

    /// - Parameters:
    ///   - facts: the facts suggestions are made from.
    ///   - trips: all detected trips, also those too small for an album: their photos are not
    ///     everyday photos either.
    public init(facts: [AssetFacts], trips: [Trip]) {
        var onTrip = Set<AssetID>()
        for trip in trips { onTrip.formUnion(trip.albumAssetIDs) }
        let moved = NewHome.moved(in: facts)
        var photos = 0, screenshots = 0
        // Keys once per distinct place: working them out normalizes names, slow per photo.
        var placeCounts: [PlaceComponents: Int] = [:], sinceMove: [PlaceComponents: Int] = [:]
        for f in facts {
            if f.asset.isScreenshotLike { screenshots += 1 } else { photos += 1 }
            guard !onTrip.contains(f.id), let place = f.gpsPlace else { continue }
            placeCounts[place, default: 0] += 1
            if let moved, let date = f.asset.creationDate, date >= moved { sinceMove[place, default: 0] += 1 }
        }
        self.init(
            everydayPlaces: Self.everyday(placeCounts),
            newHome: moved.map { NewHome(since: $0, places: Self.everyday(sinceMove)) },
            photoCount: photos,
            screenshotCount: screenshots,
            shotOf: Self.sharedShots(of: facts)
        )
    }

    /// The countries, regions, districts and towns with their share of the everyday photos counted in `placeCounts`.
    private static func everyday(_ placeCounts: [PlaceComponents: Int]) -> Set<PlaceKey> {
        let everyday = placeCounts.values.reduce(0, +)
        guard everyday >= minimumEverydayPhotos else { return [] }
        var counts: [PlaceKey: Int] = [:]
        for (place, n) in placeCounts {
            for level in [PlaceLevel.country, .administrativeArea, .subAdministrativeArea, .locality] {
                if let key = place.key(at: level) { counts[key, default: 0] += n }
            }
        }
        let needed = Double(everyday) * everydayShare
        return Set(counts.filter { Double($0.value) >= needed }.keys)
    }

    public func isEveryday(_ key: PlaceKey) -> Bool { everydayPlaces.contains(key) }

    /// How many photos `ids` are for minimum sizes: every burst counts once, and so does a picture that was loaded again.
    public func shots(in ids: some Collection<AssetID>) -> Int { Self.shots(in: ids, sharing: shotOf) }

    public static func shots(in ids: some Collection<AssetID>, sharing shotOf: [AssetID: String]) -> Int {
        guard !shotOf.isEmpty else { return ids.count }
        var shared = Set<String>()
        var single = 0
        for id in ids {
            if let shot = shotOf[id] { shared.insert(shot) } else { single += 1 }
        }
        return single + shared.count
    }

    /// `shotOf` for `facts`. A copy of a photo from a burst belongs to that burst.
    public static func sharedShots(of facts: [AssetFacts]) -> [AssetID: String] {
        var shots: [AssetID: String] = [:]
        for f in facts {
            if let burst = f.asset.burstIdentifier { shots[f.id] = burst }
        }
        for (copy, original) in SameShot.copies(in: facts.lazy.map(\.asset)).sorted(by: { $0.key < $1.key }) {
            let shot = shots[original] ?? shots[copy] ?? original.rawValue
            (shots[original], shots[copy]) = (shot, shot)
        }
        return shots
    }

    /// `base`, or `perMille` of `count` when that is more.
    static func scaled(_ base: Int, perMille: Double, of count: Int) -> Int {
        max(base, Int((Double(count) * perMille / 1000).rounded()))
    }
}

/// The home of somebody who has moved. A quarter of all everyday photos (`LibraryProfile.everydayShare`) lies there only months later; until
/// then the town was suggested as an album (BEFUNDE Z731), and in another country every photo from home was „Ausland“ (Z732).
///
/// `AssetFacts.atHome` alone does not say where somebody lives: it is true at every place they are often at, also in the parents' town they go
/// to every other weekend. Without its album those photos would be in none, for they are no trips either. So the user has moved only when
/// - they are at home there now: the newest photo at home is from there,
/// - for `minimumStay` at least, and
/// - since then they were hardly ever at a place they had been at home at before (`mostDaysBack`).
public struct NewHome: Sendable, Hashable {
    /// The first photo at home there.
    public var since: Date
    /// The countries, regions, districts and towns with a quarter of the everyday photos since then.
    public var places: Set<PlaceKey>

    /// Eight weeks. Before that it could as well be a long holiday the user is not back from yet.
    static let minimumStay = 56
    /// Days at an earlier home for each day there: who has moved goes back now and then, about a weekend in five weeks. Somebody with one
    /// photo a month at home and every other weekend at the parents' has more than twice as many. A move missed costs little (the town stays
    /// suggested, as before), a wrong one takes the album of a town they love to go to.
    static let mostDaysBack = 0.1

    /// When the user moved to where they live now; nil: they did not, or it is not certain yet.
    static func moved(in facts: [AssetFacts], radius: Double = TripDetector.Configuration().homeRadiusMeters) -> Date? {
        let photos = facts.compactMap(Photo.init)
        guard let newest = photos.filter(\.atHome).max(by: { $0.date < $1.date }) else { return nil }
        let earlier = homes(in: photos, awayFrom: newest.place, radius: radius)
        guard !earlier.isEmpty else { return nil }
        // Days counted back from the newest photo at home: the first photo of each day there, and the days at an earlier home.
        var there: [Int: Date] = [:], back = Set<Int>()
        for p in photos where p.date <= newest.date {
            let day = Int(newest.date.timeIntervalSince(p.date) / 86_400)
            if earlier.contains(where: { GeoMath.distance($0, p.place) <= radius }) {
                back.insert(day)
            } else if p.atHome {
                there[day] = min(there[day] ?? p.date, p.date)
            }
        }
        var days = 0, daysBack = 0, since: Int?
        for day in back.union(there.keys).sorted() {
            if back.contains(day) { daysBack += 1 }
            guard there[day] != nil else { continue }
            days += 1
            if Double(daysBack) <= mostDaysBack * Double(days) { since = day }
        }
        return since.flatMap { $0 >= minimumStay ? there[$0] : nil }
    }

    /// The other places the user was at home at, each once. Two photos within the radius of one home are at most twice that far apart.
    private static func homes(in photos: [Photo], awayFrom home: GeoCoordinate, radius: Double) -> [GeoCoordinate] {
        photos.reduce(into: []) { homes, p in
            guard p.atHome, GeoMath.distance(p.place, home) > 2 * radius else { return }
            if !homes.contains(where: { GeoMath.distance($0, p.place) <= radius }) { homes.append(p.place) }
        }
    }

    /// A photo with a date and a place.
    private struct Photo {
        var date: Date, place: GeoCoordinate, atHome: Bool

        init?(_ facts: AssetFacts) {
            guard let date = facts.asset.creationDate, let place = facts.asset.usableLocation else { return nil }
            (self.date, self.place, atHome) = (date, place, facts.atHome)
        }
    }
}
