import AVFoundation
import Observation
import QuartzCore
import AlbumistMap

/// Whether trip films have sound: one switch, in the film and in the settings.
enum FilmSoundSwitch {
    static let key = "film.sound"
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// What the sound needs to know of a trip, worked out away from the main thread once its film starts.
struct FilmSoundSource: Sendable {
    let trip: @Sendable () async -> FilmSoundTrip

    /// A trip nobody took: only its places are known (`FilmRequest.ownSample`).
    init(trip: FilmSoundTrip) { self.trip = { trip } }

    init(journey: FilmJourney, stops: [TripFlight.Stop], photos: TripPhotos) { trip = { await Self.told(journey, stops, photos) } }

    @concurrent
    nonisolated private static func told(_ journey: FilmJourney, _ stops: [TripFlight.Stop], _ photos: TripPhotos) async -> FilmSoundTrip {
        FilmSoundTrip(journey: journey, stops: stops, photos: photos)
    }
}

/// The trip film's sound (E30-146): looks at the album's and the film's own clocks with every picture and has played what belongs to it
/// (`FilmSoundConductor`, `FilmSoundMachine`). It changes nothing of the film; without it the film plays as before, only silent.
///
/// It is silent with the silent switch, mixes with what the user listens to (`LiveAudio`), and asks for the film to stand still when a call comes
/// or the headphones are pulled out (`FilmSoundRules`).
@MainActor @Observable
final class FilmSoundPlayer {
    private(set) var isOn = FilmSoundSwitch.isOn
    /// The film has a sound to switch on or off.
    private(set) var isThere = false
    @ObservationIgnored private(set) var measurement = FilmSoundMeasurement()

    @ObservationIgnored private var machine: FilmSoundMachine?
    @ObservationIgnored private var conductor: FilmSoundConductor?
    @ObservationIgnored private weak var album: TravelBookBeginning?
    @ObservationIgnored private weak var film: FilmPlayer?
    @ObservationIgnored private var trip: FilmSoundTrip?
    @ObservationIgnored private var places = 0
    @ObservationIgnored private var hasListened = false
    /// The stops whose recordings were listened to.
    @ObservationIgnored private var heard: Set<Int> = []
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var standStill: (@MainActor () -> Void)?
    @ObservationIgnored private var began = 0.0
    /// How much later than the picture a sound is heard (`FilmSoundMachine.Word.ready`).
    @ObservationIgnored private var lead = 0.0
    /// The clocks as last seen, and since when they stand.
    @ObservationIgnored private var seen = (album: -1.0, film: -1.0, since: 0.0)
    @ObservationIgnored private var stands = false
    /// The user's own music plays: the film's band is silent, and comes and goes evenly.
    @ObservationIgnored private var othersPlay = false
    @ObservationIgnored private var band = 1.0
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var isOver = false

    /// The clocks stand this long before the film counts as waiting for its map.
    private static let waits = 0.1

    // MARK: Beginning and end

    /// The film is on the screen. `standStill`: pauses it.
    func begin(_ request: FilmRequest, album: TravelBookBeginning, standStill: @escaping @MainActor () -> Void) {
        guard !isThere, !isOver, let source = request.sound else { return }
        #if DEBUG
        // The Mac proof plays its films slower than they are.
        guard FilmPlayer.proofSpeed == 1 else { return }
        #endif
        (isThere, self.album, self.standStill, began) = (true, album, standStill, CACurrentMediaTime())
        (places, measurement.isOn) = (request.stops.count, isOn)
        tasks.append(Task { [weak self] in
            let trip = await source.trip()
            self?.trip = trip
        })
        observe()
        if isOn { startMachine() }
        let link = CADisplayLink(target: FilmSoundTick(player: self), selector: #selector(FilmSoundTick.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// The film is worked out; until then the album plays alone.
    func join(_ film: FilmPlayer) {
        guard isThere, !isOver else { return }
        self.film = film
        film.sound = self
    }

    /// The film closes or plays once more: the sound fades with it. The second time nothing happens.
    func end(in seconds: Double = 0.35) {
        guard isThere, !isOver else { return }
        isOver = true
        link?.invalidate()
        link = nil
        for task in tasks { task.cancel() }
        tasks = []
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        machine?.end(in: seconds)
        (machine, standStill) = (nil, nil)
    }

    func toggle() {
        isOn.toggle()
        FilmSoundSwitch.isOn = isOn
        measurement.isOn = isOn
        guard isThere, !isOver else { return }
        if isOn { askForOthers() }
        listenOnce()
        if !isOn {
            machine?.pause(forgets: true)
        } else if machine == nil {
            startMachine()
        } else if !stands {
            machine?.goOn()
        }
    }

    /// The app's sound first mixes with the user's (`LiveAudio`): before that nothing may play, or their music would stop.
    private func startMachine() {
        let made = FilmSoundMachine { [weak self] word in Task { @MainActor in self?.hear(word) } }
        machine = made
        LiveAudio.prepare()
        tasks.append(Task { [weak self] in
            await LiveAudio.settled()
            guard let self, !isOver, !Task.isCancelled else { return }
            guard LiveAudio.isReady else {
                // Nothing to go on with: "Ton an" begins anew (finding Z624).
                (machine, measurement.problem) = (nil, "session")
                return
            }
            made.start()
            if stands || !isOn { made.pause(forgets: true) }
        })
    }

    private func hear(_ word: FilmSoundMachine.Word) {
        switch word {
        case .ready(let lead):
            self.lead = lead
            measurement.problem = nil
            if measurement.ready == nil { measurement.ready = CACurrentMediaTime() - began }
        case .failed(let problem):
            measurement.problem = problem
        case .counts(let counts):
            (measurement.sounds, measurement.leftOut, measurement.gaps) = (counts.sounds, counts.leftOut, counts.gaps)
        }
    }

    // MARK: Every picture

    fileprivate func tick(_ now: Double) {
        guard !isOver else { return }
        let book = album?.book.flatMap { $0.isShown && $0.problem == nil ? $0 : nil }
        makeConductor(book)
        guard conductor != nil else { return }
        join()
        let isStill = book.map { !$0.isOver && !$0.clock.isRunning } ?? false || film.map { !$0.isRunning && !$0.isFinished } ?? false
        if isStill != stands { stand(isStill) }
        guard !isStill else { return }
        let step = min(max(now - last, 0), 0.1)
        last = now
        band = othersPlay ? max(band - step / 0.5, 0) : min(band + step / 0.5, 1)
        guard var orders = conductor?.advance(moment(book, now: now)) else { return }
        orders.musicGain *= band
        measurement.cuts = conductor?.music.cuts ?? 0
        if isOn, let score = conductor?.score {
            machine?.show(.init(orders: orders, cues: orders.gains.keys.sorted().compactMap(score.cue), now: now))
        }
        if film?.isFinished == true, conductor?.music.isOver == true { end(in: 1) }
    }

    private func moment(_ book: TravelBookPlayer?, now: Double) -> FilmSoundConductor.Moment {
        let open = book.flatMap { $0.isOver ? nil : $0 }, time = film?.playback.time ?? 0
        if open.map(\.clock.time) ?? -1 != seen.album || time != seen.film { seen = (open?.clock.time ?? -1, time, now) }
        let isFinished = film?.isFinished ?? false
        return FilmSoundConductor.Moment(now: now, album: open?.clock.time, film: time, isWaiting: !isFinished && now - seen.since > Self.waits,
                                         // An album that broke off before its time counts as skipped.
                                         isSkipped: book.map { $0.clock.skipped != nil || ($0.isOver && !$0.clock.isAtCut) } ?? false,
                                         isHurried: film?.playback.timeline.isHurried ?? false, isFinished: isFinished).ahead(by: lead)
    }

    /// With the album it begins at once, else with the film.
    private func makeConductor(_ book: TravelBookPlayer?) {
        guard conductor == nil else { return }
        if let book, !book.isOver {
            let told = book.request, title = FilmTitleText.parts(title: told.trip.title, when: told.when).name
            let pages = FilmSoundTrip.scenes(of: book.pages, trips: [told.trip] + told.others)
            conductor = FilmSoundConductor(FilmSoundScore(album: .init(score: book.clock.score, pages: pages, prints: places,
                                                                       letters: title.filter { !$0.isWhitespace }.count)))
        } else if film != nil, trip != nil {
            conductor = FilmSoundConductor(FilmSoundScore(album: nil))
        }
    }

    /// The film's own sounds, once both the film and what is known of its places are there; then its places are listened to.
    private func join() {
        guard let film, let trip, conductor?.score.hasFilm == false else { return }
        let photos = film.pictures.ids
        conductor?.join(film.flight, stops: trip.stops.enumerated().map { index, stop in
            .init(scene: stop.scene, photos: photos.indices.contains(index) ? photos[index].count : stop.shown.count)
        })
        measurement.stops = trip.stops.count
        measurement.withRecordings = trip.stops.count { !$0.recordings.isEmpty }
        listenOnce()
    }

    private func stand(_ isStill: Bool) {
        stands = isStill
        if isStill {
            conductor?.pause()
            machine?.pause(forgets: false)
        } else if isOn {
            askForOthers()
            machine?.goOn()
        }
    }

    // MARK: The places' own sound

    private func listenOnce() {
        guard isOn, !hasListened, let trip, let flight = film?.flight, conductor?.score.hasFilm == true else { return }
        hasListened = true
        tasks.append(Task { [weak self] in await self?.listen(trip, flight) })
    }

    private func listen(_ trip: FilmSoundTrip, _ flight: TripFlight) async {
        for (index, stop) in trip.stops.enumerated() where !stop.recordings.isEmpty && flight.stops.indices.contains(index) {
            guard !Task.isCancelled, !isOver else { return }
            // "Ton aus": the rest once it is on again.
            guard isOn else {
                hasListened = false
                return
            }
            guard heard.insert(index).inserted else { continue }
            if let obstacle = FilmSoundListener.obstacle {
                measurement.deaf = obstacle
                return
            }
            guard let window = conductor?.score.window(ofStop: index), (film?.playback.time ?? 0) < window.lowerBound else { continue }
            let since = CACurrentMediaTime(), wanted = min(window.upperBound - window.lowerBound, FilmOwnSound.mostListened)
            let answer = await FilmSoundListener.listen(to: stop, at: flight.stops[index].landing, wanted: wanted)
            measurement.listening += CACurrentMediaTime() - since
            measurement.listened += answer.listened
            for (reason, count) in answer.refused { measurement.refused[reason.rawValue, default: 0] += count }
            guard let samples = answer.samples, !Task.isCancelled, !isOver else { continue }
            machine?.take(own: samples, stop: index)
            if conductor?.hear(own: Double(samples.count) / FilmSoundFiles.pace, atStop: index) == true {
                measurement.own += 1
            } else {
                measurement.late += 1
            }
        }
    }

    // MARK: Everything around it

    /// Whether other music plays now. iOS tells of it only an app that is in front: paused, a song begun in Music, and back, the film's band
    /// played over it; or it stayed silent for good beside music that had ended meanwhile (finding Z623).
    private func askForOthers() {
        happened(.otherMusic(plays: AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint))
        if othersPlay { band = 0 }
    }

    private func observe() {
        let session = AVAudioSession.sharedInstance()
        askForOthers()
        func on(_ name: Notification.Name, _ read: @escaping @Sendable (Notification) -> FilmSoundRules.Event?) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: .main) { [weak self] note in
                guard let event = read(note) else { return }
                MainActor.assumeIsolated { self?.happened(event) }
            })
        }
        on(AVAudioSession.interruptionNotification) { note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
            return type == .began ? .interrupted : nil
        }
        on(AVAudioSession.routeChangeNotification) { note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
            return reason == .oldDeviceUnavailable ? .headphonesUnplugged : nil
        }
        on(AVAudioSession.silenceSecondaryAudioHintNotification) { note in
            let type = note.userInfo?[AVAudioSessionSilenceSecondaryAudioHintTypeKey] as? UInt
            return type.map { .otherMusic(plays: $0 == AVAudioSession.SilenceSecondaryAudioHintType.begin.rawValue) }
        }
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil,
                                                                queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.machine?.outputChanged() }
        })
    }

    private func happened(_ event: FilmSoundRules.Event) {
        switch FilmSoundRules.reaction(to: event, isOn: isOn) {
        case .pauseFilm:
            measurement.interruptions += 1
            standStill?()
            // Over, the film does not stand still any more: its last chord went on from the iPhone's own speaker (finding Z624).
            if film?.isFinished == true { end(in: 0.1) }
        case .musicOff: (othersPlay, measurement.besideOwnMusic) = (true, true)
        case .musicOn: othersPlay = false
        case .nothing: break
        }
    }
}

/// The frame clock must not keep the player.
@MainActor private final class FilmSoundTick: NSObject {
    weak var player: FilmSoundPlayer?

    init(player: FilmSoundPlayer) {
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
