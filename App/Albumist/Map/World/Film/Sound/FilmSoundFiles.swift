import AVFoundation
import AlbumistMap

/// The film's recordings in the app (`FilmSound`, `FilmTune`). What sounds once lies in memory, the beds are read while they play.
enum FilmSoundFiles {
    /// Samples a second, in every file and in the whole engine.
    static let pace = 48_000.0

    struct Trouble: Error {
        var message: String
    }

    static func address(_ name: String) -> URL? { Bundle.main.url(forResource: name, withExtension: FilmSound.fileKind) }

    /// The strokes the travel album needs; the film's come later.
    static let first: [FilmSound] = [.hand, .coverOpens, .coverLies, .rustle1, .rustle2, .rustle3, .page1, .page2, .page3, .rumble, .debris, .creak,
                                     .pop1, .pop2, .letter, .whoosh]
    static let later = FilmSound.allCases.filter { !$0.isBed && !first.contains($0) }

    /// A stroke's samples, one channel.
    static func stroke(_ sound: FilmSound) throws -> [Float] {
        guard let url = address(sound.file) else { throw Trouble(message: "no file \(sound.rawValue)") }
        let file = try AVAudioFile(forReading: url)
        guard file.processingFormat.channelCount == 1, file.processingFormat.sampleRate == pace else { throw Trouble(message: "format \(sound.rawValue)") }
        var samples: [Float] = []
        samples.reserveCapacity(Int(file.length))
        try read(file) { piece in
            guard let data = piece.floatChannelData else { return }
            samples.append(contentsOf: UnsafeBufferPointer(start: data[0], count: Int(piece.frameLength)))
        }
        return samples
    }

    /// A bed's file, open for the player that reads it.
    static func bed(_ sound: FilmSound) throws -> AVAudioFile {
        guard let url = address(sound.file) else { throw Trouble(message: "no file \(sound.rawValue)") }
        let file = try AVAudioFile(forReading: url)
        guard file.processingFormat.channelCount == 2, file.processingFormat.sampleRate == pace,
              Double(file.length) >= (FilmSound.loop + FilmSound.margin) * pace else { throw Trouble(message: "format \(sound.rawValue)") }
        return file
    }

    /// The whole music as whole numbers (15 MB): it is cut anywhere, at once.
    static func music() throws -> FilmMusicTape {
        guard let url = address(FilmTune.file) else { throw Trouble(message: "no file music") }
        let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
        guard file.processingFormat.channelCount == 2, file.processingFormat.sampleRate == pace else { throw Trouble(message: "format music") }
        var samples: [Int16] = []
        samples.reserveCapacity(Int(file.length) * 2)
        try read(file) { piece in
            guard let data = piece.int16ChannelData else { return }
            samples.append(contentsOf: UnsafeBufferPointer(start: data[0], count: Int(piece.frameLength) * 2))
        }
        return FilmMusicTape(samples: samples, pace: pace)
    }

    private static func read(_ file: AVAudioFile, _ take: (AVAudioPCMBuffer) -> Void) throws {
        guard let piece = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 32_768) else { throw Trouble(message: "no buffer") }
        while file.framePosition < file.length {
            try file.read(into: piece)
            guard piece.frameLength > 0 else { return }
            take(piece)
        }
    }
}
