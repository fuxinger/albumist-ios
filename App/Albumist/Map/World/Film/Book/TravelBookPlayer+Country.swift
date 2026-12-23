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
            async let shape = TravelBookLand.shape(sheet, stops: film.stops, line: film.line)
            async let letters = printer.letters(film.title, when: when.localizedUppercase)
            let image = await TravelBookLand.picture(sheet, .init(width: TravelBookSheet.width, height: TravelBookSheet.height),
                                                     pixels: CGSize(width: 2_480, height: 1_800))
            var colours: TravelBookLand.Colours?
            if let image { colours = await TravelBookLand.colours(image, press: press) }
            let photos = await self?.prints(film, printer)
            let words = await letters, made = await TravelBookLand.withLakes(shape, colours?.ground), field = await TravelBookLand.field(made, press: press)
            let country = await Self.country(made, ground: colours?.ground, words: words, photos: photos?.photos ?? [])
            let nameless = await Self.country(made, ground: colours?.ground, words: nil, photos: photos?.photos ?? [])
            guard let self, !Task.isCancelled, let field else { return }
            land = Land(machine: machine, sheet: sheet, country: nameless, relief: field.relief, way: field.way, ground: colours?.texture,
                        prints: photos?.sheet.texture)
            show(country, field: field, colours: colours, words: words, photos: photos?.sheet)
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
        })
    }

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
        guard let sheet = await printer.sheet(images.map(\.image), aspects: aspects, columns: 5, rows: 1, side: 320) else { return nil }
        return (sheet, zip(images, zip(aspects, sheet.parts)).map { TravelBookCountry.Photo(stop: $0.stop, aspect: $1.0, part: $1.1) })
    }

    private func show(_ country: TravelBookCountry, field: TravelBookLand.Field, colours: TravelBookLand.Colours?, words: TravelBookPrinter.Letters?,
                      photos: TravelBookPrinter.Sheet?) {
        defer { landIsReady = true }
        // Too late: the page is already open and flat, the album goes on without mountains.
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
