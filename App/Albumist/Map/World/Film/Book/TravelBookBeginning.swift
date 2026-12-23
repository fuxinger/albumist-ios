import Observation
import SwiftUI
import AlbumistCore
import AlbumistMap

/// The album's beginning on the film's screen (`TripFlightView`): whether there is one is decided once, right after the tap; the film is
/// worked out behind it.
@MainActor @Observable
final class TravelBookBeginning {
    private(set) var book: TravelBookPlayer?
    private var task: Task<TravelBookPlayer?, Never>?
    /// The film begins with its title card.
    private var hasNone = false
    /// For the diagnostics report: why.
    @ObservationIgnored private var why: String?
    /// Paused with the button before the film's player is there; it may come before the album itself.
    @ObservationIgnored var isPaused = false { didSet { if isPaused { book?.pause() } else { book?.resume() } } }
    #if DEBUG
    @ObservationIgnored var log: (@MainActor (String) -> Void)?
    @ObservationIgnored var onFrame: (@MainActor (Double) -> Void)?
    #endif

    /// It plays, or will in a moment: no title card, no paper.
    func isShown(before film: Bool, of request: FilmRequest, calm: Bool) -> Bool {
        !hasNone && book?.problem == nil && (task != nil || (film && Self.obstacle(request, calm: calm) == nil))
    }

    /// The film has gone over into Apple's map: the next time the trip begins with the short album.
    var hasPlayed: Bool { book.map { $0.isAtCut && $0.problem == nil } ?? false }

    private static func obstacle(_ request: FilmRequest, calm: Bool) -> String? {
        if request.book == nil || request.edition != .journey { return "off" }
        return calm ? "Reduce Motion" : TravelBookPlayer.obstacle
    }

    func open(_ request: FilmRequest, calm: Bool, isPaused: Bool) {
        guard task == nil, !hasNone else { return }
        self.isPaused = isPaused
        if let obstacle = Self.obstacle(request, calm: calm) {
            (hasNone, why) = (true, obstacle)
            return
        }
        guard let source = request.book else { return }
        let isSeen = request.tripID.map(TravelBookSeen.contains) ?? false
        task = Task {
            guard let asked = await source.request(), !Task.isCancelled else {
                (hasNone, why) = (true, "no photo")
                return nil
            }
            let made = TravelBookPlayer(asked, version: isSeen ? .short : .long)
            #if DEBUG
            made.log = log
            // The album's time stands in the recording before the film's own.
            made.onFrame = { [weak made, onFrame] in if made?.isAtCut == false { onFrame?($0 - 60) } }
            #endif
            book = made
            made.start()
            if self.isPaused { made.pause() }
            return made
        }
    }

    /// The album once its first picture is there; nil: there is none.
    func begun() async -> TravelBookPlayer? {
        guard let book = await task?.value, await book.hasBegun() else { return nil }
        return book
    }

    /// The film's player gets the album it opens with and the one that closes it.
    func join(_ film: FilmPlayer, titlesTop: Double) {
        if let why = why ?? book?.problem {
            guard why != "off" else { return }
            film.measurement.book = TravelBookMeasurement(problem: why)
        } else if let book {
            film.book = book
            film.farewell = TravelBookFarewellPlayer(book: book, flight: film.flight, titlesTop: titlesTop)
        }
    }

    func close() {
        task?.cancel()
        book?.close()
    }
}

extension TravelBookPlayer {
    /// What the album's country is made of, once the film is worked out.
    func film(_ flight: TripFlight, below: Double, of request: FilmRequest) {
        film(Film(stops: flight.stops.map(\.coordinate), line: flight.albumLine, camera: flight.albumCamera, below: below,
                  photos: flight.stops.indices.map { request.photos.indices.contains($0) ? request.photos[$0].first : nil },
                  title: FilmTitleText.parts(title: request.title, when: request.when).name))
    }
}
