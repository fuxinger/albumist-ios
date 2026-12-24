import Observation
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistEngine

/// „Deine Zeitreise“ on the screen (A195, E30-143): the lights while the library is read, the flight through the years, the landing.
/// It takes what the analysis finds (`JourneyNews`), keeps the show's time and says where everything is now (`moment`); the views in
/// `Views/Journey` only draw that. The rules are in the core (`JourneyFlight`, `JourneyClock`, `JourneyLights`, `JourneyLayout`).
///
/// Its time moves only while it is drawn: a call, the lock or another app leaves it where it was.
@MainActor @Observable
final class TimeJourneyShow: Identifiable {
    enum Occasion: Sendable {
        /// By itself, while the first analysis works („Spielt genau einmal“).
        case firstAnalysis
        /// „Noch einmal ansehen“ in the settings.
        case again
    }

    /// Everything that changes with each picture.
    struct Moment: Equatable {
        /// Since the page appeared: the lights live by it, also while the show is held.
        var seconds = 0.0
        /// Nil while the library is read.
        var clock: JourneyClock?
        /// The photos counted so far, on their way to the real number.
        var counted = 0.0
        /// 0: there, 1: gone („Im Hintergrund“, or no journey).
        var leaving = 0.0

        /// The show's time as the lights need it: before the flight they circle.
        var show: Double { clock?.time ?? -1 }
        var position: Double { clock?.position ?? -1 }
        var opening: Double { clock.map { JourneyFlight.opening(at: $0.time) } ?? 0 }
        var landing: JourneyFlight.Landing { JourneyFlight.landing(at: clock?.landing ?? 0) }
    }

    let occasion: Occasion
    private(set) var moment = Moment()
    private(set) var journey: TimeJourney?
    private(set) var lights = JourneyLights(photos: 0)
    /// How long the reading still takes.
    private(set) var reading = JourneyReading()
    /// „n von N Fotos“: only ever rises; nil until the library's size is known.
    private(set) var looked = 0
    private(set) var total: Int?
    /// Over and gone from the screen.
    private(set) var isOver = false
    /// There is none: too few years, or their photos are only in iCloud.
    var foundNothing: Bool { news?.isOver == true && journey == nil }
    /// „Bewegung reduzieren“, the low power mode and a hot iPhone: the photos blend over in place.
    private(set) var isStill = false
    /// Its dark room fills the screen; false from the landing on, when the start page comes out of it.
    private(set) var isDark = true
    /// With VoiceOver it does not run by itself: the year is set by hand.
    private(set) var speaks = false
    /// iOS warned that memory runs low: no photo shows in its own light any more. The first analysis needs the memory more.
    private(set) var isShortOfMemory = false
    let pictures: JourneyPictures
    /// The front photo answers a tilt of the iPhone (A220).
    let tilt = JourneyTilt()

    /// Where the photo of the first trip's card is on the start page, in the window's measures.
    @ObservationIgnored private(set) var firstCard: CGRect?
    @ObservationIgnored private var shelf: ObjectIdentifier?
    /// The same as the landing began; nil when there was none to land on.
    @ObservationIgnored private(set) var landsOn: CGRect?
    /// Told once: the flight begins, the show is over.
    @ObservationIgnored var onFlight: (() -> Void)?
    @ObservationIgnored var onEnd: (() -> Void)?
    /// What the analysis said last, from any thread; taken with the next picture.
    @ObservationIgnored private let box = LockedBox<JourneyNews?>(nil)
    @ObservationIgnored private var news: JourneyNews?
    @ObservationIgnored private let ticker = PhotoGridTicker()
    @ObservationIgnored private let runsByItself: Bool
    @ObservationIgnored private(set) var layout: JourneyLayout?
    @ObservationIgnored private var isLeaving = false
    /// It goes because the analysis stopped, not because the user wanted to or there is none: it may come with the next run.
    @ObservationIgnored private(set) var wasStopped = false
    /// The photos read, as the analysis said last.
    @ObservationIgnored private var counting = 0.0
    @ObservationIgnored private(set) var pace = JourneyPace()

    @ObservationIgnored private var keepsAwake = false {
        didSet { if keepsAwake != oldValue { UIApplication.shared.isIdleTimerDisabled = keepsAwake } }
    }

    /// The number comes in for so long at least, however quickly the library is read.
    private static let shortestReading = 2.6
    private static let leavingTakes = 0.5

    /// `runsByItself`: false in the tests, which move its time themselves (`step`).
    init(_ occasion: Occasion, pictures: JourneyPictures = JourneyPictures(), runsByItself: Bool = true) {
        (self.occasion, self.pictures, self.runsByItself) = (occasion, pictures, runsByItself)
        MemoryPressure.shared.register("time journey's light", owner: self) { $0.memoryRunsLow() }
    }

    func memoryRunsLow() { isShortOfMemory = true }

    /// The stop whose front photo shows in its own light now (`JourneyClock.shining`); the screen, heat and the low power mode have their
    /// say in `BrightCopy`.
    var shining: Int? { isShortOfMemory ? nil : moment.clock?.shining }

    /// The photo of this stop shows in its own light.
    func shone(_ stop: Int) { pace.shone(stop) }

    // MARK: From the analysis

    /// What the first analysis is asked for (`AnalysisPipeline.run`).
    var request: JourneyRequest {
        let pixels = JourneyPictures.frontPixels, box = box
        return JourneyRequest(isSharp: { photo in await JourneyPictures.isSharp(photo, pixels: pixels) }, onNews: { box.value = $0 })
    }

    /// The numbers of the run as the analysis card has them (`AppModel.tick`): photos read while the library is read, photos looked at after.
    func report(read: Int, of total: Int) {
        guard moment.clock == nil, total > 0 else { return }
        if self.total != total { self.total = total }
        if lights.number != JourneyLights.count(photos: total) { lights = JourneyLights(photos: total) }
        reading.report(read: read, of: total, seconds: moment.seconds)
        counting = max(counting, Double(read))
    }

    func report(looked: Int) { if looked > self.looked { self.looked = looked } }

    // MARK: On the screen

    /// Where the first trip's photo is, as its shelf says; nil: not there any more. A shelf that goes takes only its own word back.
    func firstCard(_ photo: CGRect?, on shelf: ObjectIdentifier) {
        guard photo != nil || shelf == self.shelf else { return }
        (firstCard, self.shelf) = (photo, photo == nil ? nil : shelf)
    }

    /// The page is there, or its room changed.
    func stands(in layout: JourneyLayout) {
        guard layout != self.layout else { return }
        self.layout = layout
        pictures.scale = UITraitCollection.current.displayScale
        run()
    }

    /// Goes on, or stands still while the app is not in front.
    func run(_ runs: Bool = true) {
        guard runs, layout != nil, !isOver else {
            keepsAwake = false
            tilt.pauses()
            return ticker.stop()
        }
        updateCalm()
        guard runsByItself else { return }
        ticker.start { [weak self] seconds in self?.step(seconds) ?? false }
    }

    func updateCalm() {
        let process = ProcessInfo.processInfo
        let still = UIAccessibility.isReduceMotionEnabled || process.isLowPowerModeEnabled
            || process.thermalState == .serious || process.thermalState == .critical || UITestSupport.disablesAnimations
        if still != isStill { isStill = still }
        if speaks != UIAccessibility.isVoiceOverRunning { speaks = UIAccessibility.isVoiceOverRunning }
    }

    /// One picture further; false when it is over.
    @discardableResult
    func step(_ passed: Double) -> Bool {
        let seconds = min(0.1, max(0, passed))
        pace.count(passed, flying: moment.clock != nil)
        takeNews()
        var next = moment
        next.seconds += seconds
        // The number runs after the real one, quickly at first.
        next.counted += (counting - next.counted) * min(1, seconds * 5)
        if counting - next.counted < 0.6 { next.counted = counting }
        if isLeaving {
            next.leaving = min(1, next.leaving + seconds / Self.leavingTakes)
        } else if next.clock != nil {
            next.clock?.advance(by: seconds)
            // With VoiceOver the show stays at the year until the user sets another one.
            if speaks, let clock = next.clock, clock.time >= clock.flight.arrival(at: 0), !clock.isJumping { next.clock?.isHeld = true }
        } else if mayBegin(at: next.seconds) {
            begin(&next)
        }
        if next.clock?.isLanding == true, moment.clock?.isLanding == false {
            // Nothing to land on (the trips are not on the page yet, or it is further down): the show blends over.
            landsOn = isStill ? nil : place(ofCard: firstCard)
            isDark = false
        }
        // Measured when a photo's light is asked for and when it goes: with it the show holds the most.
        if next.clock?.shining != moment.clock?.shining { pace.holds(megabytes: FilmMemory.megabytes()) }
        moment = next
        let mayTilt = !isStill && !isShortOfMemory && !isLeaving && !PhotoLightNow.shared.hot
        tilt.step(seconds, journey, mayTilt ? next.clock : nil, pictures: pictures, pace: pace)
        // Like a video: the iPhone does not lock itself while it plays, nor while the user waits for it; at most three minutes of that.
        keepsAwake = next.clock.map { !$0.isHeld } ?? (next.seconds < 180)
        if let journey, let clock = next.clock {
            pictures.wants(journey, at: clock.flight.nearest(to: clock.position).index)
        }
        guard next.leaving < 1, next.clock?.isOver != true else { finish(); return false }
        return true
    }

    /// The card's photo, if it is wholly on screen above the tab bar. Turned to the side the show stands in the middle of the screen and
    /// blends over.
    private func place(ofCard card: CGRect?) -> CGRect? {
        guard let card, let layout, layout.height > layout.width else { return nil }
        let page = CGRect(x: 0, y: layout.top, width: layout.width, height: layout.height - layout.top - layout.bottom - 60)
        return page.contains(card) ? card : nil
    }

    private func takeNews() {
        guard let new = box.value, new != news else { return }
        news = new
        report(looked: new.looked)
        if let found = new.journey, found != journey {
            journey = found
            pictures.wants(found, at: moment.clock.map { $0.flight.nearest(to: $0.position).index } ?? 0)
        }
        // Too few years or photos: the start page, softly.
        if new.isOver, new.journey == nil, moment.clock == nil { if new.wasStopped { stop() } else { leave() } }
    }

    private func mayBegin(at seconds: Double) -> Bool {
        guard let journey, let first = journey.stops.first?.photos.first else { return false }
        let hasRead = occasion == .again || (seconds >= Self.shortestReading && moment.counted >= counting)
        // Deleted meanwhile, or Photos does not answer with it: the flight begins without it rather than never.
        return hasRead && !pictures.isLoading(first.id)
    }

    private func begin(_ next: inout Moment) {
        guard let journey, let news else { return }
        lights.setYears(photos: news.photosPerYear, stops: journey.stops.map(\.year), now: Calendar.current.component(.year, from: Date()))
        next.clock = JourneyClock(flight: JourneyFlight(years: journey.stops.map(\.year)))
        onFlight?()
        onFlight = nil
    }

    private func finish() {
        guard !isOver else { return }
        isOver = true
        keepsAwake = false
        tilt.end()
        pictures.release()
        onEnd?()
        onEnd = nil
    }

    // MARK: What the user does

    /// „Im Hintergrund“, „Schließen“: from the first second on.
    func leave() {
        guard !isLeaving, moment.clock?.isLanding != true else { return }
        isLeaving = true
        isDark = false
    }

    /// The run ended before the flight could begin. With photos to show it still begins: Albumist was not in front meanwhile.
    func stop() {
        guard !isLeaving, moment.clock == nil, box.value?.journey == nil else { return }
        wasStopped = true
        leave()
    }

    func hold(_ holds: Bool) { moment.clock?.isHeld = holds }
    func swipe(_ direction: Int) { moment.clock?.swipe(direction) }
    func scrub(to year: Double) { moment.clock?.scrub(to: year) }
    func endScrub() { moment.clock?.endScrub() }
    /// VoiceOver's adjustable year.
    func adjust(_ direction: Int) {
        guard let clock = moment.clock else { return }
        moment.clock?.go(to: clock.flight.nearest(to: clock.position).index + direction)
    }

    /// The year in front and its places, as said by VoiceOver.
    var spokenYear: String {
        guard let journey, let clock = moment.clock, !journey.stops.isEmpty else { return "" }
        let stop = journey.stops[clock.flight.nearest(to: clock.position).index]
        return "\(stop.year), \(stop.title(Self.language))"
    }

    /// The app's language, not the albums'.
    static var language: TitleLanguage { Bundle.main.preferredLocalizations.first?.hasPrefix("de") == true ? .german : .english }
}
