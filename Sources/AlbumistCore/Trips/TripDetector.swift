import Foundation

public enum TripKind: String, Sendable, Codable, CaseIterable {
    case dayTrip, weekendTrip, shortTrip, vacation, roadTrip

    /// One to three days.
    var isShort: Bool { self == .dayTrip || self == .weekendTrip || self == .shortTrip }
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
        /// Days on each side in which a place has to hold half of the months to have been lived at after „Kein Zuhause“ (`HabitualArea.lived`).
        public var homeWindowDays: Int = 120

        public init() {}
    }

    public var configuration: Configuration
    public var calendar: Calendar
    /// How the home is found; nil: as these photos ask for it.
    public var homeRule: HomeRule?

    public init(configuration: Configuration = .init(), calendar: Calendar = .albumistDefault, homeRule: HomeRule? = nil) {
        self.configuration = configuration
        self.calendar = calendar
        self.homeRule = homeRule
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

        let rule = homeRule ?? HomeRule(for: geotagged, calendar: calendar)
        let detection = rule.detection(assets: geotagged, calendar: calendar, configuration: configuration, places: places)
        try check()
        // The home the user chose wins over the detection, date by date (`HomeSettings.home(at:)`).
        let home = HomeReference(detection: detection, settings: homeSettings, radius: configuration.homeRadiusMeters,
                                 extraHomes: places.often)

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
        // A picture that was loaded again is no second photo (Z711).
        let copies = SameShot.copies(in: geotagged)
        let photosTaken = segments.map { copies.isEmpty ? $0.count : $0.count { copies[$0.id] == nil } }
        var keep = photosTaken.map { $0 >= configuration.minPhotos }
        var groupStart = 0
        for index in segments.indices {
            let endsGroup = index + 1 == segments.count || !splitBefore[index + 1]
            guard endsGroup else { continue }
            let group = groupStart...index
            if group.count > 1, group.reduce(0, { $0 + photosTaken[$1] }) >= configuration.minPhotos {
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
        let oftenVisited = placesOftenVisited(places, photos: geotagged, home: home)
        try check()
        return TripAnalysis(trips: trips, stays: stays, places: oftenVisited,
                            atHome: atHome, detectedHome: detection.today, likelyHome: detection.likely, homeRule: rule)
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
        guard !geotagged.isEmpty else { return nil }
        progress(0, geotagged.count)
        if stop() { throw CancellationError() }
        let area = (homeRule ?? HomeRule(for: geotagged, calendar: calendar))
            .detection(assets: geotagged, calendar: calendar, configuration: configuration, places: places)
        if stop() { throw CancellationError() }
        return area.today
    }

    /// The photos the trips are detected from: with a date and a location, no screenshots,
    /// none the user took out; in time order.
    static func located(_ assets: [AssetSnapshot], corrections: TripCorrections) -> [AssetSnapshot] {
        assets
            .filter { $0.usableLocation != nil && $0.creationDate != nil && !$0.isScreenshotLike && !corrections.excludedAssets.contains($0.id) }
            .sorted { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }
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
    /// lived in before moving away and now visits). Of a place Albumist found by itself only
    /// those of its times (`RegularPlace`).
    private func placesOftenVisited(_ places: RecurringPlaceAnswers, photos: [AssetSnapshot], home: HomeReference) -> [RecurringPlace] {
        let answers = places.oftenHere + places.regularWithoutAnswer.map {
            PlaceAnswer(id: $0.id, center: $0.center, oftenHere: true, name: nil, answeredAt: .distantPast)
        }, often = places.often
        guard !answers.isEmpty else { return [] }
        var members = [[AssetSnapshot]](repeating: [], count: answers.count)
        for asset in photos {
            let coordinate = asset.usableLocation!, date = asset.creationDate!
            let homes = home.referenceCenters(at: date)
            let distances = often.map { place in
                place.holds(at: date) && place.counts(beside: homes, radius: configuration.homeRadiusMeters)
                    ? GeoMath.distance(place.center, coordinate) : .infinity
            }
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
                kind: answers[index].kind,
                keptTrips: often[index].found?.trips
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

/// What trips and the ring are judged against, date by date: the home the user chose for the
/// date (`HomeSettings.home(at:)`), otherwise the habitual area. "Kein Zuhause" means no photo
/// is at home; trips are still told from everyday life where the user lived for months at one
/// place (`HomeDetection.lived`), or every everyday photo would be on one long trip. Without such
/// a place their life is one trip, which they can split (E30-106 rule 1).
struct HomeReference: Sendable {
    let detection: any HomeDetection
    let settings: HomeSettings
    let radius: Double
    /// Places the user is often at: stays there are not trips.
    let extraHomes: [OftenPlace]
    /// Where the user lived, for the dates of "Kein Zuhause".
    private let lived: LivedPlaces
    /// Where a long time away is split (`HomeDetection.movedOn`).
    let movedOn: [Date]

    init(detection found: any HomeDetection, settings: HomeSettings, radius: Double, extraHomes: [OftenPlace]) {
        var detection = found
        if settings.currentMode == .confirmed, let home = settings.confirmed, let day = settings.confirmedFrom {
            detection = found.visits(at: home.center, before: day)
        }
        self.detection = detection
        self.settings = settings
        self.radius = radius
        self.extraHomes = extraHomes
        let saysNoHome = settings.currentMode == .none
        let lived = saysNoHome ? detection.lived() : LivedPlaces()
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

    /// The one home at `date`, as the user set it or as the photos tell; nil: none.
    func main(at date: Date) -> GeoCoordinate? {
        switch settings.home(at: date) {
        case .chosen(let place): place.center
        case .none: nil
        case .detected: detection.main(at: date)
        }
    }

    /// Distance to the home of `date` alone, without the places the user is often at.
    func distanceToUsualHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        referenceCenters(at: date).map { GeoMath.distance($0, coordinate) }.min() ?? .infinity
    }

    /// Distance to the home of `date` or a place the user is often at, whichever is closer.
    func distanceToHome(_ coordinate: GeoCoordinate, at date: Date) -> Double {
        extraHomes.nearest(distanceToUsualHome(coordinate, at: date), to: coordinate, at: date, radius: radius, homes: referenceCenters(at: date))
    }

    /// The shortest way from `a` to `b` through the home of `date` (or a place the user is often at).
    func wayViaHome(_ a: GeoCoordinate, _ b: GeoCoordinate, at date: Date) -> Double {
        let homes = referenceCenters(at: date), often = extraHomes.filter { $0.holds(at: date) && $0.counts(beside: homes, radius: radius) }
        return (homes + often.map(\.center)).map { GeoMath.distance(a, $0) + GeoMath.distance($0, b) }.min() ?? .infinity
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
