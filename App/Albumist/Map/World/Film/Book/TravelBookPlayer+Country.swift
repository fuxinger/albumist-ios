import CoreGraphics
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// The country that rises out of the album's last page, and the finer pictures the camera dives into.
extension TravelBookPlayer {
    /// The film is worked out: the country can be made.
    func film(_ film: Film) {
        self.film = film
        if let given = request.given { self.film?.photos = given.stops }
        loadLand()
    }

    func loadLand() {
        guard let film, let renderer, !isLoadingLand, let sheet = TravelBookSheet(places: film.stops + film.line) else { return }
        isLoadingLand = true
        let height = canvas.bounds.height
        let landing = sheet.landing(film.camera, below: film.below, height: height > 0 ? height : 874)
        opening.landing = landing
        let machine = renderer.machine, press = machine.press, printer = TravelBookPrinter(press: press), when = request.when
        landTask = Task { [weak self] in
            async let picture = TravelBookLand.picture(sheet, .init(width: TravelBookSheet.width, height: TravelBookSheet.height),
                                                       pixels: CGSize(width: 2_480, height: 1_800))
            async let shape = TravelBookLand.shape(sheet, stops: film.stops, line: film.line)
            async let letters = printer.letters(film.title, when: when.localizedUppercase)
            let photos = await self?.prints(film, printer), parts = await Parts(sheet: sheet, shape: shape, words: letters, photos: photos)
            let paper = Task { [weak self] in
                try? await Task.sleep(for: TravelBookLand.patience)
                guard !Task.isCancelled else { return }
                await self?.make(parts, colours: nil, machine)
            }
            var colours: TravelBookLand.Colours?
            if let image = await picture { colours = await TravelBookLand.colours(image, press: press) }
            paper.cancel()
            await paper.value
            guard let self, !Task.isCancelled else { return }
            if colours != nil || land == nil { await make(parts, colours: colours, machine) }
            // The album waits for this moment before it turns to the country (`TravelBookClock`), though not for ever.
            landIsReady = true
        }
        tasks.append(Task { [weak self] in
            var images: [CGImage] = []
            let sides = TravelBookSheet.sides(for: landing), side = TravelBookLand.finerSide
            for wide in sides {
                guard !Task.isCancelled, let image = await TravelBookLand.picture(sheet, .init(x: landing.x, z: landing.z, width: wide, height: wide),
                                                                                  pixels: CGSize(width: side, height: side)) else { break }
                images.append(image)
            }
            let finer = await TravelBookLand.finer(images, sides: sides, press: press)
            // Not while they are already seen: they would jump.
            guard let self, let finer, !Task.isCancelled, clock.time < clock.score.rises + 5.5 else { return }
            self.renderer?.near = finer.texture
            opening.sides = finer.sides
            #if DEBUG
            log?(String(format: "FILM_BOOK finer=%ld after=%.2f", finer.sides.count, CACurrentMediaTime() - began))
            #endif
        })
    }

    /// What the country is made of, but for its colours.
    struct Parts {
        let sheet: TravelBookSheet
        let shape: TravelBookLand.Shape
        let words: TravelBookPrinter.Letters?
        let photos: (sheet: TravelBookPrinter.Sheet, photos: [TravelBookCountry.Photo])?
    }

    /// Makes the country, for the opening while its page is still to come and for the album's end; `colours`: Apple's picture, or none yet.
    private func make(_ parts: Parts, colours: TravelBookLand.Colours?, _ machine: TravelBookMachine) async {
        let made = await TravelBookLand.withLakes(parts.shape, colours?.ground), photos = parts.photos?.photos ?? []
        guard let field = await TravelBookLand.field(made, press: machine.press) else { return }
        let country = await Self.country(made, ground: colours?.ground, words: parts.words, photos: photos)
        let nameless = await Self.country(made, ground: colours?.ground, words: nil, photos: photos)
        guard !Task.isCancelled else { return }
        land = Land(machine: machine, sheet: parts.sheet, country: nameless, relief: field.relief, way: field.way, ground: colours?.texture,
                    prints: parts.photos?.sheet.texture, cover: cover)
        #if ALBUMIST_OWNER
        if request.ownPage != nil { self.parts = parts }
        #endif
        show(country, field: field, colours: colours, words: parts.words, photos: parts.photos?.sheet)
    }

    #if ALBUMIST_OWNER
    /// The country for the album's end as the film's own ground looks from above; nil: there is no such picture.
    func ownLand() async -> Land? {
        guard let page = request.ownPage, let parts, let land, let image = await page(parts.sheet),
              let colours = await TravelBookLand.colours(image, press: land.machine.press) else { return nil }
        let made = await TravelBookLand.withLakes(parts.shape, colours.ground)
        guard let field = await TravelBookLand.field(made, press: land.machine.press) else { return nil }
        let country = await Self.country(made, ground: colours.ground, words: nil, photos: parts.photos?.photos ?? [])
        return Land(machine: land.machine, sheet: parts.sheet, country: country, relief: field.relief, way: field.way, ground: colours.texture,
                    prints: land.prints, cover: land.cover)
    }
    #endif

    @concurrent
    nonisolated private static func country(_ shape: TravelBookLand.Shape, ground: TravelBookGround?, words: TravelBookPrinter.Letters?,
                                            photos: [TravelBookCountry.Photo]) async -> TravelBookCountry {
        TravelBookCountry(stops: shape.stops.map { (x: $0.x, z: $0.z) }, way: shape.way.points, relief: shape.relief, ground: ground, latitude: shape.latitude,
                          photos: photos, name: words?.name ?? [], date: words?.date, seed: 31)
    }

    /// The photos that fold up at their places: the best of up to five stops, spread over the trip.
    private func prints(_ film: Film, _ printer: TravelBookPrinter) async -> (sheet: TravelBookPrinter.Sheet, photos: [TravelBookCountry.Photo])? {
        let shown = film.photos.indices.filter { film.photos[$0] != nil }, most = 5
        let chosen = shown.count <= most ? shown : (0..<most).map { shown[$0 * (shown.count - 1) / (most - 1)] }
        var images: [(stop: Int, image: UIImage)] = []
        for stop in chosen {
            if let id = film.photos[stop], let image = await request.photo(id, side: 340) { images.append((stop, image)) }
        }
        let aspects = images.map { min(max(Double($0.image.size.width / max($0.image.size.height, 1)), 0.75), 1.6) }
        guard let sheet = await printer.grid(images.map(\.image), aspects: aspects, columns: 5, rows: 1, side: 320) else { return nil }
        return (sheet, zip(images, zip(aspects, sheet.parts)).map { TravelBookCountry.Photo(stop: $0.stop, aspect: $1.0, part: $1.1) })
    }

    private func show(_ country: TravelBookCountry, field: TravelBookLand.Field, colours: TravelBookLand.Colours?, words: TravelBookPrinter.Letters?,
                      photos: TravelBookPrinter.Sheet?) {
        // Too late: the page is already open, as it is then.
        guard clock.time <= clock.score.holds + 0.1, let renderer else { return }
        (renderer.relief, renderer.way, renderer.ground) = (field.relief, field.way, colours?.texture)
        renderer.pictures[.letters] = words?.texture
        renderer.pictures[.prints] = photos?.texture
        opening.country = country
        opening.hasPicture = colours != nil
        countryAfter = CACurrentMediaTime() - began
        #if DEBUG
        log?(String(format: "FILM_BOOK country=%.2f first=%.2f picture=%d trees=%d mem=%ld", countryAfter ?? 0, firstPicture ?? 0, colours == nil ? 0 : 1,
                    country.count, FilmMemory.megabytes() ?? 0))
        #endif
    }
}
