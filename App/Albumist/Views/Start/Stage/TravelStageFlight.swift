import Observation
import os
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The way from the start page's stage into the trip's film and back (A204): what the page's parts do meanwhile. At rest the page is as
/// `StartSections` draws it; the stage and the page's sheet only read these values, each in a small modifier of its own, for they change
/// with every picture of the way.
///
/// The album is made ready behind the photo while the page rests (`prepare`), and given back when memory is short, the page is gone or the app
/// leaves the screen. The way itself is `TravelBookStage`.
@MainActor @Observable
final class TravelStageFlight {
    /// The words, the button and their shade on the photo: 1 as they stand, 0 gone.
    var words: Double { stage?.words ?? 1 }
    /// How far the page's sheet is down: 0 as it lies, 1 wholly under the screen's lower edge.
    var sheet: Double { stage?.sheet ?? 0 }
    /// The tab bar, the gear and the veil under the clock are away.
    var hidesBars: Bool { stage?.hidesBars ?? false }
    /// From the moment the film's screen lies over the page until the page lies there again: nothing else on it answers, and no moment comes over
    /// it. While the film still loads (`isPressed`) the page can be used.
    var isBusy: Bool { stage != nil }
    /// The button was tapped and the film is not there yet.
    private(set) var isPressed = false
    /// ... for so long that the page says "Der Film lädt noch …".
    private(set) var isLoading = false
    /// The film that begins on the page or has begun there.
    private(set) var stage: TravelBookStage?

    /// The page tells it: the title photo stands as it was taken (the show is over, or settled after a touch or the tap).
    @ObservationIgnored var isAtRest = true
    /// The page brings itself to its top, and returns once it stands there.
    @ObservationIgnored var toTop: (@MainActor () async -> Void)?

    /// What stands on the stage; the album is made ready for it (`Wanted`).
    private(set) var photo: TravelStagePhoto?
    private(set) var trip: AlbumistID?
    private(set) var screen = CGSize.zero
    /// The album's place on the page.
    @ObservationIgnored fileprivate let slot = TravelBookCanvasHost()
    /// Puts the film's screen over the page or takes it away (nil), with or without the system's motion. The page's modifier gives it.
    @ObservationIgnored fileprivate var present: (@MainActor (FilmRequest?, _ isAnimated: Bool) -> Void)?
    /// What the person has set against a motion (Reduce Motion, the largest type).
    @ObservationIgnored fileprivate var setting: String?
    @ObservationIgnored private var ready: Ready?

    /// An album behind the photo, made ready before anyone taps.
    private struct Ready {
        let photo: TravelStagePhoto
        let trip: AlbumistID
        let version: TravelBookScore.Version
        /// The analysis its photos come from: none of a photo that is gone since.
        let map: ObjectIdentifier
        let book: TravelBookPlayer
        var megabytes: Int?
    }

    static let saysLoadingAfter = Duration.milliseconds(600)
    /// The photo has come to rest by then, whatever it was doing.
    static let longestRest = 0.8
    /// The album is ready by then, or the film begins as from everywhere else.
    static let longestWait = 6.0

    /// The stage's title photo was made, changed, or went away (nil): the album is made ready behind it. `screen`: in points.
    func stands(_ photo: TravelStagePhoto?, trip: AlbumistID?, screen: CGSize) {
        if self.photo != photo { self.photo = photo }
        if self.trip != trip { self.trip = trip }
        if self.screen != screen { self.screen = screen }
    }

    /// What stands in the way of a motion just now.
    private var obstacle: String? {
        if let setting { return setting }
        return screen.width < screen.height ? TravelBookPlayer.obstacle : "landscape"
    }

    /// The album is wanted behind the photo: to fly, or without motion to lie there for a moment with the photo on it.
    private var isUseful: Bool { obstacle.map { $0 == "Reduce Motion" } ?? true }

    // MARK: The album behind the photo

    /// Makes the album ready for what stands on the stage. Nothing of it is seen.
    func prepare(_ model: AppModel) async {
        guard stage == nil, let photo, let trip, screen.width > 0, screen.height > 0, isUseful else { return release() }
        let version: TravelBookScore.Version = TravelBookSeen.contains(trip) ? .short : .long
        let map = model.travel.map
        if let ready, ready.photo == photo, ready.trip == trip, ready.version == version, ready.map == map.map(ObjectIdentifier.init), !ready.book.isOver {
            return
        }
        release()
        guard let map, let told = map.trip(trip), map.film(told).kind == .film else { return }
        await map.leaveOutAlike(told)
        guard let source = map.book(told), var asked = await source.request(), !Task.isCancelled, stage == nil, ready == nil else { return }
        asked.cover = photo.picture
        let before = os_proc_available_memory()
        let book = TravelBookPlayer(asked, version: version, stage: .init(width: Double(screen.width), height: Double(screen.height)))
        // On the page from the start: there it knows how sharp the screen is.
        slot.take(book.canvas)
        ready = Ready(photo: photo, trip: trip, version: version, map: ObjectIdentifier(map), book: book)
        await book.prepare()
        guard ready?.book === book else { return book.close() }
        if Task.isCancelled || book.isOver { return stage == nil ? release() : () }
        if before > 0 { ready?.megabytes = max(Int(before) - Int(os_proc_available_memory()), 0) / 1_048_576 }
    }

    /// Nothing of the album stays in memory: short of it, the page is gone, or the app left the screen.
    func release() {
        guard stage == nil, let ready else { return }
        self.ready = nil
        ready.book.close()
        slot.empty()
    }

    // MARK: "Film abspielen"

    /// "Film abspielen" on the stage: through the gate of the free films (`FilmStarter`), then on the way. Nothing moves before the gate has
    /// said yes; the page can be used until then.
    func play(_ trip: AlbumistID, model: AppModel, purchases: Purchases) {
        guard stage == nil, !isPressed, !model.travel.films.starting else { return }
        isPressed = true
        let tapped = CACurrentMediaTime()
        let says = Task {
            try? await Task.sleep(for: Self.saysLoadingAfter)
            if !Task.isCancelled, isPressed { isLoading = true }
        }
        var admitted: FilmRequest?
        func answered() {
            Task {
                if let admitted { await begin(admitted, model, tapped: tapped) }
                says.cancel()
                (isPressed, isLoading) = (false, false)
            }
        }
        model.travel.films.start({ await model.travel.film(trip, in: model) }, purchases: purchases, answered: answered, play: { admitted = $0 })
    }

    /// The film may play: from the photo, where nothing is in the way; else as from everywhere, or softly faded in.
    private func begin(_ request: FilmRequest, _ model: AppModel, tapped: Double) async {
        guard let present else { return }
        guard slot.window != nil, let photo, trip == request.tripID else {
            // Another trip stands there by now, or the page is gone: today's way in.
            WorldMapDiagnostics.store(stage: TravelStageMeasurement(problem: "photo"))
            if slot.window != nil { present(request, true) }
            return
        }
        var measured = TravelStageMeasurement(problem: request.book == nil ? "off" : obstacle), book: TravelBookPlayer?
        if measured.problem == nil {
            (book, measured) = await album(photo, request, model, tapped: tapped)
            await toTop?()
            let since = CACurrentMediaTime()
            while !isAtRest, CACurrentMediaTime() - since < Self.longestRest { try? await Task.sleep(for: .milliseconds(16)) }
            if book != nil, !isAtRest || !slot.fillsScreen || self.photo != photo { (book, measured.problem) = (nil, "place") }
            // Closed while the page came to rest (little memory, the app not in front, a new map): there is none (Z614).
            if book?.isOver == true { (book, measured.problem) = (nil, "over") }
        }
        // Never waited for: without motion it lies there only if it was ready.
        let still = book == nil && isUseful && measured.problem == obstacle && ready?.photo == photo && ready?.book.preparedIn != nil ? ready?.book : nil
        // Something else came over the page meanwhile, or it is left: no film out of nowhere.
        guard let window = slot.window, window.rootViewController?.presentedViewController == nil else { return }
        measured.waited = isLoading
        let made = TravelBookStage(photo: photo.id, cover: photo.picture, size: .init(width: Double(screen.width), height: Double(screen.height)),
                                   slot: slot, book: book, still: still, tapped: tapped, measurement: measured)
        made.stillStands = { [weak self] in self?.photo == photo }
        if book == nil, still == nil { release() }
        (ready, stage) = (nil, made)
        var request = request
        request.stage = made
        present(request, false)
        // The film's screen did not come: the page stays as it is.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard self?.stage === made, !made.isOpen else { return }
            present(nil, false)
            self?.ended()
        }
    }

    /// The album behind the photo; made now if it was not ready. nil with the reason, for the diagnostics report.
    private func album(_ photo: TravelStagePhoto, _ request: FilmRequest, _ model: AppModel, tapped: Double) async
        -> (TravelBookPlayer?, TravelStageMeasurement) {
        var measured = TravelStageMeasurement()
        // After a new analysis the one that is ready is none (`prepare` makes it anew).
        let isOld = ready.map { $0.map != model.travel.map.map(ObjectIdentifier.init) } ?? false
        if isOld { release() }
        if ready?.book.preparedIn == nil {
            // The page's own `prepare` may be on it already: then this one returns at once.
            var isAsked = false
            let making = Task {
                await prepare(model)
                isAsked = true
            }
            while CACurrentMediaTime() - tapped < Self.longestWait, ready?.book.isOver != true, ready?.book.preparedIn == nil, ready != nil || !isAsked {
                try? await Task.sleep(for: .milliseconds(30))
            }
            if ready?.book.preparedIn == nil { making.cancel() }
        } else {
            measured.prepared = ready?.book.preparedIn
        }
        guard let ready, ready.photo == photo, ready.trip == request.tripID, !ready.book.isOver, ready.book.preparedIn != nil else {
            measured.problem = ready?.book.problem ?? "album"
            return (nil, measured)
        }
        measured.megabytes = ready.megabytes
        return (ready.book, measured)
    }

    /// The film's screen is gone, whatever took it away: the page is whole and answers again.
    fileprivate func ended() {
        guard let stage else { return }
        stage.gone()
        self.stage = nil
    }
}

/// The album's canvas on the page, over the stage's photo and under the words and the sheet; as large as the screen, from its upper edge.
struct TravelStageSlotView: View {
    let flight: TravelStageFlight

    var body: some View { TravelBookSlotView(host: flight.slot) }
}

/// The photo that grows back out of the film's closing row, over the slot and under the words and the sheet; as large as the screen.
struct TravelStageGrowthView: View {
    let flight: TravelStageFlight

    var body: some View { TravelBookGrowingView(stage: flight.stage) }
}

extension View {
    /// The trip's film over the start page: from the stage without a cut, from everywhere else as before.
    func travelStageFilm(_ flight: TravelStageFlight, film: Binding<FilmRequest?>, again: @escaping (AlbumistID) -> FilmRequest?) -> some View {
        modifier(TravelStageFilm(flight: flight, film: film, again: again))
    }
}

/// The film's screen, and when the album behind the photo is made and given back.
private struct TravelStageFilm: ViewModifier {
    let flight: TravelStageFlight
    @Binding var film: FilmRequest?
    let again: (AlbumistID) -> FilmRequest?
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    @State private var isOnPage = false

    /// The album is made anew when one of these changes, and given back while it is not wanted.
    private struct Wanted: Equatable {
        var photo: TravelStagePhoto?
        var trip: AlbumistID?
        var screen: CGSize
        var map: ObjectIdentifier?
        var isWanted: Bool
    }

    private var wanted: Wanted {
        let isLocked = purchases.filmBadge(flight.trip.flatMap { model.travel.freeFilm($0) }).isLocked
        return Wanted(photo: flight.photo, trip: flight.trip, screen: flight.screen, map: model.travel.map.map(ObjectIdentifier.init),
                      isWanted: isOnPage && scenePhase == .active && flight.stage == nil && film == nil && !isLocked && !typeSize.isAccessibilitySize)
    }

    private var setting: String? {
        if reduceMotion { return "Reduce Motion" }
        return typeSize.isAccessibilitySize ? "large type" : nil
    }

    func body(content: Content) -> some View {
        content
            .onAppear {
                isOnPage = true
                flight.present = { request, isAnimated in show(request, isAnimated) }
            }
            .onChange(of: setting, initial: true) { flight.setting = setting }
            .onDisappear {
                isOnPage = false
                flight.release()
            }
            .task(id: wanted) {
                guard wanted.isWanted else { return flight.release() }
                // Not while the page still comes, and not for a photo that goes again at once.
                try? await Task.sleep(for: .milliseconds(700))
                guard !Task.isCancelled else { return }
                await flight.prepare(model)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in flight.release() }
            .onChange(of: film == nil) { _, isGone in if isGone { flight.ended() } }
            .fullScreenCover(item: $film, onDismiss: { flight.ended() }, content: { request in
                StartFilm(request: request, again: again, onClose: { show(nil, request.stage == nil) })
                    .modifier(TravelStageBackground(isClear: request.stage != nil))
            })
    }

    /// From the stage the film's screen comes and goes without the system's motion: what is seen of it is the way's (`TravelBookStage`).
    private func show(_ request: FilmRequest?, _ isAnimated: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = !isAnimated
        withTransaction(transaction) { film = request }
    }
}

/// Under a film from the stage the page stays: it is seen through the film's screen on the way back.
private struct TravelStageBackground: ViewModifier {
    let isClear: Bool

    func body(content: Content) -> some View {
        if isClear { content.presentationBackground(.clear) } else { content }
    }
}
