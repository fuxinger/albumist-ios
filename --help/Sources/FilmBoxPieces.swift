import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/Map/World/Film/FilmStart.swift", line: 8)
struct FilmRequest: Identifiable {
    let id = UUID()
    var tripID: AlbumistID?
    let title: String
    let when: String
    let facts: FilmFacts
    let stops: [TripFlight.Stop]
    let home: GeoCoordinate?
    let captions: [FilmPlayer.Caption]
    let days: [Int?]
    let photos: [[AssetID]]
    var given: [UIImage?]?
    var givenSeconds: [Int: UIImage] = [:]
    var givenMontage: [Int: [UIImage]] = [:]
    var givenColdOpen: UIImage?
    let free: FreeFilm?
    /// What the album tells that opens and closes the film (A185); nil: today's beginning and end.
    var book: TravelBookSource?

    var edition: FilmEdition = .today
    private var journeyDraft = FilmJourneyProfile()

    var profile: FilmProfile {
        get { edition == .journey ? .journey(journeyDraft) : .today }
        set {
            switch newValue {
            case .today:
                edition = .today
            case .journey(let plan):
                edition = .journey
                journeyDraft = plan
            }
        }
    }

    func resolvedProfile(reduceMotion: Bool) -> FilmProfile {
        profile.resolved(reduceMotion: reduceMotion)
    }

    var mapLook: FilmMapLook {
        get { edition == .journey ? journeyDraft.mapLook : .satellite }
        set { journeyDraft.mapLook = newValue }
    }
    var bloom: PhotoBloom {
        get { journeyDraft.bloom }
        set { journeyDraft.bloom = newValue }
    }
    var pairs: [Int: PhotoPair] {
        get { journeyDraft.pairs }
        set { journeyDraft.pairs = newValue }
    }
    var seconds: [Int: AssetID] {
        get { journeyDraft.seconds }
        set { journeyDraft.seconds = newValue }
    }
    var coldOpenPhoto: AssetID? {
        get { journeyDraft.coldOpenPhoto }
        set { journeyDraft.coldOpenPhoto = newValue }
    }
    var solarAnchors: [FilmSolar.Anchor] {
        get { journeyDraft.solarAnchors }
        set { journeyDraft.solarAnchors = newValue }
    }
    var opening: FilmOpening {
        get { journeyDraft.opening }
        set { journeyDraft.opening = newValue }
    }
    var ending: FilmEnding {
        get { journeyDraft.ending }
        set { journeyDraft.ending = newValue }
    }
    var legLines: Bool {
        get { journeyDraft.legLines }
        set { journeyDraft.legLines = newValue }
    }
    var highlight: Int? {
        get { journeyDraft.highlight }
        set { journeyDraft.highlight = newValue }
    }
    var lineTones: Bool {
        get { journeyDraft.lineTones }
        set { journeyDraft.lineTones = newValue }
    }
    var lineupPhotos: Bool {
        get { journeyDraft.lineupPhotos }
        set { journeyDraft.lineupPhotos = newValue }
    }
    var wholeFirst: Int? {
        get { journeyDraft.wholeFirst }
        set { journeyDraft.wholeFirst = newValue }
    }
    var ride: Bool {
        get { journeyDraft.ride }
        set { journeyDraft.ride = newValue }
    }
    var passing: Set<Int> {
        get { journeyDraft.passing }
        set { journeyDraft.passing = newValue }
    }
    var combined: Bool {
        get { journeyDraft.combined }
        set { journeyDraft.combined = newValue }
    }
    var busiestStop: Int? {
        get { journeyDraft.busiestStop }
        set { journeyDraft.busiestStop = newValue }
    }
    var beginning: FilmBeginning {
        get { journeyDraft.beginning }
        set { journeyDraft.beginning = newValue }
    }
    var vias: [[GeoCoordinate]] {
        get { journeyDraft.vias }
        set { journeyDraft.vias = newValue }
    }
    var mostPhotos: Int? {
        get { journeyDraft.mostPhotos }
        set { journeyDraft.mostPhotos = newValue }
    }
    var directed: Bool {
        get { journeyDraft.directed }
        set { journeyDraft.directed = newValue }
    }

    func jumpWords(_ flight: TripFlight) -> [String] {
        flight.jumps.map { FilmTexts.jump(days: gap(from: $0.from, to: $0.to), meters: $0.meters) }
    }

    func legWords(_ flight: TripFlight) -> [String] {
        guard flight.legLines else { return [] }
        return flight.stops.indices.dropLast().map { from in
            let day = days.indices.contains(from + 1) ? days[from + 1] : nil
            return FilmTexts.leg(days: gap(from: from, to: from + 1), day: day, meters: flight.legMeters(from: from))
        }
    }

    func postcardWords(_ flight: TripFlight) -> [String] {
        flight.stops.indices.map { stop in
            let place = captions.indices.contains(stop) ? captions[stop].place : ""
            return FilmTexts.postcard(place: place, day: days.indices.contains(stop) ? days[stop] : nil)
        }
    }

    func postcardLines(count: Int) -> [[String]] {
        (0..<max(count, 0)).map { stop in
            let place = captions.indices.contains(stop) ? captions[stop].place : ""
            return FilmTexts.postcardLines(place: place, day: days.indices.contains(stop) ? days[stop] : nil)
        }
    }

    func shownCaptions(_ flight: TripFlight) -> [FilmPlayer.Caption] {
        guard let high = flight.highlight, captions.indices.contains(high) else { return captions }
        var shown = captions
        guard flight.combined else {
            shown[high].detail = FilmTexts.mostPhotos
            return shown
        }
        let longest = busiestStop == high ? [FilmTexts.personal(facts)].compactMap { $0 } : []
        let notes = (directed && mostPhotos != high ? [] : [FilmTexts.mostPhotos]) + longest
        guard !notes.isEmpty else { return shown }
        shown[high].detail = ""
        shown[high].note = notes
        return shown
    }

    private func gap(from: Int, to: Int) -> Int? {
        guard days.indices.contains(from), days.indices.contains(to), let first = days[from], let last = days[to] else { return nil }
        return last - first
    }

    init(trip: MapTrip, film: TripFilm, photos: TripPhotos, free: FreeFilm?) {
        self.free = free
        tripID = trip.id
        title = trip.title
        when = WorldMapText.when(trip.geometry)
        facts = FilmFacts(trip: trip, film: film)
        stops = TripFlight.stops(of: film, geometry: trip.geometry)
        home = trip.home?.coordinate
        captions = FilmTexts.captions(trip, film)
        days = film.stations.map { $0.dayNumber(in: trip.geometry) }
        self.photos = film.stations.map { photos.best(ofPlaces: $0.placeIndices, limit: FilmPictures.choices) }
        profile = .today
    }

    init(tripID: AlbumistID?, title: String, when: String, facts: FilmFacts, stops: [TripFlight.Stop], home: GeoCoordinate?,
         captions: [FilmPlayer.Caption], days: [Int?], photos: [[AssetID]], free: FreeFilm?, profile: FilmProfile) {
        self.tripID = tripID
        self.title = title
        self.when = when
        self.facts = facts
        self.stops = stops
        self.home = home
        self.captions = captions
        self.days = days
        self.photos = photos
        self.free = free
        self.profile = profile
    }

    #if DEBUG
    init(title: String, when: String, facts: FilmFacts, stops: [TripFlight.Stop], home: GeoCoordinate?, captions: [FilmPlayer.Caption],
         given: [UIImage?], days: [Int?] = []) {
        free = nil
        tripID = nil
        self.title = title
        self.when = when
        self.facts = facts
        self.stops = stops
        self.home = home
        self.captions = captions
        self.days = days
        photos = Array(repeating: [], count: stops.count)
        self.given = given
        profile = .today
    }
    #endif
}
#sourceLocation()
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/Map/World/Film/FilmStart.swift", line: 226)
struct FreeFilm {
    let trip: FilmTrip
    let trips: FilmTrips
}
#sourceLocation()
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/Map/World/Film/FilmStart.swift", line: 329)
struct FilmWatching: Hashable {
    var playing: Bool
    var finished: Bool
}
#sourceLocation()
enum Theme {
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/DesignSystem/Theme.swift", line: 9)
    enum Spacing {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 24
    }
#sourceLocation()
}
enum CoverLoader {
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/DesignSystem/CoverLoader.swift", line: 114)
    nonisolated static func placement(imageSize: CGSize, focus: UnitPoint, filling size: CGSize) -> CGRect {
        let imageWidth = max(imageSize.width, 1), imageHeight = max(imageSize.height, 1)
        let scale = max(size.width / imageWidth, size.height / imageHeight)
        let drawn = CGSize(width: imageWidth * scale, height: imageHeight * scale)
        let x = min(0, max(size.width - drawn.width, size.width / 2 - focus.x * drawn.width))
        let y = min(0, max(size.height - drawn.height, size.height / 2 - focus.y * drawn.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: drawn)
    }
#sourceLocation()
}
enum ThumbnailRequest {
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/Views/ThumbnailRequest.swift", line: 133)
    static let sharpShare: CGFloat = 0.7
#sourceLocation()
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/Views/ThumbnailRequest.swift", line: 138)
    nonisolated static func isSharp(_ image: UIImage, for target: CGSize) -> Bool {
        let width = image.size.width * image.scale, height = image.size.height * image.scale
        guard width >= 1, height >= 1, target.width >= 1, target.height >= 1 else { return false }
        return max(target.width / width, target.height / height) * sharpShare <= 1
    }
#sourceLocation()
}
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/Views/ThumbnailCache+Covers.swift", line: 28)
enum CoverFetch {
    /// The photo at the asked size, or only the small preview Photos keeps of it
    /// (`ThumbnailRequest.isSharp` tells them apart).
    case image(UIImage, screenshot: Bool)
    /// Photos answered: it does not know the photo (deleted), or has nothing of it on the device.
    case missing
    /// Photos did not answer in time (it is busy), or the request was cancelled: nothing is known.
    case noAnswer
}
#sourceLocation()
enum WorldMapText {
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/Map/World/WorldMapData.swift", line: 145)
    static func when(_ geometry: TripGeometry) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = geometry.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
        let style = Date.FormatStyle(date: .omitted, time: .omitted, calendar: calendar, timeZone: calendar.timeZone)
        let end = style.month(.wide).year().format(geometry.end.addingTimeInterval(-1))
        let start = style.month(.wide).year().format(geometry.start)
        guard start != end else { return start }
        let sameYear = calendar.component(.year, from: geometry.start) == calendar.component(.year, from: geometry.end.addingTimeInterval(-1))
        return "\(sameYear ? style.month(.wide).format(geometry.start) : start) – \(end)"
    }
#sourceLocation()
#sourceLocation(file: "/home/user/albumist-ios/App/Albumist/Map/World/WorldMapData.swift", line: 169)
    static func placeName(_ trip: MapTrip, _ index: Int) -> String {
        guard trip.geometry.places.indices.contains(index), let name = trip.geometry.places[index].name, !name.isEmpty else { return trip.title }
        return name
    }
#sourceLocation()
}
