import AVFoundation
import QuartzCore
import AlbumistMap

/// Plays what the film's sound is told picture by picture. Everything happens on a queue of its own: starting Apple's engine and talking to the
/// audio server take a while, and the picture must not wait for that. What comes before it is ready is left out, never caught up on.
final class FilmSoundMachine: @unchecked Sendable {
    /// One picture's orders.
    struct Frame: Sendable {
        var orders: FilmSoundConductor.Orders
        /// The sounds that have a gain in it.
        var cues: [FilmSoundCue]
        /// When it was made (the screen's clock).
        var now: Double
    }

    /// For the diagnostics report.
    struct Counts: Hashable, Sendable {
        var sounds = 0, leftOut = 0, gaps = 0
    }

    enum Word: Sendable {
        /// It plays; what it says is heard this many seconds later.
        case ready(lead: Double)
        case failed(String)
        case counts(Counts)
    }

    private enum State { case idle, playing, paused, over }

    /// The music waits in this many pieces of so many samples: 0.17 s, less than the conductor tells a cut beforehand (`FilmMusic.ahead`).
    private static let pieces = 8, piece = 1_024
    /// A stroke this late is not heard any more.
    private static let latest = 0.12

    private let queue = DispatchQueue(label: "app.albumist.film-sound", qos: .userInteractive)
    private let say: @Sendable (Word) -> Void

    // Only on `queue` from here on.
    private var state = State.idle
    private var board: FilmSoundBoard?
    private var desk = FilmSoundDesk()
    private var tape: FilmMusicTape?
    private var strokes: [FilmSound: [Float]] = [:]
    private var own: [Int: [Float]] = [:]
    /// The sound was off, so what played then is not to be heard again.
    private var startsAnew = false
    private var waiting = 0, gaps = 0, told = 0
    /// Pieces of the music from before it was cut off say nothing any more.
    private var round = 0
    private var fade = 0
    private var changes: (any NSObjectProtocol)?

    init(say: @escaping @Sendable (Word) -> Void) { self.say = say }

    // MARK: What the film says

    func start() {
        queue.async { [self] in
            guard state == .idle else { return }
            state = .playing
            do {
                for sound in FilmSoundFiles.first { strokes[sound] = try FilmSoundFiles.stroke(sound) }
            } catch {
                return fail(error)
            }
            build()
        }
        // The rest takes longer, and is needed later.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let music = Result { try FilmSoundFiles.music() }
            self?.queue.async { [weak self] in self?.take(music) }
            let more = Result { try FilmSoundFiles.later.map { ($0, try FilmSoundFiles.stroke($0)) } }
            self?.queue.async { [weak self] in self?.take(more) }
        }
    }

    func show(_ frame: Frame) {
        queue.async { [self] in
            guard state == .playing, let board, board.engine.isRunning else { return }
            play(frame, on: board)
        }
    }

    /// The film stands still, or its sound was switched off (`forgets`: then the film goes on without it).
    func pause(forgets: Bool) {
        queue.async { [self] in
            if forgets { startsAnew = true }
            guard state == .playing else { return }
            state = .paused
            turn(to: 0, in: 0.08) { [self] in if state == .paused { board?.pause() } }
        }
    }

    func goOn() {
        queue.async { [self] in
            guard state == .paused else { return }
            state = .playing
            guard let board else { return build() }
            do {
                try board.goOn()
                if startsAnew { try forget(board) }
                turn(to: 1, in: 0.12)
            } catch {
                build()
            }
        }
    }

    /// A stop's own recording, already as loud as every file.
    func take(own samples: [Float], stop: Int) {
        queue.async { [self] in if state != .over { own[stop] = samples } }
    }

    /// The film is over or closed. The second time nothing happens.
    func end(in seconds: Double) {
        queue.async { [self] in
            guard state != .over else { return }
            state = .over
            counted()
            if let changes { NotificationCenter.default.removeObserver(changes) }
            changes = nil
            turn(to: 0, in: board?.engine.isRunning == true ? seconds : 0) { [self] in
                board?.stop()
                (board, tape, strokes, own) = (nil, nil, [:], [:])
            }
        }
    }

    // MARK: The engine

    /// A new engine for the output that is there now; what plays begins again with the next picture.
    private func build() {
        board?.stop()
        board = nil
        forgetAll()
        do {
            try AVAudioSession.sharedInstance().setActive(true)
            let made = try FilmSoundBoard()
            listen(to: made.engine)
            try made.run()
            board = made
            turn(to: 1, in: 0.05)
            let session = AVAudioSession.sharedInstance()
            say(.ready(lead: min(max(session.outputLatency + session.ioBufferDuration, 0), 0.35)))
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: any Error) {
        say(.failed((error as? FilmSoundFiles.Trouble)?.message ?? "\((error as NSError).domain) \((error as NSError).code)"))
    }

    /// Headphones, a call: Apple's engine has stopped and wants to be set up again.
    private func listen(to engine: AVAudioEngine) {
        if let changes { NotificationCenter.default.removeObserver(changes) }
        changes = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.outputChanged()
        }
    }

    func outputChanged() {
        queue.async { [self] in
            if state == .playing { return build() }
            guard state == .paused else { return }
            board?.stop()
            board = nil
        }
    }

    private func forget(_ board: FilmSoundBoard) throws {
        for player in 0..<FilmSoundDesk.players { board.end(player) }
        try board.dropMusic()
        forgetAll()
    }

    private func forgetAll() {
        desk.clear()
        tape?.clear()
        startsAnew = false
        waiting = 0
        round += 1
    }

    /// The whole sound comes or goes evenly.
    private func turn(to goal: Float, in seconds: Double, then: (@Sendable () -> Void)? = nil) {
        fade += 1
        let number = fade, from = board?.volume ?? 0, steps = board == nil ? 0 : max(Int(seconds / 0.01), 1)
        guard steps > 0 else {
            then?()
            return
        }
        for step in 1...steps {
            queue.asyncAfter(deadline: .now() + 0.01 * Double(step)) { [self] in
                guard fade == number else { return }
                board?.volume = from + (goal - from) * Float(step) / Float(steps)
                if step == steps { then?() }
            }
        }
    }

    // MARK: One picture

    private func play(_ frame: Frame, on board: FilmSoundBoard) {
        var orders = frame.orders
        let now = CACurrentMediaTime()
        if now - frame.now > Self.latest { orders.starts = [] }
        let commands = desk.commands(for: orders, cues: frame.cues, now: now) { source in
            switch source {
            case .clip(let sound): sound.isBed ? FilmSound.loop : strokes[sound].map { Double($0.count) / FilmSoundFiles.pace }
            case .own(let stop): own[stop].map { Double($0.count) / FilmSoundFiles.pace }
            }
        }
        for command in commands {
            switch command {
            case .begin(let player, let cue, let volume): begin(player, cue, volume, on: board)
            case .volume(let player, let volume): board.set(player, volume: volume)
            case .end(let player): board.end(player)
            }
        }
        playMusic(orders, on: board)
        if desk.sounds != told { counted() }
    }

    private func begin(_ player: Int, _ cue: FilmSoundCue, _ volume: Double, on board: FilmSoundBoard) {
        do {
            switch cue.source {
            case .clip(let sound) where sound.isBed:
                // The same place in the recording is not heard every time.
                let offset = (Double(cue.id) * 7.3).truncatingRemainder(dividingBy: FilmSound.loop)
                try board.begin(player, bed: FilmSoundFiles.bed(sound), from: offset, volume: volume, pan: cue.pan)
            case .clip(let sound):
                if let samples = strokes[sound] { try board.begin(player, once: samples, sides: cue.sides, volume: volume) }
            case .own(let stop):
                if let samples = own[stop] { try board.begin(player, once: samples, sides: (1, 1), volume: volume) }
            }
        } catch {
            fail(error)
        }
    }

    // MARK: Music

    private func playMusic(_ orders: FilmSoundConductor.Orders, on board: FilmSoundBoard) {
        board.set(music: orders.musicGain)
        guard tape != nil else { return }
        if let cut = orders.music, cut.isAtOnce {
            try? board.dropMusic()
            (waiting, round) = (0, round + 1)
            tape?.clear()
            tape?.order(.init(after: 0, at: nil, to: cut.to, fadeOut: 0, fadeIn: cut.fadeIn))
        } else {
            if tape?.position == nil, orders.music?.at != nil || orders.music == nil, let position = orders.musicPosition {
                // Ready only now, or on a new output: it joins in where the music is.
                tape?.order(.init(after: 0, at: nil, to: position, fadeOut: 0, fadeIn: 0.3))
            }
            if let cut = orders.music { tape?.order(cut) }
        }
        tape?.rate = orders.musicRate
        tape?.keep(to: orders.musicPosition, ready: Double(waiting * Self.piece) / FilmSoundFiles.pace)
        feed(board)
    }

    private func feed(_ board: FilmSoundBoard) {
        guard var read = tape, read.position != nil else { return }
        let round = round
        while waiting < Self.pieces {
            let isTaken = board.add(&read, Self.piece) { [weak self] in
                guard let self else { return }
                queue.async { self.usedUp(round) }
            }
            guard isTaken else { break }
            waiting += 1
        }
        tape = read
    }

    private func usedUp(_ round: Int) {
        guard round == self.round, waiting > 0 else { return }
        waiting -= 1
        guard state == .playing, let board else { return }
        if waiting == 0 {
            gaps += 1
            counted()
        }
        feed(board)
    }

    private func take(_ music: Result<FilmMusicTape, any Error>) {
        guard state != .over else { return }
        switch music {
        case .success(let made): tape = made
        case .failure(let error): fail(error)
        }
    }

    private func take(_ more: Result<[(FilmSound, [Float])], any Error>) {
        guard state != .over else { return }
        switch more {
        case .success(let made): strokes.merge(made) { old, _ in old }
        case .failure(let error): fail(error)
        }
    }

    private func counted() {
        told = desk.sounds
        say(.counts(Counts(sounds: desk.sounds, leftOut: desk.leftOut, gaps: gaps)))
    }
}
