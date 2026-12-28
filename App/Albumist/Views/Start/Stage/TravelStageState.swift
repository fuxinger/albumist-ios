import Observation
import SwiftUI
import AlbumistCore
import AlbumistMap

/// The moving seconds: when they began, and the touch that ended them.
struct TravelStageRun: Equatable {
    struct Settling: Equatable {
        var began: Date
        var from: TravelStageShow.Moment
        var length: Double
    }
    var show: TravelStageShow
    var began: Date
    /// The title photo was seen already (Albumist came back on a new day): the show comes in over it, else it is there at once.
    var comesIn = false
    var settling: Settling?

    func moment(at now: Date) -> TravelStageShow.Moment {
        if let settling { return TravelStageShow.settled(from: settling.from, share: now.timeIntervalSince(settling.began) / settling.length) }
        return show.moment(at: now.timeIntervalSince(began))
    }

    /// How much of the show is there.
    func presence(at now: Date) -> Double { comesIn ? min(max(now.timeIntervalSince(began) / 0.5, 0), 1) : 1 }

    var ends: Date { settling.map { $0.began.addingTimeInterval($0.length) } ?? began.addingTimeInterval(show.length) }
}

/// What the start page's stage knows (A204, E30-142): its photos, how far the page is scrolled, and the seconds in which it moves, once a
/// day. Kept by the page, so the photo is there at once when the page comes back; its parts read only what each of them needs.
@MainActor @Observable
final class TravelStageState {
    /// What the photos are made for.
    struct Wanted: Hashable {
        var trip: AlbumistID
        var candidates: [AssetID]
        var hidesPreview: Bool
        var size: TravelStageLoader.Size
    }

    /// The page has a stage: it stands from edge to edge under the clock.
    private(set) var isShown = false
    /// The title photo first, then those of the moving seconds.
    private(set) var photos: [TravelStagePhoto] = []
    /// No sharp photo is on the iPhone: the colours of a small preview, if there was one. Nil while nothing is known yet.
    private(set) var ground: [Color]?
    /// The photo that is seen now: its shade, its signs beside the clock.
    var main = 0
    /// The photo whose own light is there now (`TravelStageLight`).
    var lit: AssetID?
    private(set) var run: TravelStageRun?
    /// Depths of the photos that swing, by their place in `photos`; the others glide flat.
    private(set) var depths: [Int: PhotoDepth] = [:]
    /// The title photo at rest answers a tilt of the iPhone (A220).
    @ObservationIgnored let tilt = TravelStageTilt()

    /// The title photo stands as it was taken: the show is over, and the iPhone is not tilted.
    var isAtRest: Bool { run == nil && !tilt.reader.isAway }

    /// The screen, in points, and the height of the status bar with the bar under it.
    var screen = CGSize.zero
    var bar = TravelStage.bar
    /// What the tab bar takes of the screen from below.
    var foot = 0.0
    private(set) var isAtTop = true
    /// Words and photos pass under the clock.
    private(set) var isMoving = false
    /// The sheet reached the bar: the page has its title and the system's bar.
    private(set) var showsBar = false
    /// The clock and the gear are black on the photo that is seen now, and how strong the veil behind them is.
    var signs = Signs()

    struct Signs: Equatable {
        var isDark = false
        var veil = 0.2
    }

    /// How bright the words' ground may be there.
    func light(of photo: TravelStagePhoto) -> PhotoLight { lit == photo.id ? PhotoLight.most(at: .underWords) : .standard }

    @ObservationIgnored private var made: Wanted?
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var deepening: Task<Void, Never>?

    var title: TravelStagePhoto? { photos.first }
    /// The trip has photos, and none was sharp on this iPhone at the last look.
    var hasOnlyColours: Bool { photos.isEmpty && made == nil && ground != nil }

    /// How wide the screen is, also before the page was laid out for the first time.
    var width: Double { Double(screen.width > 0 ? screen.width : Self.firstWidth) }
    private static let firstWidth = UIApplication.shared.connectedScenes.lazy.compactMap { ($0 as? UIWindowScene)?.screen.bounds.width }.first ?? 402

    /// The whole photo's height on the screen, the stage's, and the same at the largest text sizes.
    var photoHeight: Double { width / TravelBookCover.shape }
    func height(largest: Bool) -> Double {
        TravelStage.height(screen: screen.height > 0 ? Double(screen.height) : 874, photo: photoHeight, largest: largest)
    }

    /// The page shows a big trip, or none any more.
    func shows(_ stage: Bool) {
        guard stage != isShown else { return }
        isShown = stage
        if !stage {
            stop()
            tilt.release()
            (photos, ground, made, main) = ([], nil, nil, 0)
        }
    }

    // MARK: Photos

    /// Finds the photos, asked again a few times while Photos does not answer. Once a day, `moves`, the stage waits a moment for two
    /// more of the trip, so all of them are there when it begins to move and nothing jumps.
    func load(_ wanted: Wanted, moves: Bool) async {
        guard wanted != made else { return }
        forget(all: wanted)
        let candidates = wanted.hidesPreview ? [] : CoverPhoto.candidates(wanted.candidates)
        guard !candidates.isEmpty else { return takes([], ground: [], for: wanted) }
        let waits: [Duration?] = CoverLoader.retryDelays + [nil]
        for wait in waits {
            let answer = await TravelStageLoader.title(candidates, size: wanted.size)
            guard !Task.isCancelled else { return }
            switch answer {
            case .photo(let photo):
                let more = moves ? await others(than: photo, of: wanted) : []
                guard !Task.isCancelled else { return }
                takes([photo] + more, ground: nil, for: wanted)
                if moves { begin(comesIn: false) }
                return
            case .none(let colors):
                takes([], ground: colors, for: wanted)
                // None is sharp on this iPhone now. In iCloud at the first look and here an hour later, the colours stayed until the next launch
                // (finding Z615): asked again whenever the page shows.
                made = nil
                return
            case .silent:
                guard let wait else { return }
                try? await Task.sleep(for: wait)
            }
        }
    }

    /// Albumist came back on a new day with the photo still there: it moves once more. A photo that is just being found is waited for.
    func movesAgain(_ wanted: Wanted) async {
        for _ in 0..<40 where wanted != made { try? await Task.sleep(for: .milliseconds(50)) }
        guard !Task.isCancelled, run == nil, wanted == made, isAtTop, let title else { return }
        let more = await others(than: title, of: wanted)
        guard !Task.isCancelled, run == nil, wanted == made, isAtTop, title == self.title else { return }
        photos = [title] + more
        begin(comesIn: true)
    }

    /// Another trip, or a photo the user took out of it: never the old photo beside the new words.
    private func forget(all wanted: Wanted) {
        guard wanted.hidesPreview || photos.contains(where: { !wanted.candidates.contains($0.id) }) else { return }
        stop()
        photos = []
    }

    private func takes(_ photos: [TravelStagePhoto], ground: [Color]?, for wanted: Wanted) {
        stop()
        (self.photos, self.ground, made, main) = (photos, ground, wanted, 0)
    }

    /// The trip's next photos, as many as are there within a moment: the title photo does not wait longer for them.
    private func others(than photo: TravelStagePhoto, of wanted: Wanted) async -> [TravelStagePhoto] {
        let rest = wanted.candidates.filter { $0 != photo.id && !$0.rawValue.isEmpty }
        let finding = Task { await TravelStageLoader.others(rest, size: wanted.size, count: TravelStageShow.most - 1) }
        let limit = Task {
            try? await Task.sleep(for: .milliseconds(700))
            finding.cancel()
        }
        defer { limit.cancel() }
        return await finding.value
    }

    // MARK: The moving seconds

    private func begin(comesIn: Bool) {
        let run = TravelStageRun(show: TravelStageShow(photos: photos.count), began: .now, comesIn: comesIn)
        self.run = run
        main = run.show.first
        TravelStageDay.moved()
        end(at: run.ends)
        guard FilmSwingMaker.isOn else { return }
        // In the order in which they are seen; the first one is seen at once and glides flat.
        let photos = photos, order = (Array(photos.indices.dropFirst()) + [0]).filter { $0 != run.show.first }, stage = width
        guard !order.isEmpty else { return }
        deepening = Task { [weak self] in
            for index in order {
                let made = await photos[index].depth(width: stage)
                guard !Task.isCancelled else { return }
                self?.deepen(index, made)
                // It stays there afterwards, and answers a tilt.
                if index == 0 { self?.tilt.takes(made, for: photos[0]) }
            }
            await FilmSwingMaker.shared.rest()
        }
    }

    /// Only a photo nobody has seen yet gets its depth: one that is seen would jump.
    private func deepen(_ index: Int, _ made: PhotoDepth.Answer) {
        guard case .depth(let made, _) = made, let run, run.settling == nil else { return }
        let moment = run.moment(at: .now)
        guard moment.under.photo != index, moment.over?.photo != index else { return }
        depths[index] = made
    }

    /// A touch, a scroll or the tap on the button: the title photo comes to rest from wherever the show is.
    func settle(within length: Double = TravelStageShow.settling) {
        tilt.reader.rest()
        guard var next = run, next.settling == nil else { return }
        next.settling = TravelStageRun.Settling(began: .now, from: next.moment(at: .now), length: length)
        run = next
        end(at: next.ends)
    }

    private func end(at date: Date) {
        ending?.cancel()
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(date.timeIntervalSinceNow, 0)))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    /// At once at rest: the page is gone, or Albumist is in the background.
    func stop() {
        ending?.cancel()
        deepening?.cancel()
        guard run != nil else { return }
        (run, depths, main) = (nil, [:], 0)
        // The others were only for these seconds.
        photos = Array(photos.prefix(1))
        Task { await FilmSwingMaker.shared.rest() }
    }

    // MARK: Scrolling

    /// `way`: how far the page went up.
    func scrolled(_ way: Double, largest: Bool) {
        let now = TravelStage.scrolled(way, stage: height(largest: largest), bar: bar)
        if isAtTop != (abs(way) < 1) { isAtTop = abs(way) < 1 }
        if isMoving != now.isMoving { isMoving = now.isMoving }
        if showsBar != now.showsBar { showsBar = now.showsBar }
    }
}

/// The day on which the stage moved last: once a day, not each time the page comes back.
@MainActor
enum TravelStageDay {
    static let key = "start.stageMovedDay"

    private static var today: Int { LocalTime.day(LocalTime.wallClock(.now, in: .current)) }

    /// Something on the start page may move by itself. Never in UI runs and the unit tests' host, whose pictures would show it halfway, and
    /// never where the iPhone saves power or is warm.
    static var isCalm: Bool {
        !UITestSupport.isRunning && !Purchases.hostsUnitTests && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue
    }

    /// The stage may move now.
    static var isDue: Bool { isCalm && TravelStage.moves(last: UserDefaults.standard.object(forKey: key) as? Int, today: today) }

    static func moved() { UserDefaults.standard.set(today, forKey: key) }
}
