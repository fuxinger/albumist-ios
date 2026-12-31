import Foundation

// "Bist du hier öfter?" – places the user goes to again and again (a holiday flat, a weekend
// place, family in another town, a second workplace). Albumist notices them by the trips that
// keep going to the same place and asks once per place. Only the user's answer turns a place
// into one where stays are no longer trips; its album is named after the place. `RegularPlace`: proven by the photos (A274).
// In "Dein Zuhause" the user can also add such a place themselves and say what it is to them
// ("Eltern", "Zweitwohnung", "Arbeit" or a name of their own): the settings call it that; the
// album keeps the place's name.

/// What a place the user is often at is to them, as they said in "Dein Zuhause".
public enum PersonalPlaceKind: String, Hashable, Sendable, Codable, CaseIterable {
    case parents, secondHome, work, other
}

/// The user's answer for one place, kept by position (like trip corrections are kept in
/// time): it holds for every later analysis and for photos added later.
public struct PlaceAnswer: Hashable, Sendable, Codable, Identifiable {
    public var id: AlbumistID
    public var center: GeoCoordinate
    /// True: "Ja, hier bin ich öfter" – stays here are not trips, the place gets one album.
    /// False: "Nein, das sind Reisen" – its stays stay trips, also when the user is there more than at
    /// home in the year around them (Z219); not where home has too few photo days around them to
    /// count (Z223), and never at the place the user is at most over the whole library. The
    /// question is not asked again.
    public var oftenHere: Bool
    /// The place's name when the user answered (from the trip), shown in the settings only.
    public var name: String?
    public var answeredAt: Date
    /// What the place is to the user, when they said so in "Dein Zuhause" (nil: not said; read
    /// as nil from answers stored before).
    public var kind: PersonalPlaceKind?
    /// The user's own name for it ("Oma", "Segelclub"), for `.other` or instead of the kind's name.
    public var label: String?

    public init(id: AlbumistID, center: GeoCoordinate, oftenHere: Bool, name: String?, answeredAt: Date,
                kind: PersonalPlaceKind? = nil, label: String? = nil) {
        self.id = id
        self.center = center
        self.oftenHere = oftenHere
        self.name = name
        self.answeredAt = answeredAt
        self.kind = kind
        self.label = label
    }

    enum CodingKeys: String, CodingKey { case id, center, oftenHere, name, answeredAt, kind, label }

    /// `kind` and `label` are read leniently: a kind a later version added ("Schule") is read
    /// as not said, so one answer never makes all of them unreadable.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(AlbumistID.self, forKey: .id)
        center = try c.decode(GeoCoordinate.self, forKey: .center)
        oftenHere = try c.decode(Bool.self, forKey: .oftenHere)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil
        answeredAt = try c.decode(Date.self, forKey: .answeredAt)
        kind = (try? c.decodeIfPresent(PersonalPlaceKind.self, forKey: .kind)) ?? nil
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? nil
    }
}

/// All answers (store key `user.recurringPlaces`, part of the decisions copy in the backup).
public struct RecurringPlaceAnswers: Hashable, Sendable, Codable {
    public var places: [PlaceAnswer] = []

    public init(places: [PlaceAnswer] = []) {
        self.places = places
    }

    enum CodingKeys: String, CodingKey { case places }

    /// An answer this build cannot read is left out; the others stay.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        places = ((try? c.decodeIfPresent([Lenient<PlaceAnswer>].self, forKey: .places)) ?? nil)?.compactMap(\.value) ?? []
    }

    /// One answer covers everything within this distance of its center. Half the radius the
    /// trip detection uses for the habitual area: a town and its outskirts, not the next town.
    public static let matchRadiusMeters: Double = 15_000

    /// The places whose stays are not trips.
    public var oftenHere: [PlaceAnswer] { places.filter(\.oftenHere) }

    /// The places whose stays stay trips: „Nein, das sind Reisen“, or taken back in the settings.
    public var staysAreTrips: [PlaceAnswer] { places.filter { !$0.oftenHere } }

    /// The answer for the place at `coordinate`, if the user gave one.
    public func answer(near coordinate: GeoCoordinate) -> PlaceAnswer? {
        places
            .filter { GeoMath.distance($0.center, coordinate) <= Self.matchRadiusMeters }
            .min { GeoMath.distance($0.center, coordinate) < GeoMath.distance($1.center, coordinate) }
    }

    /// Stores an answer for the place at `center`. An earlier answer for the same place is
    /// replaced but keeps its id and center, so the place's album keeps its suggestion id
    /// (and the user's decisions on it) when the user changes their mind back and forth.
    public func answering(_ oftenHere: Bool, at center: GeoCoordinate, name: String?, date: Date) -> RecurringPlaceAnswers {
        var copy = self
        if let existing = answer(near: center), let index = copy.places.firstIndex(where: { $0.id == existing.id }) {
            copy.places[index].oftenHere = oftenHere
            copy.places[index].answeredAt = date
            if let name, !name.isEmpty { copy.places[index].name = name }
        } else {
            copy.places.append(PlaceAnswer(id: Self.answerID(center), center: center, oftenHere: oftenHere, name: name, answeredAt: date))
        }
        return copy
    }

    /// "Ort hinzufügen" in "Dein Zuhause": the place at `center` is one the user is often at,
    /// and what it is to them. An answer for the same place is updated and keeps its id.
    public func addingPersonalPlace(at center: GeoCoordinate, name: String?, kind: PersonalPlaceKind, label: String?, date: Date) -> RecurringPlaceAnswers {
        var copy = answering(true, at: center, name: name, date: date)
        guard let id = copy.answer(near: center)?.id, let index = copy.places.firstIndex(where: { $0.id == id }) else { return copy }
        copy.places[index].kind = kind
        let trimmed = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.places[index].label = (trimmed?.isEmpty ?? true) ? nil : trimmed
        return copy
    }

    /// "Zurücknehmen" in the settings: the place's stays are trips again. It is remembered as
    /// "Nein", so the same question does not come back right after the user took it back.
    public func withdrawing(_ id: AlbumistID, date: Date) -> RecurringPlaceAnswers {
        var copy = self
        if let index = copy.places.firstIndex(where: { $0.id == id }) {
            copy.places[index].oftenHere = false
            copy.places[index].answeredAt = date
        }
        return copy
    }

    /// "Rückgängig" right after an answer (A159 point 13): the place exactly as before it, with its earlier answer or none,
    /// never a "Nein" the user did not give (second review of A159 D1, M2). An answer changed since stays.
    public func restoring(_ given: PlaceAnswer, to previous: PlaceAnswer?) -> RecurringPlaceAnswers {
        var copy = self
        guard let index = copy.places.firstIndex(of: given) else { return copy }
        if let previous { copy.places[index] = previous } else { copy.places.remove(at: index) }
        return copy
    }
}

/// A place with several separate stays away and no answer yet: the app asks about it once,
/// on its trips.
public struct RecurringPlaceCandidate: Hashable, Sendable, Codable, Identifiable {
    public var id: AlbumistID
    public var center: GeoCoordinate
    /// Separate stays there, also short ones too small for a trip album.
    public var stayCount: Int
    public var firstVisit: Date
    public var lastVisit: Date
    /// The trips with a stay here, also those that were here for one of their destinations (Z266); the question is
    /// shown on them, on such a trip by the place's name (`RecurringPlaceReport.isMainPlace`).
    public var tripIDs: [AlbumistID]

    public init(id: AlbumistID, center: GeoCoordinate, stayCount: Int, firstVisit: Date, lastVisit: Date, tripIDs: [AlbumistID]) {
        self.id = id
        self.center = center
        self.stayCount = stayCount
        self.firstVisit = firstVisit
        self.lastVisit = lastVisit
        self.tripIDs = tripIDs
    }
}

/// A place the user said they are often at, with the photos taken there: one album
/// suggestion instead of a trip per stay.
public struct RecurringPlace: Hashable, Sendable, Codable, Identifiable {
    /// The answer's id.
    public var id: AlbumistID
    public var center: GeoCoordinate
    public var name: String?
    public var assetIDs: [AssetID]
    public var distinctDays: Int
    public var firstDate: Date
    public var lastDate: Date
    /// What the place is to the user ("Eltern", "Arbeit"), when they said so.
    public var kind: PersonalPlaceKind? = nil
}

/// One separate time away (every stretch the trip detection found, also those too small for a
/// trip), with the place it mostly was at.
public struct AwayStay: Hashable, Sendable, Codable {
    public var start: Date
    public var end: Date
    /// Where most of the stay's days were (an excursion does not move it).
    public var mainPlace: GeoCoordinate
    public var photoCount: Int
    /// Index into `TripAnalysis.trips` when the stay became a trip.
    public var tripIndex: Int?
    /// The parts of a trip the user split in the Reise-Werkstatt share this number, the index in `TripAnalysis.stays` of
    /// their first part; every other stay has its own index. For the question they are one stay (E30-58, R1 Sollwerte:
    /// one stay in parts is not counted up).
    public var visit: Int
    /// The stay's other destinations (`RecurringPlaces.places`): for "Bist du hier öfter?" each is a stay of its own
    /// there, with the same `visit` (Fuchs 16.12.2026, E30-73, Z266: the fourth arrival in Barcelona counts, though it
    /// is part of the trip „Japan & Spanien“).
    public var otherPlaces: [StayPlace] = []
}

/// Everything the trip detection found: the trips, every stay away, and the photos at the
/// places the user is often at.
public struct TripAnalysis: Sendable {
    public var trips: [Trip]
    public var stays: [AwayStay]
    public var places: [RecurringPlace]
    /// Photos taken in the home town of their time and its surroundings (home radius). Places the user is often at are not home.
    public var atHome: Set<AssetID> = []
    /// The home at the end of the library; without one the place to ask about; how homes were found; the times found the other way (`keeping`).
    public var detectedHome: DetectedHome?, likelyHome: DetectedHome?, homeRule = HomeRule.time, asBefore: [DateInterval] = []
}

/// What the app asks about recurring places and "Keine Reise, hier bin ich öfter" (key `analysis.recurringPlaces`, rebuilt by every analysis).
public struct RecurringPlaceReport: Hashable, Sendable, Codable {
    public var candidates: [RecurringPlaceCandidate] = []
    /// Where each trip mostly was: the place the button on a trip suggestion marks.
    public var tripPlaces: [AlbumistID: GeoCoordinate] = [:]
    /// The places the user is often at, with their photos.
    public var places: [RecurringPlace] = []
    /// Without a home found, the place to ask „Dein Zuhause?“ about. And how homes were found (none: before 30.12.2026, `HomeRule.photoDays`).
    public var likelyHome: DetectedHome?, homeRule: HomeRule?
    /// The places Albumist found by itself (nil: none, or this build does not look for them), and with which „Dein Zuhause“.
    public var regular: [RegularPlace]?, regularHome: HomeSettings?

    public init(candidates: [RecurringPlaceCandidate] = [], tripPlaces: [AlbumistID: GeoCoordinate] = [:], places: [RecurringPlace] = []) {
        self.candidates = candidates
        self.tripPlaces = tripPlaces
        self.places = places
    }

    /// The report for an analysis. `trips` are the analysis' trips with their remembered ids
    /// (`TripIdentity.carryOver` keeps their order).
    public init(_ analysis: TripAnalysis, trips: [Trip], answers: RecurringPlaceAnswers) {
        precondition(trips.count == analysis.trips.count, "trips must be the analysis' trips")
        var tripPlaces: [AlbumistID: GeoCoordinate] = [:]
        for stay in analysis.stays {
            if let index = stay.tripIndex { tripPlaces[trips[index].id] = stay.mainPlace }
        }
        self.init(
            candidates: RecurringPlaces.candidates(stays: analysis.stays, tripIDs: trips.map(\.id), answers: answers),
            tripPlaces: tripPlaces,
            places: analysis.places
        )
        (likelyHome, homeRule) = (analysis.likelyHome, analysis.homeRule)
    }

    /// The open question to show on a trip, if a place it was at is visited again and again: about the place it mostly
    /// was at first, else about another of its destinations (Z266), which the card names.
    public func question(forTrip id: AlbumistID) -> RecurringPlaceCandidate? {
        let asked = candidates.filter { $0.tripIDs.contains(id) }
        return asked.first { isMainPlace($0, ofTrip: id) } ?? asked.first
    }

    /// The open question to show on a suggestion: a trip, or the album that gathers the trips
    /// to one place (the suggestions fold routine visits into one album), whose photos are
    /// mostly on trips to a place visited again and again. `tripOf` gives a photo's trip.
    public func question(for proposal: AlbumProposal, tripOf: (AssetID) -> AlbumistID?) -> RecurringPlaceCandidate? {
        if proposal.kind == .trip { return question(forTrip: proposal.id) }
        guard !candidates.isEmpty, !proposal.assetIDs.isEmpty else { return nil }
        var perTrip: [AlbumistID: Int] = [:]
        for id in proposal.assetIDs { if let trip = tripOf(id) { perTrip[trip, default: 0] += 1 } }
        // Only the trips that mostly were at the place: the photos of a trip to two places can be all at the other.
        return candidates
            .map { candidate in
                (candidate, candidate.tripIDs.filter { isMainPlace(candidate, ofTrip: $0) }.reduce(0) { $0 + (perTrip[$1] ?? 0) })
            }
            .filter { $0.1 * 2 > proposal.assetIDs.count }
            .max { $0.1 < $1.1 }?.0
    }

    /// The place "Keine Reise, hier bin ich öfter" marks for a suggestion: where its trip
    /// mostly was, or for an album of several trips, where the trip with most of its photos was.
    public func place(for proposal: AlbumProposal, tripOf: (AssetID) -> AlbumistID?) -> GeoCoordinate? {
        if proposal.kind == .trip { return tripPlaces[proposal.id] }
        var perTrip: [AlbumistID: Int] = [:]
        for id in proposal.assetIDs { if let trip = tripOf(id), tripPlaces[trip] != nil { perTrip[trip, default: 0] += 1 } }
        return perTrip.max { ($0.value, $1.key.rawValue) < ($1.value, $0.key.rawValue) }.flatMap { tripPlaces[$0.key] }
    }
}

public enum RecurringPlaces {
    /// Whether a place the user is often at gets its album ("Häufige Orte"), by what it is to
    /// them. The one rule for it: every place does for now, the places from "Dein Zuhause"
    /// ("Eltern", "Zweitwohnung", "Arbeit", own name) like the answers on a trip card. To leave
    /// out work, say `kind != .work` here (open question for the owner, 16.11.).
    public static func getsAnAlbum(_ kind: PersonalPlaceKind?) -> Bool {
        true
    }

    /// The suggestion id of the album of the place the user answered `answer` for: the same for
    /// as long as the answer exists, so decisions on the album stay attached.
    public static func proposalID(for answer: AlbumistID) -> AlbumistID {
        .stable("recurring-place", answer.rawValue)
    }

    /// A place is asked about from this many separate stays within `window` on, however close together: four stays in
    /// two weeks are asked about too (Fuchs 15.12.2026, E30-58, R1: „28-Tage-Grenze streichen“; before, they had to be
    /// spread over four weeks).
    public static let minimumStays = 4
    public static let window: TimeInterval = 365 * 86_400

    /// Places with at least `minimumStays` separate stays within a year, at least one trip and one stay mostly there,
    /// that the user has not answered for yet. Most visited first. Every destination of a stay counts as a stay there
    /// (`AwayStay.otherPlaces`, E30-73).
    public static func candidates(stays: [AwayStay], tripIDs: [AlbumistID], answers: RecurringPlaceAnswers) -> [RecurringPlaceCandidate] {
        /// One stay at one place: a stay's main place, or one of its other destinations.
        struct Visit { var place: GeoCoordinate; var start: Date; var end: Date; var visit: Int; var trip: Int?; var isMain: Bool }
        struct Group { var center: GeoCoordinate; var members: [Visit] }
        let visits = stays.flatMap { stay in
            [Visit(place: stay.mainPlace, start: stay.start, end: stay.end, visit: stay.visit, trip: stay.tripIndex, isMain: true)]
                + stay.otherPlaces.map { Visit(place: $0.center, start: $0.start, end: $0.end, visit: stay.visit, trip: stay.tripIndex, isMain: false) }
        }
        var groups: [Group] = []
        // Oldest first and a running center: the same stays always make the same groups.
        for visit in visits.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
            if let index = groups.indices.min(by: { GeoMath.distance(groups[$0].center, visit.place) < GeoMath.distance(groups[$1].center, visit.place) }),
               GeoMath.distance(groups[index].center, visit.place) <= RecurringPlaceAnswers.matchRadiusMeters {
                groups[index].members.append(visit)
                groups[index].center = GeoMath.centroid(groups[index].members.map(\.place)) ?? groups[index].center
            } else {
                groups.append(Group(center: visit.place, members: [visit]))
            }
        }
        let result = groups.compactMap { group -> RecurringPlaceCandidate? in
            // The parts of one trip the user split are one stay: a holiday in three parts is no three arrivals.
            let arrivals = Dictionary(grouping: group.members, by: \.visit).values.map { $0.map(\.start).min()! }
            // A trip with a stay here, and a stay mostly here: a place that is only one destination of others, like the
            // evening at a stopover on the way to each holiday, is not asked about (Fable review of Z266, M1).
            guard group.members.contains(where: \.isMain), group.members.contains(where: { $0.trip != nil }),
                  answers.answer(near: group.center) == nil, isRecurring(arrivals),
                  !isCommute(group.members.map { ($0.start, $0.end) }, at: group.center) else { return nil }
            return RecurringPlaceCandidate(
                id: .stable("recurring-place", String(format: "%.3f,%.3f", group.center.latitude, group.center.longitude)),
                center: group.center,
                stayCount: arrivals.count,
                firstVisit: group.members.map(\.start).min()!,
                lastVisit: group.members.map(\.end).max()!,
                tripIDs: group.members.compactMap(\.trip).map { tripIDs[$0] }
            )
        }
        return result.sorted { ($0.stayCount, $1.firstVisit) > ($1.stayCount, $0.firstVisit) }
    }

    /// At least `minimumStays` starts within one `window` (its last instant included).
    static func isRecurring(_ starts: [Date]) -> Bool {
        let sorted = starts.sorted()
        guard sorted.count >= minimumStays else { return false }
        var lo = 0
        for hi in sorted.indices {
            while sorted[hi].timeIntervalSince(sorted[lo]) > window { lo += 1 }
            if hi - lo + 1 >= minimumStays { return true }
        }
        return false
    }
}

extension ProposalEngine {
    /// The name of a place the user is often at: one place, so a town (Fuchs, iPhone test of
    /// build 36, 18.11.2026: "Bayern ist aber ein Bundesland in Deutschland und nenne Stadt").
    /// The trip rule (`primaryPlaceName`, kind vacation) where it names a town or a lake;
    /// otherwise the town with the most photos (ties: the first one in `places`), never the
    /// state or country while any town is known. Without any town, the trip rule's name.
    static func recurringPlaceName(_ places: [PlaceComponents], labels: Labels) -> (String?, PlaceKey?) {
        let (name, key, _) = primaryPlaceName(places, kind: .vacation, labels: labels)
        if let key, key.level == .locality || key.level == .pointOfInterest { return (name, key) }
        if let town = rankedTowns(places).first { return (town.name, town.key) }
        return (name, key)
    }

    /// One album per place the user is often at, instead of a trip per stay. Named after the
    /// place (the town most photos were taken in), never after what the place is to the user.
    /// Personal like a frequent place: never chosen automatically.
    func recurringPlaceProposals(_ places: [RecurringPlace], facts: [AssetFacts]) -> [AlbumProposal] {
        let labels = Labels(settings.titleLanguage)
        let byID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return places.compactMap { place -> AlbumProposal? in
            guard RecurringPlaces.getsAnAlbum(place.kind) else { return nil }
            // `facts` are the usable ones: photos the user excluded or ignored stay out.
            let members = place.assetIDs.filter { byID[$0] != nil }
            guard members.count >= settings.trips.minPhotos else { return nil }
            let gps = members.compactMap { byID[$0]?.gpsPlace }
            let (geoName, key) = Self.recurringPlaceName(gps, labels: labels)
            let title = geoName ?? place.name ?? labels.unknownPlace
            let dates = members.compactMap { byID[$0]?.asset.creationDate }
            let days = Set(dates.map { calendar.startOfDay(for: $0) }).count
            return AlbumProposal(
                id: RecurringPlaces.proposalID(for: place.id),
                kind: .frequentPlace,
                title: title,
                folderPath: [labels.folder(for: .frequentPlaces)],
                assetIDs: Set(members),
                reliability: .certain,
                reasons: [.recurringPlace(count: members.count, days: days)],
                dateRange: dates.min().flatMap { start in dates.max().map { DateInterval(start: start, end: $0) } },
                placeKeys: key.map { [$0] } ?? [],
                isSensitive: true
            )
        }
    }
}
