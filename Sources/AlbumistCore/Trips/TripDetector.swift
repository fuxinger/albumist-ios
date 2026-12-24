import Foundation

public enum TripKind: String, Sendable, Codable, CaseIterable {
    case dayTrip, weekendTrip, shortTrip, vacation, roadTrip
}

/// A detected trip (prompt §4.2). The date range is the span of the photos (`albumAssetIDs`), not
/// a proven arrival/departure.
public struct Trip: Hashable, Sendable, Codable, Identifiable {
    public var id: AlbumistID
    public var start: Date
    public var end: Date
    /// Members with GPS evidence away from the habitual area.
    public var geotaggedAssetIDs: [AssetID]
    /// Members without GPS proposed only by time window. Always need confirmation.
    public var inferredAssetIDs: [AssetID]
    public var centroid: GeoCoordinate
    public var maxDistanceFromHomeMeters: Double
    /// Number of distinct overnight areas (about 25 km apart, with photos on ≥1 evening).
    public var distinctStops: Int
    public var kind: TripKind
    /// The photos at the airport near home on the way out and back and at a change of planes there
    /// (`TripDetector.homeAirports`). Nil when there are none, and in trips stored by earlier builds.
    public var homeAirport: HomeAirport?

    /// „Fotos am Flughafen nahe zu Hause auf Hin- und Rückweg gehören ins Reise-Album“ (Fuchs 17.12.2026, E30-91 R4).
    /// They are taken at home (`AssetFacts.atHome`): they are in the trip's album and its count and days, and nothing else
    /// goes by them, not its name, its kind, its place on the map or whether it is a trip at all.
    public struct HomeAirport: Hashable, Sendable, Codable {
        /// Before the trip's first photo away and after its last one, each in time order.
        public var out: [AssetID]
        public var back: [AssetID]
        /// Between two photos of the trip: planes changed at the airport near home (Z391). Not in trips stored by earlier builds.
        public var changes: [ChangeOfPlanes] = []

        public init(out: [AssetID], back: [AssetID], changes: [ChangeOfPlanes] = []) {
            self.out = out
            self.back = back
            self.changes = changes
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            out = try container.decode([AssetID].self, forKey: .out)
            back = try container.decode([AssetID].self, forKey: .back)
            changes = try container.decodeIfPresent([ChangeOfPlanes].self, forKey: .changes) ?? []
        }
    }

    /// Photos at the airport near home in the middle of a trip, in time order.
    public struct ChangeOfPlanes: Hashable, Sendable, Codable {
        /// The trip's last photo away before them.
        public var after: AssetID
        public var photos: [AssetID]
    }

    /// The photos with a location that belong to its album, in time order.
    public var albumAssetIDs: [AssetID] {
        guard let homeAirport else { return geotaggedAssetIDs }
        guard !homeAirport.changes.isEmpty else { return homeAirport.out + geotaggedAssetIDs + homeAirport.back }
        var changes = homeAirport.changes[...]
        let trip = geotaggedAssetIDs.flatMap { id in
            guard let change = changes.first, change.after == id else { return [id] }
            changes = changes.dropFirst()
            return [id] + change.photos
        }
        return homeAirport.out + trip + homeAirport.back
    }
    public var allAssetIDs: [AssetID] { albumAssetIDs + inferredAssetIDs }
}

/// User corrections that survive re-analysis because they are expressed in time,
/// not in volatile ids (prompt §4.2: "Speichere solche Korrekturen dauerhaft").
public struct TripCorrections: Hashable, Sendable, Codable {
    /// Always split a trip at these instants.
    public var forcedBreaks: [Date] = []
    /// Never split inside these intervals (manual merge).
    public var forcedJoins: [DateInterval] = []
    /// Assets the user removed from trips.
    public var excludedAssets: Set<AssetID> = []

    public init(forcedBreaks: [Date] = [], forcedJoins: [DateInterval] = [], excludedAssets: Set<AssetID> = []) {
        self.forcedBreaks = forcedBreaks
        self.forcedJoins = forcedJoins
        self.excludedAssets = excludedAssets
    }
}

public struct TripDetector: Sendable {
    public struct Configuration: Sendable, Hashable, Codable {
        /// Photos closer than this to the habitual area count as "at home".
        public var homeRadiusMeters: Double = 30_000
        /// Split when there are no away-photos for longer than this. Between two places far from home
        /// (`farAwayMeters`) and far apart (`farApartMeters`) it counts in whole calendar days without a photo, not in
        /// hours (`maxPhotoFreeDays`): „zwei weit entfernte Ziele“ stay one trip „solange höchstens drei Tage ohne Foto
        /// dazwischen liegen und nichts zeigt, dass man zu Hause war“ (Fuchs 16.12.2026, E30-69 (2)); 72 hours split two
        /// days without a photo when the last photo before them was taken early in the morning (Z290). Places nearer to
        /// home or to each other keep the hours: weeks at work 200 km from home stay a trip each when the last photo of
        /// a week is 35 km from the workplace, and so do long weekends 160 km from home with three days at home without
        /// a photo between them (Fable review of Z290, M2, and round 2, M5).
        public var maxGap: TimeInterval = 3 * 86_400
        /// `maxGap` in whole days (settings of earlier builds store it in seconds); a value no day count can reach
        /// never splits by days, and nothing below 0.
        public var maxPhotoFreeDays: Int {
            guard maxGap.isFinite else { return maxGap > 0 ? .max : 0 }
            return Int(min(max(maxGap / 86_400, 0), Double(Int32.max)).rounded(.down))
        }
        /// Two places far from home (`farAwayMeters`) at least this far apart count the pause between them in days
        /// (`maxGap`): „zwei weit entfernte Ziele“ (E30-69 (2)), as far apart as two places of one stay far away may be
        /// at most (`maxGapFarAway`).
        public var farApartMeters: Double { farAwayMeters / 2 }
        /// Longer allowed gap when both sides are far away and close to each other
        /// (long vacation with photo-less days).
        public var maxGapFarAway: TimeInterval = 7 * 86_400
        public var farAwayMeters: Double = 300_000
        /// A trip ends when the user is back home for longer than this, counted from the first
        /// photo at home they can have taken on their own way home (`minimumTravelTime`).
        public var homeInterludeTolerance: TimeInterval = 10 * 3_600
        public var minPhotos: Int = 5
        /// Window around the trip in which non-GPS photos may be proposed.
        public var inferenceTolerance: TimeInterval = 2 * 3_600
        /// Window for the time-local habitual area (people move house).
        public var homeWindowDays: Int = 120

        public init() {}
    }

    public var configuration: Configuration
    public var calendar: Calendar

    public init(configuration: Configuration = .init(), calendar: Calendar = .albumistDefault) {
        self.configuration = configuration
        self.calendar = calendar
    }

    /// - Parameters:
    ///   - assets: all assets (with and without GPS).
    ///   - corrections: persisted user corrections.
    ///   - places: the user's answers to "Bist du hier öfter?".
    ///   - home: what the user set in "Dein Zuhause" (`HomeSettings.home(at:)`).
    ///   - excludeFromInference: returns true for assets that must never be added to a trip
    ///     purely by time (screenshots, messenger media, downloads – prompt §4.2).
    public func detect(
        in assets: [AssetSnapshot],
        corrections: TripCorrections = .init(),
        places: RecurringPlaceAnswers = .init(),
        home homeSettings: HomeSettings = .init(),
        excludeFromInference: (AssetSnapshot) -> Bool = { _ in false }
    ) -> [Trip] {
        analyse(in: assets, corrections: corrections, places: places, home: homeSettings, excludeFromInference: excludeFromInference).trips
    }

    /// Photos with a location between two `progress` calls.
    public static let progressEvery = 1_000

    /// The trips, every stay away (also those too small for a trip, to notice places the user
    /// goes to again and again), and the photos at the places the user said they are often at.
    /// `progress(grouped, of)`: photos with a location gone through so far, every
    /// `progressEvery` (the trips step's count, so it does not stand still on a large library:
    /// review of 11ef3e1, minor 3).
    public func analyse(
        in assets: [AssetSnapshot],
        corrections: TripCorrections = .init(),
        places: RecurringPlaceAnswers = .init(),
        home homeSettings: HomeSettings = .init(),
        excludeFromInference: (AssetSnapshot) -> Bool = { _ in false },
        progress: (_ grouped: Int, _ of: Int) -> Void = { _, _ in }
    ) -> TripAnalysis {
        // Never asked to stop, so it never throws.
        (try? analyse(in: assets, corrections: corrections, places: places, home: homeSettings,
                      excludeFromInference: excludeFromInference, progress: progress, stoppingWhen: { false }))
            ?? TripAnalysis(trips: [], stays: [], places: [])
    }

    /// `analyse`, given up with `CancellationError` as soon as `stop` says so: asked between the
    /// parts of the work and every `progressEvery` photos (review P4-07: a Pause waited for the
    /// whole of it, 6.3 s over 100,000 photos). Not stopped, the result is the same.
    public func analyse(
        in assets: [AssetSnapshot],
        corrections: TripCorrections = .init(),
        places: RecurringPlaceAnswers = .init(),
        home homeSettings: HomeSettings = .init(),
        excludeFromInference: (AssetSnapshot) -> Bool = { _ in false },
        progress: (_ grouped: Int, _ of: Int) -> Void = { _, _ in },
        stoppingWhen stop: () -> Bool
    ) throws -> TripAnalysis {
        func check() throws { if stop() { throw CancellationError() } }
        try check()
        let geotagged = Self.located(assets, corrections: corrections)
        guard !geotagged.isEmpty else { return TripAnalysis(trips: [], stays: [], places: []) }
        progress(0, geotagged.count)
        try check()

        let oftenHere = places.oftenHere
        let detection = habitualArea(of: geotagged, places: places)
        try check()
        // The home the user chose wins over the detection, date by date (`HomeSettings.home(at:)`).
        let home = HomeReference(detection: detection, settings: homeSettings, radius: configuration.homeRadiusMeters,
                                 extraHomes: oftenHere.map(\.center))

        struct Segment {
            var members: [AssetSnapshot] = []
            var lastAway: Date
            var lastCoordinate: GeoCoordinate
            /// Photos at home since the trip's last photo.
            var home: [(date: Date, coordinate: GeoCoordinate)] = []
            /// The places of its first and last photo in `geotagged`.
            var span: ClosedRange<Int>
            /// `Span.atHome` and `Span.joins`.
            var atHome: [ClosedRange<Int>] = [], joins: [Int] = []
        }

        var segments: [[AssetSnapshot]] = []
        var spans: [Span] = []
        /// Per segment: it starts where the user split a trip (Reise-Werkstatt).
        var splitBefore: [Bool] = []
        var current: Segment?
        var currentSplit = false

        func joinProtects(_ a: Date, _ b: Date) -> Bool {
            corrections.forcedJoins.contains { $0.contains(a) && $0.contains(b) }
        }
        func forcedBreakBetween(_ a: Date, _ b: Date) -> Bool {
            corrections.forcedBreaks.contains { $0 > a && $0 <= b }
        }
        /// The user moved on from one place they stayed at for weeks to the next one (digital
        /// nomad): a new trip starts, as if they had been back home in between.
        func movedOnBetween(_ a: Date, _ b: Date) -> Bool {
            home.movedOn.contains { $0 > a && $0 <= b }
        }

        for (index, asset) in geotagged.enumerated() {
            if index > 0, index % Self.progressEvery == 0 {
                progress(index, geotagged.count)
                try check()
            }
            let date = asset.creationDate!
            let coordinate = asset.usableLocation!
            let distanceHome = home.distanceToHome(coordinate, at: date)
            let isAway = distanceHome > configuration.homeRadiusMeters

            if isAway {
                if var seg = current {
                    // The photos belong to `seg` alone: held here too, each `append` below copied the whole trip, 53 s
                    // for one trip of 50,000 photos (a life on the road, E30-106 rule 1).
                    current = nil
                    let gap = date.timeIntervalSince(seg.lastAway)
                    let farApart = GeoMath.distance(coordinate, seg.lastCoordinate) >= configuration.farApartMeters
                    let bothFarFromHome = distanceHome > configuration.farAwayMeters
                        && home.distanceToHome(seg.lastCoordinate, at: seg.lastAway) > configuration.farAwayMeters
                    // One stay far away (7 days), or „zwei weit entfernte Ziele“ (days without a photo, E30-69 (2)).
                    let bothFar = bothFarFromHome && !farApart
                    let twoFarPlaces = bothFarFromHome && farApart
                    let tooLong = bothFar ? gap > configuration.maxGapFarAway
                        : twoFarPlaces ? Self.photoFreeDays(from: seg.lastAway, at: seg.lastCoordinate, to: date, at: coordinate)
                            > configuration.maxPhotoFreeDays
                        : gap > configuration.maxGap
                    // On to another place: any photo at home the user can have taken in between shows they were home.
                    let cameHome = cameHome(after: seg.lastAway, from: seg.lastCoordinate, photos: seg.home, before: date, at: coordinate,
                                            resuming: bothFar, anyPhotoEndsIt: farApart)
                        || wentHomeUnseen(from: seg.lastCoordinate, at: seg.lastAway, to: coordinate, at: date, home: home)
                    let protected = joinProtects(seg.lastAway, date)
                    let mustBreak = forcedBreakBetween(seg.lastAway, date)
                    let endsHere = tooLong || cameHome || movedOnBetween(seg.lastAway, date), naturalBreak = !protected && endsHere
                    if mustBreak || naturalBreak {
                        segments.append(seg.members)
                        spans.append(Span(trip: seg.span, atHome: seg.atHome, joins: seg.joins, isSplitOff: currentSplit))
                        splitBefore.append(currentSplit)
                        // Split again where the user had joined two trips: still a join, so each part gets the photos its trip had.
                        current = Segment(members: [asset], lastAway: date, lastCoordinate: coordinate, span: index...index,
                                          joins: endsHere && !naturalBreak ? [index] : [])
                        // Only the user's split made two parts here.
                        currentSplit = mustBreak && !naturalBreak
                    } else {
                        seg.members.append(asset)
                        seg.lastAway = date
                        seg.lastCoordinate = coordinate
                        if !seg.home.isEmpty { seg.atHome.append(seg.span.upperBound + 1...index - 1) }
                        if endsHere { seg.joins.append(index) }
                        seg.home = []
                        seg.span = seg.span.lowerBound...index
                        current = seg
                    }
                } else {
                    current = Segment(members: [asset], lastAway: date, lastCoordinate: coordinate, span: index...index)
                    currentSplit = false
                }
            } else if var seg = current {
                seg.home.append((date, coordinate))
                current = seg
            }
        }
        if let seg = current {
            segments.append(seg.members)
            spans.append(Span(trip: seg.span, atHome: seg.atHome, joins: seg.joins, isSplitOff: currentSplit))
            splitBefore.append(currentSplit)
        }
        progress(geotagged.count, geotagged.count)
        try check()

        // A trip the user split stays split into all its parts, however small a part is, as
        // long as the whole trip was big enough to be found (audit 2, 2.1): the workshop
        // promised exactly these parts.
        var keep = segments.map { $0.count >= configuration.minPhotos }
        var groupStart = 0
        for index in segments.indices {
            let endsGroup = index + 1 == segments.count || !splitBefore[index + 1]
            guard endsGroup else { continue }
            let group = groupStart...index
            if group.count > 1, group.reduce(0, { $0 + segments[$1].count }) >= configuration.minPhotos {
                for member in group { keep[member] = true }
            }
            groupStart = index + 1
        }
        let nonGeo = assets
            .filter { $0.usableLocation == nil && $0.creationDate != nil && !$0.isScreenshotLike && ($0.kind == .image || $0.kind == .video) }
            .filter { !corrections.excludedAssets.contains($0.id) && !excludeFromInference($0) }
            .sorted { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }
        let breaks = corrections.forcedBreaks.sorted()

        var trips: [Trip] = []
        var stays: [AwayStay] = []
        var visit = 0
        for (index, members) in segments.enumerated() {
            if index > 0, index % 100 == 0 { try check() }
            // Only the user's split separates this part from the one before: the same visit (`AwayStay.visit`).
            if !splitBefore[index] { visit = index }
            let photos = members.map { (date: $0.creationDate!, coordinate: $0.usableLocation!) }
            // Its destinations: as far apart as „zwei weit entfernte Ziele“ (E30-69), each counts for the question (E30-73).
            let places = RecurringPlaces.places(of: photos, calendar: calendar, apart: configuration.farApartMeters)
            var stay = AwayStay(start: photos.first!.date, end: photos.last!.date, mainPlace: places.first?.center ?? photos[0].coordinate,
                                photoCount: members.count, tripIndex: nil, visit: visit, otherPlaces: Array(places.dropFirst()))
            if keep[index] {
                stay.tripIndex = trips.count
                trips.append(makeTrip(members, home: home, nonGeo: nonGeo, breaks: breaks))
            }
            stays.append(stay)
        }
        // The part before one the user split off is kept as well (above), so the two stand next to each other.
        let flown = homeAirports(of: spans.indices.filter { keep[$0] }.map { spans[$0] }, in: geotagged, home: home, breaks: breaks)
        for (index, airport) in zip(trips.indices, flown) {
            guard let airport else { continue }
            trips[index].homeAirport = Trip.HomeAirport(out: airport.out.map { geotagged[$0].id }, back: airport.back.map { geotagged[$0].id },
                                                        changes: airport.changes.map { change in
                Trip.ChangeOfPlanes(after: geotagged[change.after].id, photos: change.photos.map { geotagged[$0].id })
            })
            if let first = airport.out.first { trips[index].start = geotagged[first].creationDate! }
            if let last = airport.back.last { trips[index].end = geotagged[last].creationDate! }
        }
        // Where the user lives: never a place album of its own, so these photos do not count
        // for "Länder und Orte" (decision Fuchs 15.11.: the home town and its surroundings, not
        // the whole home country).
        var atHome = Set<AssetID>()
        for (index, asset) in geotagged.enumerated() {
            if index % Self.progressEvery == 0 { try check() }
            if home.isAtHome(asset.usableLocation!, at: asset.creationDate!) { atHome.insert(asset.id) }
        }
        try check()
        let oftenVisited = placesOftenVisited(oftenHere, photos: geotagged, home: home)
        try check()
        return TripAnalysis(trips: trips, stays: stays, places: oftenVisited,
                            atHome: atHome,
                            detectedHome: detection.mainHome(at: geotagged.last!.creationDate!))
    }

    /// The home `analyse` finds (`TripAnalysis.detectedHome`), without the trips: from the days
    /// with photos alone, a small part of the work. Days count on `calendar`'s clock, so the
    /// home found can differ from clock to clock; the analysis asks this to choose the clock it
    /// detects the trips on (second review of P1-15).
    /// `progress(grouped, of)`: said once, before the work, with `analyse`'s count at 0 (the
    /// trips step names its count while it chooses the clock).
    public func detectedHome(in assets: [AssetSnapshot], corrections: TripCorrections = .init(),
                             places: RecurringPlaceAnswers = .init(),
                             progress: (_ grouped: Int, _ of: Int) -> Void = { _, _ in }) -> DetectedHome? {
        // Never asked to stop, so it never throws.
        (try? detectedHome(in: assets, corrections: corrections, places: places, progress: progress, stoppingWhen: { false })) ?? nil
    }

    /// `detectedHome`, given up with `CancellationError` as soon as `stop` says so (asked
    /// before and after the days are grouped). Not stopped, the result is the same.
    public func detectedHome(in assets: [AssetSnapshot], corrections: TripCorrections = .init(),
                             places: RecurringPlaceAnswers = .init(),
                             progress: (_ grouped: Int, _ of: Int) -> Void = { _, _ in },
                             stoppingWhen stop: () -> Bool) throws -> DetectedHome? {
        if stop() { throw CancellationError() }
        let geotagged = Self.located(assets, corrections: corrections)
        guard let last = geotagged.last?.creationDate else { return nil }
        progress(0, geotagged.count)
        if stop() { throw CancellationError() }
        let area = habitualArea(of: geotagged, places: places)
        if stop() { throw CancellationError() }
        return area.mainHome(at: last)
    }

    /// The photos the trips are detected from: with a date and a location, no screenshots,
    /// none the user took out; in time order.
    private static func located(_ assets: [AssetSnapshot], corrections: TripCorrections) -> [AssetSnapshot] {
        assets
            .filter { $0.usableLocation != nil && $0.creationDate != nil && !$0.isScreenshotLike && !corrections.excludedAssets.contains($0.id) }
            .sorted { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }
    }

    /// Where the user lived when. A place the user is often at counts like the habitual area,
    /// at every time: its stays are not trips, and an excursion from there starts there. A place
    /// the user called trips keeps its short stays away (Z219).
    private func habitualArea(of located: [AssetSnapshot], places: RecurringPlaceAnswers) -> HabitualArea {
        HabitualArea(assets: located, calendar: calendar, windowDays: configuration.homeWindowDays,
                     homeRadius: configuration.homeRadiusMeters, extraHomes: places.oftenHere.map(\.center),
                     tripPlaces: places.staysAreTrips.map(\.center))
    }

    /// Whether the photos at home between a trip's photo (`lastAway` at `last`) and the next one
    /// (`next` at `coordinate`) show that the user came home, so the trip ended there.
    ///
    /// Only photos the user can have taken on a round trip count: home reached since the last
    /// trip photo, and the next one reached after them (`minimumTravelTime` both ways). Three
    /// photos sent from home in the middle of a week in Rome cut it in two albums (review
    /// P1-14). The trip ends when the next photo comes more than `homeInterludeTolerance` after
    /// the first of them. When the trip goes on where it stopped, far from home (`resuming`),
    /// that is not enough: photos from home in the afternoon and evening with Rome again the next
    /// morning cut it 16 + 16 (second review). There the user must have been able to stay at home
    /// a whole day (`dayAtHome`): from coming home after the trip's last photo to leaving for its
    /// next one, each way as fast as it goes. That day held a night at home, wherever midnight
    /// falls. Calendar days of the detection's clock decided that before (photos at home on two
    /// days, or on a day between two days of the trip), so the same photos some hours later made
    /// one trip of two (A148 F2, Z296). A stay of `longStayAtHome` from its first photo ends it too.
    /// Between two places far apart (`anyPhotoEndsIt`, `farApartMeters`) any such photo ends the trip, however soon the next
    /// one comes: „… und nichts zeigt, dass man zu Hause war“ (E30-69 (2)), and one photo at home less than ten hours before
    /// leaving again parts two trips (Fuchs 17.12.2026, E30-91 R11): three photos at home on the morning of the next flight
    /// kept Rom and Basel in one album (BEFUNDE Z374). Not a photo at the airport next to home, where one changes planes
    /// too: it needs the ten hours.
    func cameHome(after lastAway: Date, from last: GeoCoordinate, photos: [(date: Date, coordinate: GeoCoordinate)],
                  before next: Date, at coordinate: GeoCoordinate, resuming: Bool, anyPhotoEndsIt: Bool = false) -> Bool {
        let possible = photos.filter { photo in
            photo.date.timeIntervalSince(lastAway) >= Self.minimumTravelTime(meters: GeoMath.distance(last, photo.coordinate))
                && next.timeIntervalSince(photo.date) >= Self.minimumTravelTime(meters: GeoMath.distance(photo.coordinate, coordinate))
        }
        guard let first = possible.first else { return false }
        if anyPhotoEndsIt, possible.contains(where: { Airports.airport(at: $0.coordinate) == nil }) { return true }
        guard next.timeIntervalSince(first.date) > configuration.homeInterludeTolerance else { return false }
        guard resuming else { return true }
        // Rome on Friday and Sunday with photos at home only on the Saturday is two trips (third
        // review), whenever on that day they were taken: the user can have been home all day.
        // Photos from home on the afternoon of the trip's last photo with Rome again the next day
        // are not (Fable review of Z296, S1): the ways there and back leave less than a day.
        return next.timeIntervalSince(first.date) >= Self.longStayAtHome || possible.contains { photo in
            next.timeIntervalSince(lastAway) - Self.minimumTravelTime(meters: GeoMath.distance(last, photo.coordinate))
                - Self.minimumTravelTime(meters: GeoMath.distance(photo.coordinate, coordinate)) >= Self.dayAtHome
        }
    }

    /// A stay at home this long ends a trip far away even when no photo shows the night there
    /// (a weekend at home with one photo on Friday evening).
    static let longStayAtHome: TimeInterval = 36 * 3_600

    /// The time at home that holds a night there, whatever the clock: photos at home end a trip
    /// going on where it stopped when the user can have stayed this long (Z296).
    static let dayAtHome: TimeInterval = 24 * 3_600

    /// The fastest anyone gets from a trip back home: by plane at 900 km/h with half an hour on
    /// the ground, or over land at 250 km/h, whichever is quicker (Rome to Munich, 700 km:
    /// 1 h 17 min). A photo with the location of home taken sooner after the trip's last photo
    /// was not taken by the user on their way home: a photo sent from home and saved, or a
    /// family member's photo in a shared library (review P1-14).
    static func minimumTravelTime(meters: Double) -> TimeInterval {
        guard meters > 0 else { return 0 }
        let overLand = meters / (250_000 / 3_600)
        let flying = 30 * 60 + meters / (900_000 / 3_600)
        return min(overLand, flying)
    }

    /// Within a day trip of the habitual area: a place the user can go to and come back from
    /// on one day.
    static let dayTripReachMeters: Double = 150_000
    /// A whole day without a single photo.
    static let silentDay: TimeInterval = 24 * 3_600

    /// The calendar days between the day of `last` (taken at `from`) and the day of `next` (taken at `to`), both not
    /// counted: 0 on the same or the next day, 2 from Monday to Thursday, whatever the hours (E30-69 (2), Z290). Each
    /// photo's day is read on the clock of its own place (`solarDay`), as the photos show their days („Ortszeit wie in
    /// Apple Fotos“, 19.11.2026): on the home clock an evening photo in America or a morning photo in Asia fell on the
    /// neighbouring day, and the trips changed with the home clock (Fable review of Z290, M1).
    static func photoFreeDays(from last: Date, at from: GeoCoordinate, to next: Date, at to: GeoCoordinate) -> Int {
        max(0, solarDay(next, at: to) - solarDay(last, at: from) - 1)
    }

    /// The calendar day of `date` (days since 1 January 2001, `LocalTime.day`) on the solar clock of `place`
    /// (`solarHours`). It needs nothing but the photo, so it is the same offline, in every analysis and before the places
    /// know their time zones (they come later in the analysis and would make a second analysis differ from the first).
    /// Legal clocks are mostly ahead of it, up to three hours (summer time; Spain and France on Central European Time;
    /// western China on Beijing time): a photo taken up to three hours after midnight there can count for the day before.
    static func solarDay(_ date: Date, at place: GeoCoordinate) -> Int {
        LocalTime.day(date.addingTimeInterval(solarHours(at: place) * 3_600))
    }

    /// Hours ahead of UTC on the solar clock of `place`: a whole hour for every 15 degrees of longitude, on the side of
    /// the date line the place counts its days with (`DateLine`): Samoa at 172° west is 13 hours ahead, not 11 behind,
    /// like Fiji next to it (Fable review of Z290 round 2, M4).
    static func solarHours(at place: GeoCoordinate) -> Double {
        let hours = (place.longitude / 15).rounded()
        switch DateLine.side(of: place) {
        case .asia where hours < 0: return hours + 24
        case .americas where hours > 0: return hours - 24
        default: return hours
        }
    }

    /// Most people take no photo at home on the evening they come back. Two stays at different
    /// places with no photo in between are still two outings when the user most likely slept
    /// at home in between (simulated library: the parents' town on Saturday and the lake on
    /// Sunday became one weekend trip, a day in Innsbruck two days after Sardinia part of it):
    /// - a night lay between them and the way from one to the other passes the habitual area
    ///   anyway (at most `2 × homeRadius` longer than the direct way), or
    /// - a whole day passed without a photo and one of them is within a day trip of the
    ///   habitual area.
    /// Stops of one journey far from home (a road trip, a semester's weekends) are never split
    /// this way: home is not on their way and they are out of day-trip reach.
    private func wentHomeUnseen(from a: GeoCoordinate, at aDate: Date, to b: GeoCoordinate, at bDate: Date, home: HomeReference) -> Bool {
        let apart = GeoMath.distance(a, b)
        guard apart > configuration.homeRadiusMeters else { return false }
        let gap = bDate.timeIntervalSince(aDate)
        if gap > configuration.homeInterludeTolerance,
           home.wayViaHome(a, b, at: bDate) <= apart + 2 * configuration.homeRadiusMeters { return true }
        if gap >= Self.silentDay,
           min(home.distanceToHome(a, at: aDate), home.distanceToHome(b, at: bDate)) <= Self.dayTripReachMeters { return true }
        return false
    }

    /// The photos of each place the user is often at: the stays there that would otherwise be
    /// trips. Within the habitual radius of the place, closer to it than to the habitual area of
    /// that time (a place near the usual one does not take everyday photos away from it), and
    /// not from a time the place was part of the habitual area itself (the town the user
    /// lived in before moving away and now visits).
    private func placesOftenVisited(_ answers: [PlaceAnswer], photos: [AssetSnapshot], home: HomeReference) -> [RecurringPlace] {
        guard !answers.isEmpty else { return [] }
        var members = [[AssetSnapshot]](repeating: [], count: answers.count)
        for asset in photos {
            let coordinate = asset.usableLocation!, date = asset.creationDate!
            let distances = answers.map { GeoMath.distance($0.center, coordinate) }
            guard let nearest = distances.indices.min(by: { distances[$0] < distances[$1] }),
                  distances[nearest] <= configuration.homeRadiusMeters,
                  distances[nearest] < home.distanceToUsualHome(coordinate, at: date),
                  home.distanceToUsualHome(answers[nearest].center, at: date) > configuration.homeRadiusMeters else { continue }
            members[nearest].append(asset)
        }
        return answers.indices.compactMap { index in
            let assets = members[index]
            guard let first = assets.first?.creationDate, let last = assets.last?.creationDate else { return nil }
            return RecurringPlace(
                id: answers[index].id,
                center: answers[index].center,
                name: answers[index].name,
                assetIDs: assets.map(\.id),
                distinctDays: Set(assets.map { calendar.startOfDay(for: $0.creationDate!) }).count,
                firstDate: first,
                lastDate: last,
                kind: answers[index].kind
            )
        }
    }

    private func makeTrip(_ members: [AssetSnapshot], home: HomeReference, nonGeo: [AssetSnapshot], breaks: [Date]) -> Trip {
        let start = members.first!.creationDate!
        let end = members.last!.creationDate!
        let coordinates = members.map { $0.usableLocation! }
        let centroid = GeoMath.centroid(coordinates) ?? coordinates[0]
        // Without a known home (a small library, or GPS only on trips) the distance is
        // "far", not infinite: infinity cannot be stored as JSON and failed every run.
        let maxDistance = zip(members, coordinates).map { min(home.distanceToHome($1, at: $0.creationDate!), .greatestFiniteMagnitude) }.max() ?? 0

        // Inferred members: binary search the time window. A split by the user is a hard
        // edge: a photo without GPS belongs to the part on its side only (audit 2, 2.2).
        var lower = start.addingTimeInterval(-configuration.inferenceTolerance)
        var upper = end.addingTimeInterval(configuration.inferenceTolerance)
        var upperIsOpen = false
        if let edge = breaks.last(where: { $0 <= start }), edge > lower { lower = edge }
        if let edge = breaks.first(where: { $0 > end }), edge <= upper {
            upper = edge
            upperIsOpen = true
        }
        var lo = 0, hi = nonGeo.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if nonGeo[mid].creationDate! < lower { lo = mid + 1 } else { hi = mid }
        }
        var inferred: [AssetID] = []
        var i = lo
        while i < nonGeo.count, upperIsOpen ? nonGeo[i].creationDate! < upper : nonGeo[i].creationDate! <= upper {
            inferred.append(nonGeo[i].id)
            i += 1
        }

        let (kind, stops) = Self.classify(dates: members.map { $0.creationDate! }, coordinates: coordinates, calendar: calendar)

        return Trip(
            id: .stable("trip", members.first!.id.rawValue),
            start: start,
            end: end,
            geotaggedAssetIDs: members.map(\.id),
            inferredAssetIDs: inferred,
            centroid: centroid,
            maxDistanceFromHomeMeters: maxDistance,
            distinctStops: stops,
            kind: kind
        )
    }

    /// The hour a night out ends (see `classify`).
    static let nightEndsHour = 4

    /// Kind of a trip from its photos (sorted by date) and the number of distinct overnight
    /// stops. Days and evening hours are counted in `calendar`, which should use the
    /// destination's time zone when it is known: an evening flight home across midnight is
    /// still a day trip there. The days are calendar days on that zone's clock, however many
    /// hours a day has when the clocks change (Z190).
    public static func classify(dates: [Date], coordinates: [GeoCoordinate], calendar: Calendar) -> (kind: TripKind, stops: Int) {
        guard let start = dates.first, let end = dates.last else { return (.dayTrip, 1) }
        // Distinct stops: places about 25 km apart where photos were taken in the evening or at night.
        let (place, places) = Self.stops(of: coordinates)
        var nights: [Int: Set<Date>] = [:]
        for (index, date) in dates.enumerated() {
            let hour = calendar.component(.hour, from: date)
            if hour >= 18 || hour < 6 { nights[place[index], default: []].insert(calendar.startOfDay(for: date)) }
        }
        // A stay at one place with a few excursions (a semester with weekend trips, a holiday
        // flat with a night elsewhere) is not a road trip: one stop holds most evenings.
        let eveningCount = nights.values.reduce(0) { $0 + $1.count }
        let mainStopShare = eveningCount > 0 ? Double(nights.values.map(\.count).max() ?? 0) / Double(eveningCount) : 0

        // The days are counted on the wall clock (`LocalTime`): the zone's local time read in UTC,
        // where every day has 24 hours. In real time a day can have 25 (clocks back: 03:30 is four
        // and a half hours after midnight) or begin at 01:00 (clocks forward at midnight), and
        // the trip was a day too long or too short (Z190).
        let wall = LocalTime.wallCalendar(calendar)
        let startDay = wall.startOfDay(for: LocalTime.wallClock(start, in: calendar.timeZone))
        // An outing that runs past midnight (a concert, New Year's Eve) still ends on the day it
        // began: photos before 4 a.m. on the last day belong to the evening before.
        let endClock = LocalTime.wallClock(end, in: calendar.timeZone)
        let lastDay = wall.startOfDay(for: endClock)
        let lateNight = wall.component(.hour, from: endClock) < Self.nightEndsHour
        let endDay = max(startDay, lateNight ? lastDay.addingTimeInterval(-86_400) : lastDay)   // the day before on the wall clock
        let dayCount = (wall.dateComponents([.day], from: startDay, to: endDay).day ?? 0) + 1
        let kind: TripKind
        if dayCount == 1 {
            kind = .dayTrip
        } else if nights.count >= 3 && places >= 4 && dayCount >= 3 && mainStopShare < 0.5 {
            kind = .roadTrip
        } else if dayCount <= 3 && (startDay...endDay).containsWeekend(wall) {
            kind = .weekendTrip
        } else if dayCount <= 3 {
            kind = .shortTrip
        } else {
            kind = .vacation
        }
        return (kind, max(nights.count, 1))
    }

    /// Photos this near to a stop are at it: a town and its outskirts, the next town not.
    static let stopRadiusMeters = 25_000.0

    /// The stop of each of `coordinates` (in time order), numbered as they come, and how many there are. A photo farther
    /// than `stopRadiusMeters` from every stop so far is the next one; every other belongs to the nearest. By distance, not
    /// by the cells of a fixed grid: a town on the corner of four cells was four stops, so a week in Kapstadt became a
    /// „Westkap-Roadtrip“ (10 of 163 towns with photos up to 5 km around their centre, BEFUNDE Z348).
    static func stops(of coordinates: [GeoCoordinate]) -> (stop: [Int], count: Int) {
        var centers: [GeoCoordinate] = []
        let reach = stopRadiusMeters / GeoMath.metersPerDegreeLatitude
        let stop = coordinates.map { c -> Int in
            var nearest: (index: Int, meters: Double)?
            for (index, center) in centers.enumerated() where abs(center.latitude - c.latitude) <= reach {
                let meters = GeoMath.distance(center, c)
                if meters <= stopRadiusMeters, meters < nearest?.meters ?? .infinity { nearest = (index, meters) }
            }
            if let nearest { return nearest.index }
            centers.append(c)
            return centers.count - 1
        }
        return (stop, centers.count)
    }

    /// The trips with kind and stops counted in their destination's time zone (the most
    /// common one among their photos' places), where that differs from `calendar`'s.
    public static func inDestinationTime(_ trips: [Trip], assets: [AssetID: AssetSnapshot], timeZones: [AssetID: String], calendar: Calendar) -> [Trip] {
        trips.map { trip in
            guard let identifier = trip.destinationZone({ timeZones[$0] }),
                  let zone = TimeZone(identifier: identifier), zone.identifier != calendar.timeZone.identifier else { return trip }
            var local = calendar
            local.timeZone = zone
            let members = trip.geotaggedAssetIDs.compactMap { assets[$0] }
                .compactMap { a -> (Date, GeoCoordinate)? in
                    guard let date = a.creationDate, let c = a.usableLocation else { return nil }
                    return (date, c)
                }
                .sorted { $0.0 < $1.0 }
            guard !members.isEmpty else { return trip }
            var result = trip
            (result.kind, result.distinctStops) = classify(dates: members.map(\.0), coordinates: members.map(\.1), calendar: local)
            return result
        }
    }
}

extension Trip {
    /// The time zone of the trip's destination: the most common one among its photos' places
    /// (`zone`: a photo's zone, nil where its place tells none), of two as common the first by
    /// name. Its days are counted in it (`TripDetector.inDestinationTime`), and its photos
    /// without a place are read on it (`PhotoClocks`).
    public func destinationZone(_ zone: (AssetID) -> String?) -> String? {
        var counts: [String: Int] = [:]
        for id in geotaggedAssetIDs { if let z = zone(id) { counts[z, default: 0] += 1 } }
        return counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) })?.key
    }
}

private extension ClosedRange where Bound == Date {
    /// Whether one of the days from `lowerBound` to `upperBound` (starts of days) is a weekend
    /// day in `calendar` (`classify` gives its wall-clock calendar: days of 24 hours, Z190).
    func containsWeekend(_ calendar: Calendar) -> Bool {
        var day = lowerBound
        while day <= upperBound {
            if calendar.isDateInWeekend(day) { return true }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        return false
    }
}

/// The user's habitual area ("gewöhnlicher Aufenthaltsbereich"), computed time-locally
/// so that moving house does not turn the old or new home into a "trip".
/// Its place at the end of the library is shown in the settings as the detected home ("Dein
/// Zuhause"), where the user can confirm or correct it (`HomeSettings`); trips and the ring
/// ask it only for the dates the user left to the detection (`HomeReference`).
///
/// A place is habitual around a date when it holds a quarter of the photo days of the
/// surrounding months, spread over three weeks or more. This refines it:
/// - A long stay away that the user comes back from (semester, sabbatical, Work & Travel, a
///   month on a long journey) is time away, not a new home: its days do not make its place
///   habitual, and the place the user came from stays habitual meanwhile. Moving house is
///   told apart by the missing return; a stay longer than a year is a move even with one.
/// - A short stay away (a holiday) that made its place habitual only through its own days is
///   time away too, when the user was at home right before and after it (Z193).
/// - A town of holidays that is habitual on none of its own photo days is so on no other day (Z327).
/// - Places the user said they are often at count at every time.
struct HabitualArea: Sendable {
    /// `number`: the day counted from 1 January 2001 in the calendar's time zone, for distances in days.
    private struct Day { let day: Date; let number: Int; let coordinate: GeoCoordinate; var cluster: Int }
    /// A stay at one place: its first and last photo day and the indices of the days between.
    private struct Stay { let start: Date; let end: Date; let days: Range<Int> }
    /// The user lived at `cluster` from `start` to `end` (photo days) and came back to `home`. `isOpen`: there is no photo day after it
    /// yet that says so (`placeBefore`, `visitsOnTheWay`).
    struct Sojourn: Sendable, Hashable { var cluster: Int; var start: Date; var end: Date; var home: Int; var isOpen = false }

    private var days: [Day] = []
    /// Per day: it counts toward its place being habitual (days of a sojourn do not).
    private var counts: [Bool] = []
    private var clusterCentroids: [GeoCoordinate] = []
    private let windowDays: Int
    private let calendar: Calendar
    private let homeRadius: Double
    private let extraHomes: [GeoCoordinate]
    /// The places the user called trips („Nein, das sind Reisen“, or taken back in „Dein Zuhause“, Z219);
    /// `answeredTripClusters` leaves out the place the user is at most.
    private var tripClusters: Set<Int> = []
    private var homesByDay: [Date: [Int]] = [:]
    private var globalHome: Int?
    /// Counting photo days per cluster, ascending, and their day numbers (`Day.number`).
    private var clusterDays: [[Date]] = []
    private var clusterDayNumbers: [[Int]] = []
    private var requireSpread = false
    private(set) var sojourns: [Sojourn] = []
    /// Instants where a long time away is split: the user moved on from one place they stayed
    /// at for weeks to the next without coming back in between (digital nomad, a long
    /// journey with long stops). Each such stay is its own trip.
    private(set) var movedOn: [Date] = []
    /// Per place of the area its photo days (`stays`), those of a stay away too.
    private var allClusterDays: [[Date]] = []

    /// A place only counts as home when its photo days inside the window lie at least this
    /// far apart. A burst of holiday days (one trip, even a long one) never makes a place
    /// "home", which matters for people who mostly take photos while travelling.
    static let minimumHomeSpread: TimeInterval = 21 * 86_400
    /// Photo days at one place at most this far apart belong to one stay there. Three weeks:
    /// a Christmas visit home does not end a semester abroad, a monthly visit is a new stay.
    static let stayGap: TimeInterval = 21 * 86_400
    /// A stay away that ends with a return counts as time away up to this length; a longer one
    /// is a move (two years abroad, then back).
    static let maximumSojourn: TimeInterval = 365 * 86_400
    /// How far before and after a stay the place the user came from and went back to is looked for.
    static let returnHorizon: TimeInterval = 365 * 86_400

    /// - Precondition: `assets` are in time order (`TripDetector.analyse` sorts them by date and
    ///   id). The point of a day with more than `GeoMath.daySample` photos is taken from photos
    ///   spread over the day in this order; out of order, the sample would not cover the day.
    /// `tripPlaces`: the centers of the places whose short stays stay trips (`tripClusters`).
    init(assets: [AssetSnapshot], calendar: Calendar, windowDays: Int, homeRadius: Double = 30_000, extraHomes: [GeoCoordinate] = [],
         tripPlaces: [GeoCoordinate] = []) {
        self.calendar = calendar
        self.windowDays = windowDays
        self.homeRadius = homeRadius
        self.extraHomes = extraHomes
        var perDay: [Date: [GeoCoordinate]] = [:]
        for asset in assets {
            guard let c = asset.usableLocation, let d = asset.creationDate else { continue }
            perDay[calendar.startOfDay(for: d), default: []].append(c)
        }
        // One representative point per day (`GeoMath.dayPoint`): of up to 15 photos spread over
        // the whole day in time order, the one with the most others within 1 km, the most
        // central among equals. The place of most of the day's photos wins, not the first 15
        // (review 18.11.2026, G1-02).
        let dayPoints = perDay.map { day, coordinates -> (Date, GeoCoordinate) in
            (day, GeoMath.dayPoint(coordinates) ?? coordinates[0])
        }.sorted { $0.0 < $1.0 }

        let clusterer = GeoClusterer(epsilonMeters: 15_000, minPoints: 3)
        let result = clusterer.cluster(dayPoints.map(\.1))
        var labels = [Int](repeating: -1, count: dayPoints.count)
        for (ci, cluster) in result.clusters.enumerated() {
            for m in cluster.memberIndices { labels[m] = ci }
        }
        clusterCentroids = result.clusters.map(\.centroid)
        tripClusters = Self.clusters(of: clusterCentroids, near: tripPlaces)
        days = dayPoints.enumerated().map { Day(day: $1.0, number: Self.dayNumber($1.0, in: calendar), coordinate: $1.1, cluster: labels[$0]) }
        allClusterDays = [[Date]](repeating: [], count: result.clusters.count)
        for d in days where d.cluster >= 0 { allClusterDays[d.cluster].append(d.day) }
        // Spread is only demanded once some place shows it; a library of a few weeks keeps
        // the plain majority rule (otherwise its home would turn into one long trip).
        requireSpread = allClusterDays.contains { ($0.last ?? .distantPast).timeIntervalSince($0.first ?? .distantPast) >= Self.minimumHomeSpread }

        let longStaysAway = findSojourns(allClusterDays)
        sojourns = longStaysAway.whole
        findHabitualDays()
        // Second pass only when a holiday made its own place habitual (Z193), also as part of a
        // long stay there with days at home between (Z255).
        let away = findShortStaysAway(allClusterDays) + visitsAway(longStaysAway.visits)
        let closed = away.filter { !$0.isOpen }
        if !closed.isEmpty {
            sojourns += closed
            findHabitualDays()
        }
        makeLongStaysWhole(allClusterDays)
        makeVisitsWhole()
        leaveOutHolidayTowns(allClusterDays, photos: perDay)
        addOpenStays(away.filter(\.isOpen))
        movedOn = movedOn(after: Self.minimumHomeSpread) { distanceToHome($0, at: $1) <= homeRadius }
    }

    /// The days that count for their place, the global home and the habitual places of every
    /// photo day, from the sojourns found so far.
    private mutating func findHabitualDays() {
        counts = days.map { d in !sojourns.contains { $0.cluster == d.cluster && $0.start <= d.day && d.day <= $0.end } }
        clusterDays = Array(repeating: [], count: clusterCentroids.count)
        clusterDayNumbers = Array(repeating: [], count: clusterCentroids.count)
        for (i, d) in days.enumerated() where d.cluster >= 0 && counts[i] {
            clusterDays[d.cluster].append(d.day)
            clusterDayNumbers[d.cluster].append(d.number)
        }

        var global: [Int: Int] = [:]
        for (i, d) in days.enumerated() where d.cluster >= 0 && counts[i] && isSpread(d.cluster, from: .distantPast, to: .distantFuture) {
            global[d.cluster, default: 0] += 1
        }
        globalHome = nil
        if let best = global.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) }), best.value >= 5 { globalHome = best.key }

        // Sliding window over the sorted days: O(days) instead of O(days²). Every photo day
        // counts in the total, only counting days count for their place.
        homesByDay = [:]
        let window = Double(windowDays) * 86_400
        var lo = 0, hi = 0
        var perCluster: [Int: Int] = [:]
        for d in days {
            while hi < days.count && days[hi].day <= d.day.addingTimeInterval(window) {
                if days[hi].cluster >= 0 && counts[hi] { perCluster[days[hi].cluster, default: 0] += 1 }
                hi += 1
            }
            while lo < hi && days[lo].day < d.day.addingTimeInterval(-window) {
                if days[lo].cluster >= 0 && counts[lo] { perCluster[days[lo].cluster, default: 0] -= 1 }
                lo += 1
            }
            let lower = d.day.addingTimeInterval(-window), upper = d.day.addingTimeInterval(window)
            let candidates = perCluster.filter { $0.value > 0 && isSpread($0.key, from: lower, to: upper) }
            homesByDay[d.day] = Self.select(counts: candidates, total: hi - lo, returnedTo: returnHomes(at: d.day), fallback: globalHome)
        }
    }

    /// Home clusters around `date`: clusters holding ≥ 25 % of the photo days in the window.
    private func homeClusters(at date: Date) -> [Int] {
        let center = calendar.startOfDay(for: date)
        if let cached = homesByDay[center] { return cached }
        return computeHomeClusters(center: center)
    }

    private func computeHomeClusters(center: Date) -> [Int] {
        guard !days.isEmpty else { return [] }
        let lower = center.addingTimeInterval(-Double(windowDays) * 86_400)
        let upper = center.addingTimeInterval(Double(windowDays) * 86_400)
        var perCluster: [Int: Int] = [:]
        var total = 0
        for (i, d) in days.enumerated() where d.day >= lower && d.day <= upper {
            total += 1
            if d.cluster >= 0 && counts[i] { perCluster[d.cluster, default: 0] += 1 }
        }
        return Self.select(counts: perCluster.filter { isSpread($0.key, from: lower, to: upper) }, total: total,
                           returnedTo: returnHomes(at: center), fallback: globalHome)
    }

    /// The places the user came from and went back to, during their sojourns at `day`.
    private func returnHomes(at day: Date) -> [Int] {
        sojourns.filter { $0.start <= day && day <= $0.end }.map(\.home)
    }

    /// True if the cluster's photo days between `lower` and `upper` span at least `minimumHomeSpread`.
    private func isSpread(_ cluster: Int, from lower: Date, to upper: Date) -> Bool {
        guard requireSpread else { return true }
        let list = clusterDays[cluster]
        var lo = 0, hi = list.count
        while lo < hi { let mid = (lo + hi) / 2; if list[mid] < lower { lo = mid + 1 } else { hi = mid } }
        let first = lo
        lo = first; hi = list.count
        while lo < hi { let mid = (lo + hi) / 2; if list[mid] <= upper { lo = mid + 1 } else { hi = mid } }
        let last = lo - 1
        guard first < list.count, last >= first else { return false }
        return list[last].timeIntervalSince(list[first]) >= Self.minimumHomeSpread
    }

    private static func select(counts: [Int: Int], total: Int, returnedTo: [Int], fallback: Int?) -> [Int] {
        let threshold = max(3, Int(Double(total) * 0.25))
        let homes = Set(counts.filter { $0.value >= threshold }.map(\.key)).union(returnedTo).sorted()
        if homes.isEmpty, let fallback { return [fallback] }
        return homes
    }

    /// Distance to the habitual area or to a place the user is often at, whichever is closer.
    func distanceToHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        let usual = distanceToUsualHome(coordinate, at: date)
        return extraHomes.reduce(usual) { min($0, GeoMath.distance($1, coordinate)) }
    }

    /// The centres of the habitual area at `date` (several near a border or during a long stay away).
    func centers(at date: Date) -> [GeoCoordinate] {
        homeClusters(at: date).map { clusterCentroids[$0] }
    }

    /// The home at `date` as the settings show it: the habitual place with the most photo days,
    /// and since when it has been habitual without a break (the move there).
    func mainHome(at date: Date) -> DetectedHome? {
        let homes = homeClusters(at: date)
        guard let best = homes.max(by: { (clusterDays[$0].count, -$0) < (clusterDays[$1].count, -$1) }) else { return nil }
        let end = calendar.startOfDay(for: date)
        var since: Date?
        var always = true
        for d in days.reversed() where d.day <= end {
            guard homesByDay[d.day]?.contains(best) == true else { always = false; break }
            since = d.day
        }
        return DetectedHome(center: clusterCentroids[best], since: always ? nil : since, photoDays: clusterDays[best].count)
    }

    /// Distance to the habitual area alone, without the places the user is often at.
    func distanceToUsualHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        let homes = homeClusters(at: date)
        guard !homes.isEmpty else { return .infinity }
        return homes.map { GeoMath.distance(clusterCentroids[$0], coordinate) }.min() ?? .infinity
    }

    // MARK: Long stays

    /// Indices of the days from `lower` to `upper` (both included).
    private func dayIndices(from lower: Date, to upper: Date) -> Range<Int> {
        var lo = 0, hi = days.count
        while lo < hi { let mid = (lo + hi) / 2; if days[mid].day < lower { lo = mid + 1 } else { hi = mid } }
        let first = lo
        hi = days.count
        while lo < hi { let mid = (lo + hi) / 2; if days[mid].day <= upper { lo = mid + 1 } else { hi = mid } }
        return first..<lo
    }

    /// The stays at one place of three weeks or more (the user lived there then).
    private func longStays(of cluster: Int, in list: [Date]) -> [Stay] {
        stays(of: cluster, in: list) { $0 >= Self.minimumHomeSpread }
    }

    /// The stays at one place: its photo days split where they lie more than `stayGap` apart.
    /// Only stays whose length passes `length` and in which the place holds at least half the
    /// photo days (the user was there then, not next to another home).
    private func stays(of cluster: Int, in list: [Date], length: (TimeInterval) -> Bool) -> [Stay] {
        var result: [Stay] = []
        var first = 0
        for i in list.indices where i + 1 == list.count || list[i + 1].timeIntervalSince(list[i]) > Self.stayGap {
            let start = list[first], end = list[i]
            first = i + 1
            guard length(end.timeIntervalSince(start)) else { continue }
            let inside = dayIndices(from: start, to: end)
            let here = inside.filter { days[$0].cluster == cluster }.count
            if here * 2 >= inside.count { result.append(Stay(start: start, end: end, days: inside)) }
        }
        return result
    }

    /// The place the user was at in the most different months between `lower` and `upper`,
    /// apart from `excluded`. Months, not photo days: a week of holiday photos must not
    /// outweigh a few photos every month at home (people who mostly photograph on trips).
    private func mostPresent(from lower: Date, to upper: Date, excluding excluded: Int) -> Int? {
        var months: [Int: Set<Int>] = [:]
        for i in dayIndices(from: lower, to: upper) where days[i].cluster >= 0 && days[i].cluster != excluded {
            let c = calendar.dateComponents([.year, .month], from: days[i].day)
            months[days[i].cluster, default: []].insert((c.year ?? 0) * 12 + (c.month ?? 0))
        }
        return months.max { ($0.value.count, -$0.key) < ($1.value.count, -$1.key) }?.key
    }

    /// Long stays away that the user came back from: three weeks to a year at one place,
    /// where the place they mostly were at in the year before is the same as in the year
    /// after, they were hardly there during the stay (at most one photo day in five), and it is
    /// their place for longer (more months with photos) than the stay's place (`whole`). Where
    /// they were back there more often, the stay can be several stays away joined by `stayGap`:
    /// its visits (`visits`, `visits(in:at:from:)`), judged by `visitsAway`.
    private func findSojourns(_ allClusterDays: [[Date]]) -> (whole: [Sojourn], visits: [Sojourn]) {
        guard allClusterDays.count > 1 else { return ([], []) }
        let months = allClusterDays.map { list in
            Set(list.map { day -> Int in
                let c = calendar.dateComponents([.year, .month], from: day)
                return (c.year ?? 0) * 12 + (c.month ?? 0)
            }).count
        }
        var whole: [Sojourn] = [], visits: [Sojourn] = []
        for (cluster, list) in allClusterDays.enumerated() {
            for stay in longStays(of: cluster, in: list) where stay.end.timeIntervalSince(stay.start) <= Self.maximumSojourn {
                guard let before = mostPresent(from: stay.start.addingTimeInterval(-Self.returnHorizon), to: stay.start.addingTimeInterval(-1), excluding: cluster),
                      GeoMath.distance(clusterCentroids[before], clusterCentroids[cluster]) > homeRadius,
                      months[before] > months[cluster] else { continue }
                let after = mostPresent(from: stay.end.addingTimeInterval(1), to: stay.end.addingTimeInterval(Self.returnHorizon), excluding: cluster)
                guard before == after else {
                    visits += visitsOnTheWay(in: stay, at: cluster, from: before).map {
                        Sojourn(cluster: cluster, start: $0.start, end: $0.end, home: before, isOpen: true)
                    }
                    continue
                }
                let atHome = stay.days.filter { days[$0].cluster == before }.count
                if atHome * 5 <= stay.days.count {
                    whole.append(Sojourn(cluster: cluster, start: stay.start, end: stay.end, home: before))
                } else {
                    visits += self.visits(in: stay, at: cluster, from: before).map { Sojourn(cluster: cluster, start: $0.start, end: $0.end, home: before) }
                }
            }
        }
        return (whole, visits)
    }

    /// The visits of a long stay with nothing after it yet (Z466): holidays in one town less than three weeks apart, the last one just
    /// over. As for a single one (`placeBefore`) the user came back to `home` from every time there before. And all of them together are
    /// under three weeks, with a week or more in between once: whoever moved there and goes back to the old home for a few days every
    /// week or two has a new home by then, as at any other.
    private func visitsOnTheWay(in stay: Stay, at cluster: Int, from home: Int) -> [Stay] {
        let visits = visits(in: stay, at: cluster, from: home)
        let there = visits.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) + 86_400 }
        let wasBack = zip(visits, visits.dropFirst()).contains { days[$1.days.lowerBound].number - days[$0.days.upperBound - 1].number >= 7 }
        guard isAtTheEnd(stay), wasBack, there < Self.minimumHomeSpread,
              cameBackEveryTime(to: home, from: cluster, before: stay.days.lowerBound) else { return [] }
        return visits
    }

    /// The day after each stay away of at least `minimum` that is followed by another one elsewhere,
    /// with no day at home (`isHome`) in between.
    private func movedOn(after minimum: TimeInterval, isHome: (GeoCoordinate, Date) -> Bool) -> [Date] {
        var settled: [(cluster: Int, start: Date, end: Date)] = []
        for (cluster, list) in allClusterDays.enumerated() {
            for stay in stays(of: cluster, in: list, length: { $0 >= minimum }) where !isHome(clusterCentroids[cluster], stay.start) {
                settled.append((cluster, stay.start, stay.end))
            }
        }
        settled.sort { ($0.start, $0.cluster) < ($1.start, $1.cluster) }
        var result: [Date] = []
        for (a, b) in zip(settled, settled.dropFirst()) where a.end < b.start && a.cluster != b.cluster {
            let between = dayIndices(from: a.end.addingTimeInterval(1), to: b.start.addingTimeInterval(-1))
            guard !between.contains(where: { isHome(days[$0].coordinate, days[$0].day) }),
                  let next = calendar.date(byAdding: .day, value: 1, to: a.end) else { continue }
            result.append(next)
        }
        return result
    }
}

// MARK: - Stays and visits as a whole

private extension HabitualArea {
    /// A long stay is either where the user lived or time away, never half of each. The window
    /// is cut off at the ends of the library, so the last weeks of the nomad's last city looked
    /// habitual while the weeks before did not. The majority of the stay's days decides.
    mutating func makeLongStaysWhole(_ allClusterDays: [[Date]]) {
        for (cluster, list) in allClusterDays.enumerated() {
            for stay in longStays(of: cluster, in: list) {
                makeWhole(stay.days.map { days[$0].day }, at: cluster)
            }
        }
    }

    /// The same for every visit, photo days at one place with none elsewhere between them: whether a second home counts
    /// was decided day by day, so of a weekend there without an answer to „Bist du hier öfter?“ Friday and Saturday could
    /// be a trip and Sunday not (3 of 5,009 stays in 100 random libraries, BEFUNDE Z379).
    mutating func makeVisitsWhole() {
        var start = 0
        while start < days.count {
            let cluster = days[start].cluster
            var end = start
            while end + 1 < days.count, days[end + 1].cluster == cluster,
                  days[end + 1].day.timeIntervalSince(days[end].day) <= Self.stayGap { end += 1 }
            if cluster >= 0, end > start { makeWhole(days[start...end].map(\.day), at: cluster) }
            start = end + 1
        }
    }

    /// The stays the user is only just coming back from (Z466) change their own days and nothing else: the place they came from is home
    /// there instead of the stay's. As stays away in the passes above they changed others too: with few photos at home the town of
    /// other holidays became home, and older trips were gone until the first photo at home (second check of 24.12.2026, S-1).
    mutating func addOpenStays(_ open: [Sojourn]) {
        for stay in open {
            for d in days where stay.start <= d.day && d.day <= stay.end {
                homesByDay[d.day] = Set(homesByDay[d.day] ?? []).subtracting([stay.cluster]).union([stay.home]).sorted()
            }
        }
        sojourns += open
    }

    /// `cluster` is habitual on all of `stayDays` or on none of them, as on most of them.
    mutating func makeWhole(_ stayDays: [Date], at cluster: Int) {
        let habitual = stayDays.filter { homesByDay[$0]?.contains(cluster) == true }.count
        guard habitual > 0, habitual < stayDays.count else { return }
        let keep = habitual * 2 >= stayDays.count
        for day in stayDays {
            var homes = homesByDay[day] ?? []
            if keep, !homes.contains(cluster) { homes.append(cluster) }
            if !keep { homes.removeAll { $0 == cluster } }
            if homes.isEmpty, let globalHome { homes = [globalHome] }
            homesByDay[day] = homes.sorted()
        }
    }
}

// MARK: - Where someone without a home lived (Z360)

extension HabitualArea {
    /// Two months: „monatelang an einem Ort“. A shorter stop of a life on the road is part of the journey.
    static let livedDays = 60.0

    /// Where the user lived all the same who said „Kein Zuhause“, and when.
    struct Lived: Sendable {
        fileprivate var spans: [Int: [ClosedRange<Date>]] = [:]
        /// `HabitualArea.movedOn` for them: from one place they lived at to the next.
        fileprivate(set) var movedOn: [Date] = []
    }

    /// Life in a camper without a fixed home is one trip (Fuchs 22.12.2026, E30-106 rule 1), but the place with the most
    /// days on it was habitual all the same: 16 of 40 days in Granada were on no trip (BEFUNDE Z360). Everyday life at one
    /// address, by someone who only keeps it to themselves, must not become one long trip either. What tells them apart is
    /// the time at the place: at least half of the months around (`windowDays` on each side), and `livedDays` of them. A
    /// photo day stands for the time to the middle of the way to the next one, so few photos at home weigh as much as many
    /// on a journey. Around such a time the place counts as far as the window reaches, wherever it is habitual then.
    func lived() -> Lived {
        let time = days.indices.map { i -> Double in
            let before = i > 0 ? Double(days[i].number - days[i - 1].number) / 2 : 0.5
            let after = i + 1 < days.count ? Double(days[i + 1].number - days[i].number) / 2 : 0.5
            return before + after
        }
        var result = Lived()
        let window = Double(windowDays) * 86_400
        var lo = 0, hi = 0, total = 0.0
        var perCluster: [Int: Double] = [:]
        for d in days {
            while hi < days.count, days[hi].day <= d.day.addingTimeInterval(window) {
                total += time[hi]
                perCluster[days[hi].cluster, default: 0] += time[hi]
                hi += 1
            }
            while lo < hi, days[lo].day < d.day.addingTimeInterval(-window) {
                total -= time[lo]
                perCluster[days[lo].cluster, default: 0] -= time[lo]
                lo += 1
            }
            guard d.cluster >= 0, let here = perCluster[d.cluster], here >= Self.livedDays, here * 2 >= total else { continue }
            let span = d.day.addingTimeInterval(-window)...d.day.addingTimeInterval(window)
            var spans = result.spans[d.cluster] ?? []
            if let last = spans.last, last.upperBound >= span.lowerBound {
                spans[spans.count - 1] = last.lowerBound...span.upperBound
            } else {
                spans.append(span)
            }
            result.spans[d.cluster] = spans
        }
        result.movedOn = movedOn(after: Self.livedDays * 86_400) { coordinate, date in
            centers(at: date, of: result).contains { GeoMath.distance($0, coordinate) <= homeRadius }
        }
        return result
    }

    /// The centres of the habitual area at `date` the user also lived at (`lived`).
    func centers(at date: Date, of lived: Lived) -> [GeoCoordinate] {
        homeClusters(at: date).filter { cluster in lived.spans[cluster]?.contains { $0.contains(date) } ?? false }.map { clusterCentroids[$0] }
    }
}

// MARK: - Visits away within a long stay (Z255, Z231)

extension HabitualArea {
    /// The visits to `cluster` within one of its long stays (`stays`: photo days under three weeks
    /// apart) that the user came back to `home` from in between: from a first to a last photo day
    /// there, split at the photo days at home. However long the user was back between them: a rule
    /// by how long they were there or back left a gap to the stays away (`findSojourns`, one photo
    /// day in five at home), where holidays at the same place close together vanished without a
    /// question, and an hour more or less on the clock decided it (second check of Z255, Fable F1,
    /// F2; Fuchs 15.12.2026, E30-53: „Nie ausblenden, nachfragen“; Fuchs 16.12.2026, E30-72: „Immer
    /// Reisen, mit Rückfrage“).
    private func visits(in stay: Stay, at cluster: Int, from home: Int) -> [Stay] {
        var visits: [Stay] = []
        var first: Int?, last: Int?
        for index in stay.days {
            if days[index].cluster == home, let start = first, let end = last {
                visits.append(Stay(start: days[start].day, end: days[end].day, days: start..<(end + 1)))
                first = nil
            } else if days[index].cluster == cluster {
                first = first ?? index
                last = index
            }
        }
        if let start = first, let end = last { visits.append(Stay(start: days[start].day, end: days[end].day, days: start..<(end + 1))) }
        return visits
    }

    /// The visits of long stays (`findSojourns`) that are stays away (Z255, Z231), judged like short
    /// stays away (`findShortStaysAway`): the place the user came back to was theirs more than the
    /// visit's place in the year around the visit (`Presence`, Z218), or the user called the place
    /// trips; and the place was habitual during one of them. Never at the place the user is at most
    /// over the whole library: that is where they live (as for answers, Z219). Two holidays in one
    /// town under three weeks apart with days at home between were one stay of three weeks or more
    /// there, which with the days at home was no stay away (more than one photo day in five at home)
    /// and was too long for a short stay away: four trips to one far place within three months, with
    /// a photo at home every four days, were none, without a question (Z255); two holidays were none
    /// on one clock and two trips on another (Z231). All such visits of a place count, also those at
    /// days it was not habitual: counted for the place, they could make it habitual again at the
    /// others. The photos cannot tell such holidays from a weekly commute of under a year, or from the
    /// stays at a new home while the user is back at the old one after a move: where the place the
    /// user came back to wins the comparison, those are trips too (E30-72), and Albumist asks about
    /// the place from the fourth arrival within a year on (`RecurringPlaces`, E30-58;
    /// docs/KNOWN_LIMITATIONS.md).
    private func visitsAway(_ visits: [Sojourn]) -> [Sojourn] {
        guard !visits.isEmpty else { return [] }
        let answeredTrips = answeredTripClusters(), main = mostPresentPlace()
        let away = visits.filter { visit in
            guard visit.cluster != main else { return false }
            let lower = visit.start.addingTimeInterval(-Self.returnHorizon), upper = visit.end.addingTimeInterval(Self.returnHorizon)
            return answeredTrips.contains(visit.cluster)
                || presence(of: visit.home, from: lower, to: upper) > presence(of: visit.cluster, from: lower, to: upper)
        }
        let habitual = Set(away.filter { visit in
            dayIndices(from: visit.start, to: visit.end).contains { homesByDay[days[$0].day]?.contains(visit.cluster) == true }
        }.map(\.cluster))
        return away.filter { habitual.contains($0.cluster) }
    }
}

// MARK: - Short stays away (Z193)

extension HabitualArea {
    /// Short stays away that the user came back from (Z193): under three weeks at a place that
    /// was habitual during the stay. The spread rule keeps one holiday from making its place
    /// habitual, but two holidays in one town a few months apart can be a quarter of the photo
    /// days of someone with few photos at home, over three weeks apart. Such a stay is time away
    /// when the nearest photo days before and after it at a then habitual place are at the same
    /// other place, and the user was at that place more in the year before and after: more days
    /// around its photo days, with as many, more photo days (`Presence`, Z218). Not the photo days
    /// alone, for the reason long stays compare months: eight days of holiday photos must not
    /// outweigh a photo day every week or two at home. Where these photo days find no such place, as
    /// at a home with few photo days or photographed in a few blocks (Z223, Z228), the place the
    /// user was at most in the year before and in the year after counts, when it is the same and the
    /// user was there at least as much as at the stay's place on each side, more on one
    /// (`placeBeforeAndAfter`). This holds however often the user comes back (Fuchs 15.12.2026,
    /// E30-53: „Nie ausblenden, nachfragen“, Z207). A place one goes to again and again can be a
    /// second home, or with few photos at home even the home; the photos cannot tell. From four
    /// arrivals within a year on, „Bist du hier öfter?“ asks about it (`RecurringPlaces`): the answer
    /// „Ja“ makes its stays no trips, the answer „Nein, das sind Reisen“ makes them time away without
    /// the comparison, also when the user is there more than at home in the year around them (Z219).
    /// It still needs the same other place before and after, and it never counts at the place the
    /// user is at most over the whole library (`answeredTripClusters`). Where the stay's place wins
    /// the comparison and nobody answered, its stays are no trips and Albumist does not ask about the
    /// place (docs/KNOWN_LIMITATIONS.md).
    private func findShortStaysAway(_ allClusterDays: [[Date]]) -> [Sojourn] {
        let habitual = Set(homesByDay.values.joined()), answeredTrips = answeredTripClusters()
        var result: [Sojourn] = []
        for (cluster, list) in allClusterDays.enumerated() where habitual.contains(cluster) {
            for stay in stays(of: cluster, in: list, length: { $0 < Self.minimumHomeSpread })
            where stay.days.contains(where: { homesByDay[days[$0].day]?.contains(cluster) == true }) {
                guard let home = homeAround(stay, at: cluster, answeredTrips: answeredTrips, orOnTheWay: true) else { continue }
                let isOpen = placeBeforeAndAfter(stay, at: cluster) == nil, lived = isOpen ? movedTo(from: home, before: stay, at: cluster) : nil
                result.append(Sojourn(cluster: cluster, start: stay.start, end: stay.end, home: lived ?? home, isOpen: isOpen))
            }
        }
        return result
    }

    /// A town of holidays is no home on other days either (Z327). Its photo days made it habitual on days spent elsewhere,
    /// months later too: a holiday in the next town, within the home radius of it, was in no trip, and a journey that went on
    /// from there was cut in two. It leaves the lists of those days where another place is habitual. Where it is the only one,
    /// the day stays as it is: every place put in instead made other trips go wrong, the place with the most photo days for one
    /// is the old home after a move (second check of 22.12.2026). So no day away ever becomes one at home here.
    private mutating func leaveOutHolidayTowns(_ allClusterDays: [[Date]], photos: [Date: [GeoCoordinate]]) {
        let towns = holidayTowns(allClusterDays).filter { isOnlyVisited($0, allClusterDays, photos: photos) }
        guard !towns.isEmpty else { return }
        for d in days {
            let others = homesByDay[d.day]?.filter { !towns.contains($0) } ?? []
            if !others.isEmpty { homesByDay[d.day] = others }
        }
    }

    /// Whether every day with a photo within a day trip of `town` (`photos`: per day) was one of a visit, or one at another habitual
    /// place over the home radius away. Whoever moves next to a town of former holidays has no other habitual place there at first, so
    /// the town stands for the new home. Without it the first weeks there became trips, so did photos at home on the day of a journey
    /// or of the move, and two journeys in a row became one (checks 3 to 5, 23.12.2026). Then nothing changes for this town on any day.
    private func isOnlyVisited(_ town: Int, _ allClusterDays: [[Date]], photos: [Date: [GeoCoordinate]]) -> Bool {
        func isNear(_ place: GeoCoordinate, within reach: Double) -> Bool { GeoMath.distance(clusterCentroids[town], place) <= reach }
        let near = Set(clusterCentroids.indices.filter { isNear(clusterCentroids[$0], within: homeRadius) })
        let visits = visitDays(at: near, allClusterDays)
        return days.indices.allSatisfy { index in
            let d = days[index]
            if homesByDay[d.day]?.contains(d.cluster) == true { return !near.contains(d.cluster) }
            return (visits[index] ?? isVisit(index, near: town))
                || photos[d.day]?.contains(where: { isNear($0, within: TripDetector.dayTripReachMeters) }) != true
        }
    }

    /// Per day of a stay at one of `places`, the days elsewhere in between too: whether the stay is time away from home (`homeAround`).
    private func visitDays(at places: Set<Int>, _ allClusterDays: [[Date]]) -> [Int: Bool] {
        let answeredTrips = answeredTripClusters()
        var result: [Int: Bool] = [:]
        for place in places {
            for stay in stays(of: place, in: allClusterDays[place], length: { _ in true }) {
                let isAway = homeAround(stay, at: place, answeredTrips: answeredTrips) != nil
                for index in stay.days { result[index] = isAway && result[index] != false }
            }
        }
        return result
    }

    /// A day near `town` in no stay there, at a place without enough photo days for one or on a journey: a visit when the nearest
    /// habitual places before and after it are the same, over the home radius from the town.
    private func isVisit(_ index: Int, near town: Int) -> Bool {
        let day = days[index].day
        guard let before = nearestHabitualPlace(from: index - 1, step: -1, until: day.addingTimeInterval(-Self.returnHorizon)),
              before == nearestHabitualPlace(from: index + 1, step: 1, until: day.addingTimeInterval(Self.returnHorizon)) else { return false }
        return GeoMath.distance(clusterCentroids[before], clusterCentroids[town]) > homeRadius
    }

    /// The places habitual on some days and on none of their own photo days, all of them time away from home (`homeAround`).
    private func holidayTowns(_ allClusterDays: [[Date]]) -> Set<Int> {
        var towns = Set(homesByDay.values.joined())
        for d in days where homesByDay[d.day]?.contains(d.cluster) == true { towns.remove(d.cluster) }
        guard !towns.isEmpty else { return [] }
        let answeredTrips = answeredTripClusters()
        return towns.filter { town in
            let visits = stays(of: town, in: allClusterDays[town], length: { _ in true })
            let there = visits.reduce(0) { sum, visit in sum + visit.days.filter { days[$0].cluster == town }.count }
            return there == allClusterDays[town].count && visits.allSatisfy { homeAround($0, at: town, answeredTrips: answeredTrips) != nil }
        }
    }

    /// The place the user came from and went back to (`placeBeforeAndAfter`) where `stay` is time away from it: over the
    /// home radius away, and theirs more than the stay's place in the year around, or the user called that place trips.
    private func homeAround(_ stay: Stay, at cluster: Int, answeredTrips: Set<Int>, orOnTheWay: Bool = false) -> Int? {
        guard let found = placeBeforeAndAfter(stay, at: cluster) ?? (orOnTheWay ? placeBefore(stay, at: cluster) : nil),
              GeoMath.distance(clusterCentroids[found.place], clusterCentroids[cluster]) > homeRadius else { return nil }
        let lower = stay.start.addingTimeInterval(-Self.returnHorizon), upper = stay.end.addingTimeInterval(Self.returnHorizon)
        let away = answeredTrips.contains(cluster)
            || (found.returned ? cameBack(to: found.place, from: cluster, stay: stay)
                         : presence(of: found.place, from: lower, to: upper) > presence(of: cluster, from: lower, to: upper))
        return away ? found.place : nil
    }

    /// The same other place before and after `stay`: the nearest habitual one on both sides as before Z223, otherwise
    /// (`returned`) the place the user was at most in the year before the stay and in the year after it, habitual then
    /// or not. A home with few photo days is not habitual around many holidays at one place (Z223), a home photographed
    /// in a few blocks a year never is (Z228): the holidays stayed habitual, without a trip and without a question
    /// (E30-53). Not the nearest photo day elsewhere: a stop on the way, a day trip after coming home or a town next to
    /// the holiday place stood for home (Fable, round 1). Within the home radius of the stay's place, that place makes
    /// the stay one at home: days at a second place 20 km from home are no trips (Fable, round 2).
    private func placeBeforeAndAfter(_ stay: Stay, at cluster: Int) -> (place: Int, returned: Bool)? {
        let lower = stay.start.addingTimeInterval(-Self.returnHorizon), upper = stay.end.addingTimeInterval(Self.returnHorizon)
        if let before = nearestHabitualPlace(from: stay.days.lowerBound - 1, step: -1, until: lower),
           before == nearestHabitualPlace(from: stay.days.upperBound, step: 1, until: upper), before != cluster {
            return (before, false)
        }
        guard let before = mostPresentPlace(from: lower, to: stay.start.addingTimeInterval(-1), besides: cluster),
              before == mostPresentPlace(from: stay.end.addingTimeInterval(1), to: upper, besides: cluster) else { return nil }
        return (before, true)
    }

    /// On the way home there is no after yet (Z466): many open the app before the first photo at home, and a holiday at a town of an
    /// earlier one was no trip until then. While the library ends less than three weeks after the stay, the place the user was at
    /// most in the year before stands for the one they go back to, if they came back to it from every time at the stay's place
    /// (`cameBackEveryTime`) and, until the last one, were there at least as much as at the stay's place. Otherwise coming home would
    /// be a stay away on that very day, and the place of the longer holidays home: with few photo days at home, a while after a move,
    /// or after a visit to the old town (second checks of 23.12.2026). Where that place is not it, the one they were at most since the
    /// last time there: after a move the year before is still that of the old home.
    private func placeBefore(_ stay: Stay, at cluster: Int) -> (place: Int, returned: Bool)? {
        guard isAtTheEnd(stay) else { return nil }
        let lower = stay.start.addingTimeInterval(-Self.returnHorizon), end = stay.start.addingTimeInterval(-1)
        let visit = days[dayIndices(from: lower, to: end)].last { $0.cluster == cluster }?.day
        let before = [lower, visit?.addingTimeInterval(1)].lazy.compactMap { $0 }
            .compactMap { mostPresentPlace(from: $0, to: end, besides: cluster) }
            .first { place in
                guard cameBackEveryTime(to: place, from: cluster, before: stay.days.lowerBound) else { return false }
                guard let visit else { return true }
                return presence(of: place, from: lower, to: visit) >= presence(of: cluster, from: lower, to: visit)
            }
        let nearest = nearestHabitualPlace(from: stay.days.lowerBound - 1, step: -1, until: lower)
        guard let before, nearest != cluster else { return nil }
        return (before, nearest != before)
    }

    /// The habitual place the user was at last before `stay`, if for three weeks or more since the last day at `home`: they moved there,
    /// and „Dein Zuhause“ must not name the old town again during the first holiday after it (second check of 24.12.2026, round 2).
    private func movedTo(from home: Int, before stay: Stay, at cluster: Int) -> Int? {
        let lower = stay.start.addingTimeInterval(-Self.returnHorizon)
        guard let place = nearestHabitualPlace(from: stay.days.lowerBound - 1, step: -1, until: lower), place != cluster, place != home,
              GeoMath.distance(clusterCentroids[place], clusterCentroids[cluster]) > homeRadius else { return nil }
        let since = days[..<stay.days.lowerBound].lastIndex { $0.cluster == home } ?? 0
        let there = days[since..<stay.days.lowerBound].filter { $0.cluster == place }.map(\.day)
        guard let first = there.first, let last = there.last, last.timeIntervalSince(first) >= Self.minimumHomeSpread else { return nil }
        return place
    }

    /// Whether the library ends less than three weeks after `stay`: the user may still be on the way home from it.
    private func isAtTheEnd(_ stay: Stay) -> Bool {
        days.last.map { $0.day.timeIntervalSince(stay.end) < Self.minimumHomeSpread } ?? false
    }

    /// Whether, up to the day at `index`, the user was at `home` before and after every time at `cluster`, none of three weeks or more:
    /// holidays there. Whoever moved there has photo days weeks apart there and none at the old home between. And whether they were at
    /// `home` for three weeks or more since the last time at `cluster` (since the first photo, without one), as at any home. Counted over
    /// the whole library, two holidays in one town weeks apart made that town the home of a library that begins with one, and a visit to
    /// the old town after a move the new home a holiday (second check of 23.12.2026, A-1 and A-2).
    private func cameBackEveryTime(to home: Int, from cluster: Int, before index: Int) -> Bool {
        var back: Date?, last: Date?, arrived: Date?
        for d in days[..<index] where d.cluster == home || d.cluster == cluster {
            if d.cluster == home {
                (back, last, arrived) = (back ?? d.day, d.day, nil)
                continue
            }
            guard last != nil, d.day.timeIntervalSince(arrived ?? d.day) < Self.minimumHomeSpread else { return false }
            (back, arrived) = (nil, arrived ?? d.day)
        }
        guard let back, let last else { return false }
        return last.timeIntervalSince(back) >= Self.minimumHomeSpread
    }

    /// For a place before and after a stay that was not habitual then: the user was at `home` at least as much as at
    /// `cluster` in the year before the stay and in the year after it, each on its own, and more in one of them (as
    /// `findSojourns` asks for long stays). The two years together would let the year at the old home before a move
    /// make the first months at a new home with few photos visits away, and the year at the new home after it everyday
    /// life at the old one.
    private func cameBack(to home: Int, from cluster: Int, stay: Stay) -> Bool {
        let sides = [(stay.start.addingTimeInterval(-Self.returnHorizon), stay.start.addingTimeInterval(-1)),
                     (stay.end.addingTimeInterval(1), stay.end.addingTimeInterval(Self.returnHorizon))]
            .map { lower, upper in (presence(of: home, from: lower, to: upper), presence(of: cluster, from: lower, to: upper)) }
        // At home at least as much on each side, and more on one: a tie in the year before (three days at home in
        // December, three in Rome in January) does not hide the visit (Z228, seed 967).
        return sides.allSatisfy { $0.0 >= $0.1 } && sides.contains { $0.0 > $0.1 }
    }

    /// The place other than `cluster` the user was at most from `lower` to `upper` (`Presence`, from the counting photo
    /// days); the lowest index on a tie.
    private func mostPresentPlace(from lower: Date, to upper: Date, besides cluster: Int) -> Int? {
        let places = Set(dayIndices(from: lower, to: upper).filter { days[$0].cluster >= 0 && days[$0].cluster != cluster && counts[$0] }
            .map { days[$0].cluster })
        return places.map { ($0, presence(of: $0, from: lower, to: upper)) }.max { ($0.1, -$0.0) < ($1.1, -$1.0) }?.0
    }

    /// The place of the nearest photo day from index `start` on, in the direction of `step`, at a
    /// place habitual on that day (days elsewhere, a stop on the way, are passed over), up to `until`.
    private func nearestHabitualPlace(from start: Int, step: Int, until limit: Date) -> Int? {
        var i = start
        while days.indices.contains(i), step < 0 ? days[i].day >= limit : days[i].day <= limit {
            if days[i].cluster >= 0, homesByDay[days[i].day]?.contains(days[i].cluster) == true { return days[i].cluster }
            i += step
        }
        return nil
    }

    /// How much of a time the user was at a place, for comparing two places (Z218): first the days
    /// around its photo days, every day at most `reach` days from one of them, so a photo day stands
    /// for the week around it and photo days in the same week share it; then the photo days. Eight
    /// days of holiday are 14 days, a photo day every week at home is every day.
    struct Presence: Comparable {
        static let reach = 3
        var daysAround: Int
        var days: Int

        static func < (lhs: Presence, rhs: Presence) -> Bool {
            (lhs.daysAround, lhs.days) < (rhs.daysAround, rhs.days)
        }
    }

    /// The clusters within `RecurringPlaceAnswers.matchRadiusMeters` of one of `places`.
    private static func clusters(of centroids: [GeoCoordinate], near places: [GeoCoordinate]) -> Set<Int> {
        Set(centroids.indices.filter { index in
            places.contains { GeoMath.distance($0, centroids[index]) <= RecurringPlaceAnswers.matchRadiusMeters }
        })
    }

    /// The day of `date` counted from 1 January 2001 in the time zone of `calendar` (`Day.number`).
    private static func dayNumber(_ date: Date, in calendar: Calendar) -> Int {
        let offset = Double(calendar.timeZone.secondsFromGMT(for: date))
        return Int(((date.timeIntervalSinceReferenceDate + offset) / 86_400).rounded(.down))
    }

    /// The `Presence` of `cluster` from `lower` to `upper` (both included), from its counting photo days.
    private func presence(of cluster: Int, from lower: Date, to upper: Date) -> Presence {
        let list = clusterDays[cluster]
        var lo = 0, hi = list.count
        while lo < hi { let mid = (lo + hi) / 2; if list[mid] < lower { lo = mid + 1 } else { hi = mid } }
        var end = lo
        while end < list.count, list[end] <= upper { end += 1 }
        return Presence(dayNumbers: clusterDayNumbers[cluster][lo..<end])
    }

    /// The places the user called trips (`tripClusters`), but never the place the user is at most
    /// over the whole library, by the days around its photo days: that is where they live. An answer
    /// there, given by mistake or for a place in the home town taken back in „Dein Zuhause“, must not
    /// turn the stretches at home into trips (Z219).
    private func answeredTripClusters() -> Set<Int> {
        guard !tripClusters.isEmpty else { return [] }
        guard let main = mostPresentPlace() else { return tripClusters }
        return tripClusters.subtracting([main])
    }

    /// The place the user is at most over the whole library, by the days around its photo days.
    private func mostPresentPlace() -> Int? {
        let all = clusterDays.indices.map { presence(of: $0, from: .distantPast, to: .distantFuture) }
        return all.indices.max(by: { (all[$0], -$0) < (all[$1], -$1) })
    }
}

extension HabitualArea.Presence {
    /// The presence of photo days, given by their day numbers (`Day.number`) in ascending order.
    init(dayNumbers: some Collection<Int>) {
        var around = 0, aroundUntil = Int.min
        for number in dayNumbers {
            let first = max(number - Self.reach, aroundUntil + 1), last = number + Self.reach
            if last >= first { around += last - first + 1 }
            aroundUntil = last
        }
        self.init(daysAround: around, days: dayNumbers.count)
    }
}

/// What trips and the ring are judged against, date by date: the home the user chose for the
/// date (`HomeSettings.home(at:)`), otherwise the habitual area. "Kein Zuhause" means no photo
/// is at home; trips are still told from everyday life where the user lived for months at one
/// place (`HabitualArea.lived`), or every everyday photo would be on one long trip. Without such
/// a place their life is one trip, which they can split (E30-106 rule 1).
struct HomeReference: Sendable {
    let detection: HabitualArea
    let settings: HomeSettings
    let radius: Double
    /// Places the user is often at: stays there are not trips.
    let extraHomes: [GeoCoordinate]
    /// Where the user lived, for the dates of "Kein Zuhause".
    private let lived: HabitualArea.Lived
    /// Where a long time away is split (`HabitualArea.movedOn`).
    let movedOn: [Date]

    init(detection: HabitualArea, settings: HomeSettings, radius: Double, extraHomes: [GeoCoordinate]) {
        self.detection = detection
        self.settings = settings
        self.radius = radius
        self.extraHomes = extraHomes
        let saysNoHome = settings.currentMode == .none
        let lived = saysNoHome ? detection.lived() : HabitualArea.Lived()
        self.lived = lived
        movedOn = saysNoHome
            ? detection.movedOn.filter { settings.home(at: $0) != .none } + lived.movedOn.filter { settings.home(at: $0) == .none }
            : detection.movedOn
    }

    /// Where trips start from at `date`.
    func referenceCenters(at date: Date) -> [GeoCoordinate] {
        switch settings.home(at: date) {
        case .chosen(let place): [place.center]
        case .none: detection.centers(at: date, of: lived)
        case .detected: detection.centers(at: date)
        }
    }

    /// Distance to the home of `date` alone, without the places the user is often at.
    func distanceToUsualHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        referenceCenters(at: date).map { GeoMath.distance($0, coordinate) }.min() ?? .infinity
    }

    /// Distance to the home of `date` or a place the user is often at, whichever is closer.
    func distanceToHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        extraHomes.reduce(distanceToUsualHome(coordinate, at: date)) { min($0, GeoMath.distance($1, coordinate)) }
    }

    /// The shortest way from `a` to `b` through the home of `date` (or a place the user is often at).
    func wayViaHome(_ a: GeoCoordinate, _ b: GeoCoordinate, at date: Date) -> Double {
        (referenceCenters(at: date) + extraHomes).map { GeoMath.distance(a, $0) + GeoMath.distance($0, b) }.min() ?? .infinity
    }

    /// Taken at home: within the home radius of the home of its date. Places the user is often
    /// at are not home; with "Kein Zuhause" nothing is.
    func isAtHome(_ coordinate: GeoCoordinate, at date: Date) -> Bool {
        switch settings.home(at: date) {
        case .chosen(let place): GeoMath.distance(place.center, coordinate) <= radius
        case .none: false
        case .detected: detection.distanceToUsualHome(coordinate, at: date) <= radius
        }
    }
}
