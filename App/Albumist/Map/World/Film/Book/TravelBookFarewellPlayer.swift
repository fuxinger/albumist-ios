import Metal
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// Plays the album that closes a trip film (A185, `TravelBookFarewell`): the film's last picture lies in it, it closes and comes apart into the
/// trips' photos. It has no clock of its own while the film runs: the film's shows it (`FilmPlayer`), so pausing and hurrying are the
/// film's; only the evening goes on moving once the film is over.
@MainActor
final class TravelBookFarewellPlayer {
    let canvas = TravelBookCanvas()
    /// Everything is there; the film may go over into it.
    private(set) var isReady = false
    /// For the diagnostics report: why there was no such end.
    private(set) var problem: String?

    private let book: TravelBookPlayer
    private let flight: TripFlight
    private let titlesTop: Double
    private let map: FilmMap
    /// Apple's still of the film's last map, until it lies in the album.
    private var ground: CGImage?
    /// The film stood on a ground of its own (`FilmMap.isOwn`): that one's last picture lies in the album instead of Apple's.
    var lastPicture: CGImage?
    #if ALBUMIST_OWNER
    /// The country as that ground looks from above. It lies in the album only with that ground's last picture.
    private var ownLand: TravelBookPlayer.Land?
    /// The album's double page shows it.
    private(set) var hasOwnPage = false
    #endif
    /// The ground of its own still makes that picture.
    var awaitsPicture = false
    /// The film's last picture as it will lie in the album, but for the places' marks, and whether a ground of its own gave it.
    private var laid: Laid?
    private var laying: Task<Void, Never>?
    /// The film goes no further than right before the album meanwhile (`FilmPlayback.stand(before:)`).
    var isWaiting: Bool { awaitsPicture || isLaying }
    private var isLaying = false
    /// Milliseconds until it was drawn, off the main thread, and those the main thread took to lay it in the album (`take`).
    private var ahead: Int?, taken: Int?
    private var farewell: TravelBookFarewell?
    private var renderer: TravelBookRenderer?
    private var task: Task<Void, Never>?
    private var link: CADisplayLink?
    private var after: (since: Double, time: Double)?
    /// The start page's photo in the middle of the closing row (A204); nil: the film did not begin on its stage.
    var title: Title?
    private var titleIndex: Int?
    private var shownAt: Double?

    private struct Laid {
        let picture: TravelBookStill.Picture, draft: TravelBookPress.Draft, isOwn: Bool
    }

    struct Title {
        let photo: AssetID
        let picture: CGImage
        /// Which photo the film shows of a stop, and the stop's other ones, the best first.
        let own: @MainActor (Int) -> AssetID?
        let more: [[AssetID]]
    }

    /// The film begins with it so many seconds before it is seen.
    static let before = 22.0
    /// The camera stands still from `FilmPlanner`'s last run on, 0.6 s before the album comes; what is still to be done begins so many seconds before.
    static let rest = 0.55
    /// Sizes of the small photos' picture and of a large one, in pixels.
    private static let card = 192, large = 1_100, moved = 720

    /// A large photo with a motion of its own: it moves while it comes near.
    private struct Moving {
        let photo: AssetID
        let size: (width: Int, height: Int)
        var clip: TravelBookClip?
        var hasBegun = false
    }

    private var moving: [Int: Moving] = [:]

    init(book: TravelBookPlayer, film: FilmPlayer, titlesTop: Double) {
        (self.book, flight, map, self.titlesTop) = (book, film.flight, film.map, titlesTop)
    }

    /// `favourite`: the photo the film's end has always shown of a stop.
    func prepare(favourite: @escaping @MainActor (Int) -> UIImage?) {
        // The country may still be on its way: looked for again with every picture until the end begins (Z517, K5).
        guard task == nil, !isReady, problem == nil, book.land != nil else { return }
        // Asked at the film's beginning only, it came to an iPhone that had got hot or short of memory on the way (E30-154, finding Z617).
        if let obstacle = TravelBookPlayer.obstacle { return problem = obstacle }
        task = Task { [weak self] in await self?.load(favourite) }
    }

    private func load(_ favourite: @MainActor (Int) -> UIImage?) async {
        guard let land = book.land else {
            problem = "country"
            return
        }
        async let still = TravelBookStill.last(of: flight, on: map)
        let request = book.request, printer = TravelBookPrinter(press: land.machine.press), renderer = TravelBookRenderer(machine: land.machine)
        (renderer.relief, renderer.way, renderer.ground) = (land.relief, land.way, land.ground)
        renderer.pictures[.prints] = land.prints
        renderer.cover = land.cover
        renderer.title = await printer.title(String(localized: "Meine Reisen"), years: book.years)
        let flock = TravelBookFlock(trip: request.trip, others: request.others, place: request.place)
        let small = await request.photos(flock.small, side: Double(Self.card)), cards = flock.small.compactMap { small[$0] }
        guard !Task.isCancelled else { return }
        guard let sheet = await printer.grid(cards, aspects: Array(repeating: 1, count: cards.count), columns: 8, rows: 8, side: Self.card) else {
            problem = "photos"
            return
        }
        renderer.pictures[.cards] = sheet.texture
        let shapes = await large(flock.big, request, printer, renderer)
        var evening: Double?
        if let photo = flock.evening, let image = await request.photo(photo, side: Double(Self.large) * 2) {
            let shape = Self.shape(image), size = Self.size(shape, longest: Self.large * 2)
            renderer.pictures[.evening] = await printer.photo(image, width: size.width, height: size.height)
            evening = shape
        }
        let landings = await landings(favourite, printer, renderer)
        ground = await still
        if ground == nil, !Task.isCancelled { ground = await TravelBookStill.last(of: flight, on: map) }
        guard !Task.isCancelled else { return }
        // A black one would lie in the album like a hole.
        if let found = ground, TravelBookStill.isBlack(found) == true { ground = nil }
        guard ground != nil else {
            problem = "map"
            return
        }
        let start = land.sheet.landing(flight.camera(at: flight.farewell ?? flight.duration), below: flight.lens.below, height: flight.lens.height)
        var made = TravelBookFarewell(start: start, width: flight.lens.width, height: flight.lens.height, titlesTop: titlesTop, small: cards.count,
                                      big: shapes, evening: evening, landings: landings, seed: flock.small.count * 7 + landings.count)
        (made.country, made.photo) = (land.country, land.cover.map(TravelBookCover.Photo.init(of:)))
        #if ALBUMIST_OWNER
        ownLand = await book.ownLand()
        guard !Task.isCancelled else { return }
        #endif
        (farewell, self.renderer, isReady) = (made, renderer, true)
    }

    /// The large photos that come close: their pictures, and the shape of each.
    private func large(_ photos: [AssetID], _ request: TravelBookRequest, _ printer: TravelBookPrinter, _ renderer: TravelBookRenderer) async -> [Double] {
        var shapes: [Double] = []
        for photo in photos {
            guard let image = await request.photo(photo, side: Double(Self.large)), !Task.isCancelled else { continue }
            let shape = Self.shape(image), size = Self.size(shape, longest: Self.large)
            renderer.pictures[.big(shapes.count)] = await printer.photo(image, width: size.width, height: size.height)
            if request.moves(photo) { moving[shapes.count] = Moving(photo: photo, size: Self.size(shape, longest: Self.moved)) }
            shapes.append(shape)
        }
        return shapes
    }

    /// Where the favourite photos come back to, above the closing titles, and their pictures.
    private func landings(_ favourite: @MainActor (Int) -> UIImage?, _ printer: TravelBookPrinter,
                          _ renderer: TravelBookRenderer) async -> [TravelBookFarewell.Landing] {
        var landings: [TravelBookFarewell.Landing] = []
        let slots = FilmEditorialFinale.layoutPrints(selectedStops: flight.editorialFinale.selectedStops, lens: flight.lens, titlesTop: titlesTop)
        let row = title.map { title in
            TravelBookFlock.row(own: slots.map { title.own($0.stop) }, more: slots.map { title.more.indices.contains($0.stop) ? title.more[$0.stop] : [] },
                                title: title.photo)
        }
        for (index, slot) in slots.enumerated() {
            let image: UIImage? = switch row?[index] ?? .own {
            case .title: title.map { UIImage(cgImage: $0.picture) }
            case .own: favourite(slot.stop)
            case .middle: favourite(slots[TravelBookFlock.middle(of: slots.count)].stop)
            case .other(let photo): await book.request.photo(photo, side: 600)
            }
            guard let image, !Task.isCancelled else { continue }
            if row?[index] == .title { titleIndex = landings.count }
            let size = Self.size(slot.width / slot.height, longest: 400)
            renderer.pictures[.returned(landings.count)] = await printer.photo(image, width: size.width, height: size.height)
            landings.append(.init(x: slot.x, y: slot.y, width: slot.width, height: slot.height))
        }
        return landings
    }

    private static func shape(_ image: UIImage) -> Double { min(max(Double(image.size.width / max(image.size.height, 1)), 0.5), 2.4) }

    private static func size(_ shape: Double, longest: Int) -> (width: Int, height: Int) {
        (max(Int(Double(longest) * min(shape, 1)), 2), max(Int(Double(longest) * min(1 / shape, 1)), 2))
    }

    private func move(at time: Double, _ renderer: TravelBookRenderer) {
        for (index, big) in moving {
            let age = time - TravelBookFarewell.bigStarts[index]
            if age > TravelBookFarewell.bigStay || (age >= 0 && !big.hasBegun && big.clip?.isReady != true) {
                // Its last picture stays as it flies off; one whose motion did not come in time stays the photo.
                big.clip?.stop()
                moving[index] = nil
            } else if let clip = big.clip {
                guard age >= 0 else { continue }
                moving[index]?.hasBegun = true
                if let texture = clip.picture(at: age) { renderer.pictures[.big(index)] = texture }
            } else if age > -2.6 {
                moving[index]?.clip = TravelBookClip(seconds: TravelBookFarewell.bigStay, size: .init(width: big.size.width, height: big.size.height),
                                                     press: renderer.machine.press) { [request = book.request] in await request.motion(big.photo) }
            }
        }
    }

    /// Where the start page's photo lies in the row just now; nil: it is not there yet.
    var titlePlace: TravelBookFarewell.Landing? {
        guard let farewell, let titleIndex, let shownAt else { return nil }
        return farewell.print(titleIndex, at: shownAt)
    }

    /// The closed album lies there, with the photo on its cover.
    var showsCover: Bool { shownAt.map { farewell?.showsCover(at: $0) == true } ?? false }

    func show(at time: Double) {
        guard let farewell, let renderer else { return }
        shownAt = time
        move(at: time, renderer)
        if renderer.pace.isShort { canvas.coarser(renderer.pace) }
        renderer.show(farewell.frame(at: time), on: canvas.metal)
    }

    // MARK: Once the film is over

    /// The sky and the last photos go on moving a little, for as long as someone looks (`stay`), at half the pictures.
    func goOn(from time: Double) {
        guard link == nil, farewell != nil else { return }
        after = (CACurrentMediaTime(), time)
        let link = CADisplayLink(target: TravelBookFarewellTick(player: self), selector: #selector(TravelBookFarewellTick.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private static let stay = 15.0

    fileprivate func tick(_ now: Double) {
        guard let after else { return }
        let gone = max(now - after.since, 0)
        // It comes to rest instead of stopping short.
        let share = min(gone / Self.stay, 1), run = Self.stay * (share - share * share * share / 3)
        show(at: after.time + run)
        if share >= 1 { rest() }
    }

    private func rest() {
        link?.invalidate()
        link = nil
    }

    /// The film's end is there and the album is not: it does not come any more.
    func giveUp() {
        if problem == nil { problem = book.land == nil ? "country" : "late" }
        close()
    }

    func close() {
        rest()
        task?.cancel()
        laying?.cancel()
        for big in moving.values { big.clip?.stop() }
        moving = [:]
        (task, renderer, farewell, ground, isReady) = (nil, nil, nil, nil, false)
        (laying, laid, isLaying, awaitsPicture) = (nil, nil, false, false)
        #if ALBUMIST_OWNER
        ownLand = nil
        #endif
        canvas.empty()
    }

    /// Its part of the diagnostics report's line.
    func report(into line: inout TravelBookMeasurement, isShown: Bool) {
        line.ending = isShown ? "shown" : problem
        (line.endAhead, line.endLaid) = (ahead, taken)
        if let counts = renderer?.pace.counts { (line.endPictures, line.endSlow, line.endLongest) = (counts.all, counts.slow, counts.longest) }
    }
}

/// The film's last picture comes into the album.
extension TravelBookFarewellPlayer {
    /// All of the film's last picture that rests by now is drawn, off the main thread. Only the last place's photo still rises on its stem, so the
    /// marks come at the last moment (`take`). Drawn there as a whole, the picture held the film for 230 ms on an iPhone (Z517, K1).
    func lay() {
        guard isReady, laying == nil, !map.isOwn || lastPicture != nil, let ground = lastPicture ?? ground, let press = book.land?.machine.press,
              let picture = TravelBookStill.picture(ground, of: map) else { return }
        let isOwn = lastPicture != nil, began = CACurrentMediaTime()
        isLaying = true
        laying = Task { [weak self] in
            let draft = await TravelBookPrinter(press: press).last(picture)
            guard let self, !Task.isCancelled else { return }
            laid = draft.map { Laid(picture: picture, draft: $0, isOwn: isOwn) }
            (isLaying, ahead) = (false, Self.milliseconds(since: began))
        }
    }

    /// Nothing was drawn ahead: the film came to its end by a jump, or its own ground gave no picture.
    private func layNow() {
        guard let ground = lastPicture ?? ground, let picture = TravelBookStill.picture(ground, of: map),
              let draft = try? book.land?.machine.press.draft(picture.width, picture.height, { picture.draw(in: $0) }) else { return }
        laid = Laid(picture: picture, draft: draft, isOwn: lastPicture != nil)
    }

    private static func milliseconds(since began: Double) -> Int { Int((CACurrentMediaTime() - began) * 1_000) }

    /// The film's last picture lies in the album first; the map stands still by now.
    func take() {
        let began = CACurrentMediaTime()
        laying?.cancel()
        isLaying = false
        if laid == nil { layNow() }
        guard let renderer, let laid else { return }
        let marks = TravelBookStill.marks(on: map)
        renderer.machine.press.again(laid.draft, marks.map { laid.picture.place($0.reach) }) { sheet in
            laid.picture.draw(in: sheet) { TravelBookStill.draw(marks, in: $0) }
        }
        renderer.film = laid.draft.texture
        farewell?.pictureHasLine = laid.isOwn && map.groundDrawsLine
        #if ALBUMIST_OWNER
        if laid.isOwn, let ownLand {
            (renderer.relief, renderer.way, renderer.ground) = (ownLand.relief, ownLand.way, ownLand.ground)
            farewell?.country = ownLand.country
            hasOwnPage = true
        }
        ownLand = nil
        #endif
        (ground, lastPicture, self.laid, taken) = (nil, nil, nil, Self.milliseconds(since: began))
        #if DEBUG
        // One nobody can read counts as black: run 51310716013 said that all was well.
        let isBlack = laid.draft.picture.flatMap(TravelBookStill.isBlack) ?? true
        book.log?("FILM_BOOK last picture=\(laid.picture.width)x\(laid.picture.height) black=\(isBlack ? 1 : 0) ahead=\(ahead ?? -1) taken=\(taken ?? -1)")
        #endif
    }
}

/// The frame clock must not keep the player.
@MainActor private final class TravelBookFarewellTick: NSObject {
    weak var player: TravelBookFarewellPlayer?

    init(player: TravelBookFarewellPlayer) {
        self.player = player
        super.init()
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let player else {
            link.invalidate()
            return
        }
        player.tick(link.targetTimestamp)
    }
}
