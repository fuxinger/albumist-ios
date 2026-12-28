import AVFoundation
import SoundAnalysis
import Testing
@testable import Albumist
@testable import AlbumistMap

/// The trip film's sound with Apple's own audio engine and Sound Analysis (E30-146): the app's files, the engine that plays them, and what tells
/// a voice from the sound of a place. Nothing is played aloud: the engine renders into memory.
@Suite("Trip film: its sound with Apple's engine")
struct FilmSoundAppTests {
    /// Which of these tests takes how long on the Mac: 99 s together in their first run (51497256788), more than the sound itself explains.
    private func timed<Result>(_ name: String, _ work: () throws -> Result) rethrows -> Result {
        let begun = ContinuousClock.now
        defer { print("FILM_SOUND_TIME \(name) \(begun.duration(to: .now))") }
        return try work()
    }

    @Test("Every recording opens as the engine wants it, as long as it was made")
    func files() throws {
        for sound in FilmSound.allCases {
            if sound.isBed {
                let file = try FilmSoundFiles.bed(sound), wanted = (FilmSound.loop + 2 * FilmSound.margin) * FilmSoundFiles.pace
                // Whether the decoder counts the coder's own lead (1,024 or 2,112 samples) or not: any 20 s of it go round.
                #expect(abs(Double(file.length) - wanted) < 2_200, "\(sound.rawValue): \(file.length)")
            } else {
                let samples = try FilmSoundFiles.stroke(sound)
                #expect(samples.count > 5_000 && samples.contains { abs($0) > 0.02 }, "\(sound.rawValue)")
            }
        }
        let tape = try FilmSoundFiles.music()
        #expect(!tape.isEmpty)
    }

    /// `seconds` of what the engine plays, left and right.
    private static func render(_ engine: AVAudioEngine, _ seconds: Double, before: (Int) throws -> Void = { _ in }) throws -> [[Float]] {
        let format = engine.manualRenderingFormat, piece = AVAudioFrameCount(512)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: piece))
        var heard: [[Float]] = [[], []]
        for step in 0..<Int(seconds * format.sampleRate / Double(piece)) {
            try before(step)
            guard try engine.renderOffline(piece, to: buffer) == .success, let data = buffer.floatChannelData else { continue }
            for side in 0..<2 { heard[side].append(contentsOf: UnsafeBufferPointer(start: data[side], count: Int(buffer.frameLength))) }
        }
        return heard
    }

    private static func board() throws -> FilmSoundBoard {
        let engine = AVAudioEngine(), format = try #require(AVAudioFormat(standardFormatWithSampleRate: FilmSoundFiles.pace, channels: 2))
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        return try FilmSoundBoard(engine)
    }

    private static func loudness(_ samples: ArraySlice<Float>) -> Double {
        10 * log10(max(samples.reduce(0) { $0 + Double($1 * $1) } / Double(max(samples.count, 1)), 1e-12))
    }

    @Test("Played together they are as loud as in the draft, the limiter holds the peak, and a bed goes round without a gap")
    func plays() throws {
        let board = try Self.board()
        try board.run()
        board.volume = 1
        try board.begin(0, bed: FilmSoundFiles.bed(.waves), from: 18, volume: 1, pan: 0)
        let bed = try timed("bed played") { try Self.render(board.engine, 5) }
        // Its file at -26 dB, the limiter's gain, the output's peak; loops after 2 s.
        let wanted = FilmSound.level + FilmSoundMix.gain + FilmSoundMix.peak, all = Self.loudness(bed[0][24_000...])
        #expect(abs(all - wanted) < 4, "\(all) dB instead of \(wanted)")
        for from in stride(from: 24_000, to: bed[0].count - 4_800, by: 4_800) {
            #expect(Self.loudness(bed[0][from..<(from + 4_800)]) > all - 20, "a gap after \(Double(from) / 48_000) s")
        }
        let shuts = try FilmSoundFiles.stroke(.coverShuts), highest = Float(pow(10, FilmSoundMix.peak / 20))
        for player in 8..<14 { try board.begin(player, once: shuts, sides: (1.2, 1.2), volume: 1) }
        let loud = try Self.render(board.engine, 1)
        #expect(loud.allSatisfy { $0.allSatisfy { abs($0) <= highest * 1.03 } } && loud[0].contains { abs($0) > highest * 0.5 })
        for player in 0..<14 { board.end(player) }
        _ = try Self.render(board.engine, 0.2)
        #expect(Self.loudness(try Self.render(board.engine, 0.3)[0][...]) < -70)
        board.stop()
    }

    @Test("The music goes on over a cut, and stands with the first quiet bars where they belong")
    func music() throws {
        let board = try Self.board()
        var tape = try timed("music file") { try FilmSoundFiles.music() }
        try board.run()
        (board.volume, tape.rate) = (1, 1)
        board.set(music: 1)
        tape.order(.init(after: 0, at: nil, to: FilmTune.time(FilmTune.entrance), fadeOut: 0, fadeIn: 0))
        tape.order(.init(after: 1.5, at: FilmTune.time(1), to: FilmTune.time(FilmTune.ending), fadeOut: 0.02, fadeIn: 0.005))
        timed("music cut") { for _ in 0..<150 { #expect(board.add(&tape, 1_024) {}) } }
        let heard = try timed("music played") { try Self.render(board.engine, 3)[0] }
        for from in stride(from: 4_800, to: heard.count - 4_800, by: 4_800) { #expect(Self.loudness(heard[from..<(from + 4_800)]) > -45) }
        board.stop()
    }

    @Test("Apple's Sound Analysis knows every name the film listens for: a voice under another name would be played")
    func names() throws {
        let known = Set(try timed("names") { try SNClassifySoundRequest(classifierIdentifier: .version1).knownClassifications })
        let asked = FilmOwnSound.voices.union(FilmOwnSound.music).union(FilmOwnSound.microphoneWind).union(FilmOwnSound.disturbing)
        #expect(asked.subtracting(known).isEmpty, "\(asked.subtracting(known).sorted())")
        // What a mouth does and the film does not know of yet.
        let mouths = ["speech", "voice", "shout", "yell", "scream", "whisper", "laugh", "giggl", "chuckle", "singing", "crying", "rapping",
                      "humming", "babbl", "chatter", "cough", "sneez", "breath", "snor", "gasp", "sigh"]
        let missed = known.filter { name in mouths.contains { name.contains($0) } }.subtracting(asked).subtracting(["singing_bowl"])
        #expect(missed.isEmpty, "\(missed.sorted())")
    }

    @Test("A recording is listened to second by second, without a gap in between")
    func listens() async throws {
        let file = try FilmSoundFiles.bed(.waves), buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 6 * 48_000))
        try file.read(into: buffer, frameCount: 6 * 48_000)
        let data = try #require(buffer.floatChannelData)
        let samples = Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
        let begun = ContinuousClock.now
        let heard = await FilmSoundListener.heard(in: samples).sorted { $0.start < $1.start }
        print("FILM_SOUND_TIME 6 s heard \(begun.duration(to: .now))")
        #expect(heard.count >= 10 && abs((heard.first?.start ?? 1)) < 0.05, "\(heard.map(\.start))")
        for (one, next) in zip(heard, heard.dropFirst()) { #expect(next.start <= one.start + one.seconds + 0.01) }
        let windows = FilmOwnSound.windows(of: samples, pace: 48_000, heard: heard)
        #expect(FilmOwnSound.stretch(in: windows, length: 6, wanted: 5, level: FilmSoundScore.ownLevel) != nil,
                "\(windows.compactMap(FilmOwnSound.refusal))")
    }
}
