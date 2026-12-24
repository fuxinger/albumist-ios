import AudioToolbox
import AVFoundation
import AlbumistMap

/// The film's sound as Apple's audio engine plays it: twenty players for the sounds and one for the music, all into one limiter that holds the
/// highest peak (`FilmSoundMix`). Used on one queue only (`FilmSoundMachine`); the app's tests let it render into memory.
final class FilmSoundBoard {
    let engine: AVAudioEngine
    private let format: AVAudioFormat
    private let players = (0..<FilmSoundDesk.players).map { _ in AVAudioPlayerNode() }
    private let music = AVAudioPlayerNode()
    private let together = AVAudioMixerNode()
    private let limiter: AVAudioUnitEffect
    /// Players that have played: only those have something to clear away.
    private var used: Set<Int> = []

    /// Output is there and has channels; asked first, because Apple's engine ends the app where it has none.
    static func hasOutput(_ engine: AVAudioEngine) -> Bool {
        if !engine.isInManualRenderingMode {
            let session = AVAudioSession.sharedInstance()
            guard session.sampleRate > 0, session.outputNumberOfChannels > 0 else { return false }
        }
        let out = engine.outputNode.outputFormat(forBus: 0)
        return out.sampleRate > 0 && out.channelCount > 0
    }

    init(_ engine: AVAudioEngine = AVAudioEngine()) throws {
        guard Self.hasOutput(engine) else { throw FilmSoundFiles.Trouble(message: "no output") }
        guard let format = AVAudioFormat(standardFormatWithSampleRate: FilmSoundFiles.pace, channels: 2) else {
            throw FilmSoundFiles.Trouble(message: "no format")
        }
        (self.engine, self.format) = (engine, format)
        limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
            componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
        for node in players + [music] { engine.attach(node) }
        engine.attach(together)
        engine.attach(limiter)
        for node in players + [music] { try connect(node, together) }
        try connect(together, limiter)
        try connect(limiter, engine.mainMixerNode)
        AudioUnitSetParameter(limiter.audioUnit, AudioUnitParameterID(kLimiterParam_PreGain), kAudioUnitScope_Global, 0, Float(FilmSoundMix.gain), 0)
        engine.mainMixerNode.outputVolume = 0
    }

    private func connect(_ node: AVAudioNode, _ next: AVAudioNode) throws {
        if #available(iOS 27, *) {
            try engine.connectNode(node, to: next, format: format)
        } else {
            engine.connect(node, to: next, format: format)
        }
    }

    /// How loud everything is together (0 ... 1).
    var volume: Float = 0 {
        didSet { engine.mainMixerNode.outputVolume = volume * Float(pow(10, FilmSoundMix.peak / 20)) }
    }

    /// The engine runs and the music's player with it.
    func run() throws {
        engine.prepare()
        try engine.start()
        try play(music)
    }

    private func play(_ node: AVAudioPlayerNode) throws {
        if #available(iOS 27, *) {
            try node.playAudio()
        } else if engine.isRunning {
            node.play()
        }
    }

    // MARK: Sounds

    /// A bed goes round and round: any `FilmSound.loop` seconds of its file follow on themselves without a seam. Long enough for every place, also
    /// while the film waits for its map.
    func begin(_ player: Int, bed file: AVAudioFile, from offset: Double, volume: Double, pan: Double) throws {
        let node = cleared(player), pace = FilmSoundFiles.pace
        let first = AVAudioFramePosition((FilmSound.margin * pace).rounded()), loop = AVAudioFramePosition((FilmSound.loop * pace).rounded())
        let skipped = AVAudioFramePosition((offset * pace).rounded()) % loop
        schedule(node, file, first + skipped, loop - skipped)
        for _ in 0..<8 { schedule(node, file, first, loop) }
        (node.volume, node.pan) = (Float(volume), Float(pan))
        try play(node)
    }

    private func schedule(_ node: AVAudioPlayerNode, _ file: AVAudioFile, _ start: AVAudioFramePosition, _ count: AVAudioFramePosition) {
        guard count > 0 else { return }
        node.scheduleSegment(file, startingFrame: start, frameCount: AVAudioFrameCount(count), at: nil, completionCallbackType: .dataConsumed,
                             completionHandler: nil)
    }

    /// One recording once, so loud on either side.
    func begin(_ player: Int, once samples: [Float], sides: (left: Double, right: Double), volume: Double) throws {
        guard let buffer = empty(samples.count), let data = buffer.floatChannelData else { return }
        let node = cleared(player), left = data[0], right = data[1], one = Float(sides.left), other = Float(sides.right)
        for index in samples.indices {
            left[index] = samples[index] * one
            right[index] = samples[index] * other
        }
        node.scheduleBuffer(buffer, completionCallbackType: .dataConsumed, completionHandler: nil)
        (node.volume, node.pan) = (Float(volume), 0)
        try play(node)
    }

    func set(_ player: Int, volume: Double) { players[player].volume = Float(volume) }

    func end(_ player: Int) {
        players[player].volume = 0
        _ = cleared(player)
    }

    private func cleared(_ player: Int) -> AVAudioPlayerNode {
        if !used.insert(player).inserted { players[player].stop() }
        return players[player]
    }

    // MARK: Music

    func set(music volume: Double) { music.volume = Float(volume * FilmSoundMix.music) }

    /// The next piece of the music, after those that wait already; `done` comes on a thread of the engine's once it is used up.
    func add(_ tape: inout FilmMusicTape, _ count: Int, done: @escaping @Sendable () -> Void) -> Bool {
        guard let buffer = empty(count), let data = buffer.floatChannelData else { return false }
        let left = data[0], right = data[1]
        tape.read(count) { index, one, other in
            left[index] = one
            right[index] = other
        }
        music.scheduleBuffer(buffer, completionCallbackType: .dataConsumed) { _ in done() }
        return true
    }

    /// What waits of the music is not heard any more.
    func dropMusic() throws {
        music.stop()
        try play(music)
    }

    private func empty(_ count: Int) -> AVAudioPCMBuffer? {
        guard count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)
        return buffer
    }

    // MARK: Whole

    func pause() { engine.pause() }

    /// Goes on where it was paused.
    func goOn() throws {
        if !engine.isRunning { try engine.start() }
    }

    func stop() {
        for node in players + [music] { node.stop() }
        engine.stop()
    }
}
