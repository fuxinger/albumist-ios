import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The picture of one trip while its sheet is open (A68): what it says, the photos offered for it and the one chosen. Everything is made on the
/// iPhone, without the network and without Apple's map; nothing leaves it before the user taps „Teilen“ and picks where it goes.
@MainActor @Observable
final class TripShare {
    enum State {
        case loading
        /// This trip has no picture, and why.
        case refused(TripPicture.Refusal)
        case ready(TripSharePage)
    }

    /// What the picture shows above its words.
    enum Choice: Hashable {
        case noPhoto
        case photo(AssetID)
    }

    /// How many photos are offered beside "Ohne Foto" and "Alle Fotos", and how many are looked at for them at most.
    static let offered = 4
    static let lookedAt = 14

    private(set) var state = State.loading
    private(set) var picture: TripPicture?
    /// Whether Albumist knows of a home: only then the sheet says that it is not on the picture.
    private(set) var knowsHome = true
    private(set) var choice = Choice.noPhoto
    /// The photos offered, in the order they were found; one taken out of all photos stands in the last place.
    private(set) var suggestions: [AssetID] = []
    /// Still looking for photos to offer.
    private(set) var isLooking = true
    /// All photos of the trip the picture may take, by day.
    private(set) var days: [PhotoDay] = []
    /// Photos whose file is not on the iPhone.
    private(set) var inCloud: Set<AssetID> = []
    /// How much of the line the preview has drawn, 0 ... 1.
    var drawn = 0.0
    /// The user chose: a suggestion found later takes nothing away from them.
    @ObservationIgnored private var hasChosen = false
    @ObservationIgnored private var askedForPlace: Set<AssetID> = []
    private var photos: [AssetID: TripSharePhoto] = [:]
    @ObservationIgnored private var pixels: [AssetID: CGSize] = [:]

    /// The photo on the picture now.
    var photo: TripSharePhoto? {
        if case .photo(let id) = choice { return photos[id] }
        return nil
    }

    func photo(of id: AssetID) -> TripSharePhoto? { photos[id] }

    // MARK: Loading

    func load(_ trip: AlbumistID, in model: AppModel) async {
        guard case .loading = state else { return }
        // The map the start page has, or one of its own where that is switched off: it is worked out on the iPhone and asks nobody.
        let data = await (model.travel.map ?? WorldMapData()).current(model)
        guard !Task.isCancelled else { return }
        guard let summary = data.summary else { return refuse(.placeUnknown) }
        let facts = data.factsByTrip[trip] ?? [], known = data === model.travel.map ? model.travel.places[trip] : nil
        let read = await Task.detached(priority: .userInitiated) { () -> (Result<TripPicture, TripPicture.Refusal>, [AssetFacts]) in
            let counted = known ?? summary.trip(trip).map { FilmJourney.countedPlaces(geometry: $0.geometry, ownFacts: facts, choices: FilmPictures.choices) }
            return (MapShare.picture(of: trip, in: summary, counted: counted), MapShare.photosToTake(facts, in: summary))
        }.value
        guard !Task.isCancelled else { return }
        switch read.0 {
        case .failure(let why): refuse(why)
        case .success(let picture):
            guard let onMap = summary.trip(trip) else { return refuse(.placeUnknown) }
            knowsHome = summary.home != nil || !(summary.everyHome ?? []).isEmpty
            let page = await Self.page(picture, words: TripShareWords(trip: onMap, photoCount: facts.count, model: model))
            guard !Task.isCancelled else { return }
            let taken = read.1.sorted { ($0.asset.creationDate ?? .distantFuture, $0.id.rawValue) < ($1.asset.creationDate ?? .distantFuture, $1.id.rawValue) }
            pixels = Dictionary(taken.map { ($0.id, CGSize(width: $0.asset.pixelWidth, height: $0.asset.pixelHeight)) }) { first, _ in first }
            days = PhotoDays.group(taken.map(\.id), facts: model.factsByID, fallback: .current, words: model.proposalWords)
            self.picture = picture
            state = .ready(page)
            // The trip's own cover first, as on its page, then the best photo of each place in turn.
            await look(for: [data.cover(onMap)].compactMap { $0 } + picture.photos, page: page)
        }
    }

    private func refuse(_ why: TripPicture.Refusal) {
        isLooking = false
        state = .refused(why)
    }

    /// Offers up to four sharp photos that are on the iPhone: first those whose faces are free of the words, the others only where too few are.
    private func look(for candidates: [AssetID], page: TripSharePage) async {
        var seen = Set<AssetID>(), rest: [AssetID] = []
        for id in candidates where pixels[id] != nil && seen.insert(id).inserted {
            guard suggestions.count < Self.offered, seen.count <= Self.lookedAt, !Task.isCancelled else { break }
            guard let photo = await read(id, page: page, onlySharp: true) else { continue }
            if photo.crop.facesClear { offer(photo) } else { rest.append(id) }
        }
        for id in rest where suggestions.count < Self.offered { if let photo = photos[id] { offer(photo) } }
        photos = photos.filter { suggestions.contains($0.key) || choice == .photo($0.key) }
        isLooking = false
    }

    private func offer(_ photo: TripSharePhoto) {
        guard !suggestions.contains(photo.id), !Task.isCancelled else { return }
        suggestions.append(photo.id)
        if !hasChosen, suggestions.count == 1 { choice = .photo(photo.id) }
    }

    /// The photo from the iPhone, as large as the picture needs it, never from iCloud; nil when it is not there (`inCloud`).
    private func read(_ id: AssetID, page: TripSharePage, onlySharp: Bool) async -> TripSharePhoto? {
        if let photo = photos[id] { return photo }
        let frame = TripPictureLayout.photoHeight(hasDrawing: page.hasDrawing)
        let wanted = CGSize(width: TripPictureLayout.width * TripPictureLayout.scale, height: frame * TripPictureLayout.scale)
        let image = await ThumbnailCache.shared.largeImage(for: id, pixels: Self.size(of: pixels[id] ?? wanted, filling: wanted))
        guard !Task.isCancelled else { return nil }
        let isSharp = image.map { ThumbnailRequest.isSharp($0, for: wanted) } ?? false
        if !isSharp {
            // A small photo that is all there may be taken by hand; the small preview of one in iCloud never.
            if onlySharp { return nil }
            guard image != nil, await PhotoShare.availability(of: id).canShare else {
                inCloud.insert(id)
                return nil
            }
        }
        guard let image, let look = await TripShareLook.look(at: image) else { return nil }
        let crop = TripPicturePhoto(aspect: image.size.height > 0 ? image.size.width / image.size.height : 1, faces: look.faces, focus: look.focus,
                                    frame: frame, title: page.title.height)
        let photo = TripSharePhoto(id: id, image: image, ground: look.ground, crop: crop)
        photos[id] = photo
        return photo
    }

    /// The size the whole photo has when it fills `frame`: what is asked of Photos, never more than the photo has or 4,096 pixels.
    private static func size(of photo: CGSize, filling frame: CGSize) -> CGSize {
        guard photo.width >= 1, photo.height >= 1 else { return frame }
        let scale = min(max(frame.width / photo.width, frame.height / photo.height), 1, 4_096 / max(photo.width, photo.height))
        return CGSize(width: (photo.width * scale).rounded(.up), height: (photo.height * scale).rounded(.up))
    }

    // MARK: Choosing

    func choose(_ new: Choice) {
        hasChosen = true
        choice = new
    }

    /// Takes a photo out of all photos; false when it is not on the iPhone. It stands in the last place of the row from then on.
    func take(_ id: AssetID) async -> Bool {
        guard case .ready(let page) = state, !inCloud.contains(id), await read(id, page: page, onlySharp: false) != nil else { return false }
        hasChosen = true
        if !suggestions.contains(id) {
            if suggestions.count >= Self.offered { photos[suggestions.removeLast()] = nil }
            suggestions.append(id)
        }
        choice = .photo(id)
        return true
    }

    /// Whether the photo's file is on the iPhone, for the cloud on its tile; asked once.
    func findOut(_ id: AssetID) async {
        guard askedForPlace.insert(id).inserted else { return }
        if await PhotoShare.availability(of: id) == .onlyInICloud { inCloud.insert(id) }
    }

    /// Moves the photo on the picture, in points of the picture.
    func move(from start: TripPicturePhoto, x: Double, y: Double) {
        guard case .photo(let id) = choice, var photo = photos[id] else { return }
        photo.crop = start.moved(x: x, y: y)
        photos[id] = photo
    }

    // MARK: Laying out

    /// The page for the words, off the main thread: a trip with many places tries many spots for their names.
    private static func page(_ picture: TripPicture, words: TripShareWords) async -> TripSharePage {
        var land: [[TripPictureDrawing.Point]] = []
        if case .town(let stop, let country) = picture.way { land = await PassportGeography.shared.land(of: country, around: stop.coordinate) }
        return await Task.detached(priority: .userInitiated) { [land] in words.page(picture, land: land) }.value
    }

    #if DEBUG
    /// AlbumistTests only: a sheet with its picture and photos there, without Photos.
    init(page: TripSharePage, picture: TripPicture, photos: [TripSharePhoto], days: [PhotoDay] = [], inCloud: Set<AssetID> = [], choice: Choice? = nil) {
        state = .ready(page)
        self.picture = picture
        self.photos = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        suggestions = photos.map(\.id)
        self.days = days
        self.inCloud = inCloud
        self.choice = choice ?? photos.first.map { .photo($0.id) } ?? .noPhoto
        drawn = 1
        isLooking = false
    }

    init(refused: TripPicture.Refusal) {
        state = .refused(refused)
        isLooking = false
    }
    #endif

    init() {}
}

extension WorldMapData {
    /// Loaded, and with the names, the home and the photos as they are now.
    func current(_ model: AppModel) async -> WorldMapData {
        await load(model)
        return await upToDate(model)
    }
}

/// The words of a trip's picture, read from the app once: the same numbers its page says (`TripWords`).
struct TripShareWords: Sendable {
    /// "Toskana" of "Toskana, September 2025".
    var name: String
    /// "Toskana, September 2025", for VoiceOver.
    var whole: String
    /// From the longest wording to the shortest; empty where the name says the time already.
    var when: [String]
    var days: Int
    var photos: Int

    @MainActor
    init(trip: MapTrip, photoCount: Int, model: AppModel) {
        var title = trip.title, days: Int?, photos: Int?
        if let proposal = model.proposals.first(where: { $0.id == trip.id }) {
            let card = model.proposalCard(for: proposal), words = model.tripWords(for: proposal, card: card)
            (title, days, photos) = (card.title, words.dayCount, words.photoCount)
        }
        self.init(title: title, geometry: trip.geometry, days: days ?? trip.geometry.days, photos: photos ?? photoCount)
    }

    init(title: String, geometry: TripGeometry, days: Int, photos: Int) {
        let when = WorldMapText.when(geometry), parts = FilmTitleText.parts(title: title, when: when)
        name = parts.name
        whole = parts.when == nil ? parts.name : "\(parts.name), \(when)"
        self.when = parts.when == nil ? [] : [when, WorldMapText.when(geometry, short: true), String(geometry.lastDay.year)]
        self.days = days
        self.photos = photos
    }

    /// "Italien", "7 Länder"; nil without a country, or where the name says it.
    private func country(_ picture: TripPicture) -> String? {
        guard picture.countries.count < 2 else { return String(localized: "\(picture.countries.count) Länder") }
        return picture.countries.first.map(WorldMapText.countryName).flatMap { TripPictureWords.says(name, $0) ? nil : $0 }
    }

    /// Everything laid out in the picture's fonts.
    func page(_ picture: TripPicture, land: [[TripPictureDrawing.Point]]) -> TripSharePage {
        let room = TripPictureLayout.width - 2 * TripPictureLayout.margin
        let title = TripPictureWords.title(name, room: room) { TripShareFonts.width($0, TripShareFonts.title($1)) } divisions: {
            TripShareFonts.divisions(of: $0)
        }
        let kicker = TripPictureWords.kicker(country: country(picture), when: when) {
            TripShareFonts.width(TripShareFonts.capitals($0), TripShareFonts.kicker, tracking: TripShareFonts.kickerTracking) <= room
        }
        func drawing(_ box: TripPictureBox) -> TripPictureDrawing {
            let width: (String, Double) -> Double = { TripShareFonts.width($0, TripShareFonts.name($1)) }
            return switch picture.way {
            case .route(let stops, let order): TripPictureRoute.drawing(stops: stops, order: order, in: box, width: width)
            case .town(let stop, _): TripPictureOutline.drawing(land: land, town: stop, in: box, width: width)
            case .none: TripPictureDrawing()
            }
        }
        let numbers = [(FilmFacts.Kind.days, days), (.places, picture.placeCount ?? 0), (.photos, photos)].filter { $0.1 > 0 }.map {
            TripSharePage.Number(number: $0.1.formatted(), word: FilmTexts.factWord($0.0, $0.1))
        }
        let spoken = [whole] + numbers.map { "\($0.number) \($0.word)" } + [Self.spoken(picture.way)].compactMap { $0 }
        return TripSharePage(title: title, kicker: kicker, numbers: numbers, underPhoto: drawing(.underPhoto), alone: drawing(.alone(title: title.height)),
                             spoken: spoken.joined(separator: ", "))
    }

    /// "Route von Florenz nach Montepulciano", "Umriss von Portugal mit Lissabon"; nil where the names are not known.
    private static func spoken(_ way: TripPicture.Way) -> String? {
        switch way {
        case .route(let stops, let order):
            guard let first = order.first.flatMap({ stops[$0].town }), let last = order.last.flatMap({ stops[$0].town }) else { return nil }
            return first == last ? String(localized: "Route von \(first) und zurück") : String(localized: "Route von \(first) nach \(last)")
        case .town(let stop, let country):
            guard let town = stop.town else { return nil }
            return String(localized: "Umriss von \(WorldMapText.countryName(country)) mit \(town)")
        case .none: return nil
        }
    }
}

/// What is seen in a photo for the picture: faces, where the eye goes, and the tone of its lower half. On the iPhone, off the main thread; Vision
/// holds the thread it is asked on (`OwnQueue`).
struct TripShareLook: Sendable {
    var faces: [FilmNormalizedRect]
    var focus: FilmNormalizedRect?
    var ground: TripPictureGround

    private static let looking = OwnQueue(label: "app.albumist.tripshare.look")

    /// Nil when the sheet went before its turn.
    static func look(at photo: UIImage) async -> TripShareLook? {
        await looking.run {
            let small = Self.small(photo)
            guard let points = small.cgImage else { return TripShareLook(faces: [], focus: nil, ground: .night) }
            let scene = FilmDepthExtractor.analyzeScene(points)
            let focus = FilmNormalizedRect(x: scene.focus.x, y: scene.focus.y, width: 0, height: 0)
            return TripShareLook(faces: scene.faces, focus: scene.salientBoxes.isEmpty ? nil : focus, ground: Self.ground(points))
        }
    }

    /// The photo upright, 640 pixels long.
    private static func small(_ photo: UIImage) -> UIImage {
        let scale = min(640 / max(photo.size.width, photo.size.height, 1), 1), format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let size = CGSize(width: max(1, (photo.size.width * scale).rounded()), height: max(1, (photo.size.height * scale).rounded()))
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in photo.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// The tone of the lower half, from 32 by 32 pixels of it.
    static func ground(_ photo: CGImage) -> TripPictureGround {
        let side = 32
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let half = CGRect(x: 0, y: photo.height / 2, width: photo.width, height: max(1, photo.height - photo.height / 2))
        guard let lower = photo.cropping(to: half), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return .night }
        let isDrawn = bytes.withUnsafeMutableBytes { memory -> Bool in
            guard let context = CGContext(data: memory.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.interpolationQuality = .high
            context.draw(lower, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        return isDrawn ? TripPictureGround(rgba: bytes) : .night
    }
}
