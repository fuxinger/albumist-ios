import AVFoundation
import os
import Photos
import SoundAnalysis
import AlbumistCore
import AlbumistMap

/// Finds the sound of a place in the user's own videos and Live Photos from there (`FilmOwnSound`): on the iPhone only, with Apple's Sound
/// Analysis, one recording after the other. Nothing is loaded from iCloud, written down or kept; a stretch with a voice in it is never played.
enum FilmSoundListener {
    /// What one stop's recordings gave.
    struct Answer: Sendable {
        /// The stretch the film may play, as loud as every file of the app's; nil: none.
        var samples: [Float]?
        var listened = 0
        var refused: [FilmOwnSound.Refusal: Int] = [:]
    }

    private static let pace = FilmSoundFiles.pace
    /// The analysis hears one second at a time, every half second.
    private static let window = 1.0, overlap = 0.5
    private static let queue = DispatchQueue(label: "app.albumist.film-listening", qos: .utility)

    /// Why the iPhone should not listen now; nil: it may.
    static var obstacle: String? {
        let process = ProcessInfo.processInfo, isHot = process.thermalState == .serious || process.thermalState == .critical
        // 0: the system does not say (the simulator).
        let left = os_proc_available_memory()
        guard !FilmOwnSound.mayListen(lowPower: process.isLowPowerModeEnabled, isHot: isHot, freeBytes: left == 0 ? nil : Int64(left)) else { return nil }
        return process.isLowPowerModeEnabled ? "low power" : isHot ? "warm" : "memory"
    }

    /// The best stretch of `wanted` seconds from a stop.
    static func listen(to stop: FilmSoundTrip.Stop, at place: GeoCoordinate, wanted: Double) async -> Answer {
        var answer = Answer()
        for id in FilmOwnSound.order(await known(stop.recordings), at: place, taken: stop.scene.taken, shown: stop.shown) {
            guard !Task.isCancelled, let found = await PhotoMotion.load(id) else { continue }
            let samples = await samples(of: found)
            PhotoMotion.done(found)
            guard !Task.isCancelled, Double(samples.count) >= FilmOwnSound.shortest * pace else { continue }
            answer.listened += 1
            let windows = FilmOwnSound.windows(of: samples, pace: pace, heard: await heard(in: samples))
            for reason in windows.compactMap(FilmOwnSound.refusal) { answer.refused[reason, default: 0] += 1 }
            guard let stretch = FilmOwnSound.stretch(in: windows, length: Double(samples.count) / pace, wanted: wanted,
                                                     level: FilmSoundScore.ownLevel) else { continue }
            answer.samples = cut(stretch, from: samples)
            return answer
        }
        return answer
    }

    /// How long each recording is and whether it plays as fast as it was: only the photo library knows.
    @MainActor
    private static func known(_ recordings: [FilmOwnSound.Candidate]) async -> [FilmOwnSound.Candidate] {
        var known: [FilmOwnSound.Candidate] = []
        for var one in recordings where !Task.isCancelled {
            guard case .found(let asset) = await ThumbnailCache.shared.assetLookup(for: one.id) else { continue }
            let value = asset.value
            one.isLivePhoto = value.mediaSubtypes.contains(.photoLive)
            guard one.isLivePhoto || value.mediaType == .video else { continue }
            if !one.isLivePhoto { one.seconds = value.duration }
            one.isRetimed = value.mediaSubtypes.contains(.videoHighFrameRate) || value.mediaSubtypes.contains(.videoTimelapse)
            known.append(one)
        }
        return known
    }

    /// The first seconds of a recording's sound, one channel; empty: it has none.
    @concurrent
    nonisolated private static func samples(of found: PhotoMotion.Found) async -> [Float] {
        guard let track = try? await found.film.loadTracks(withMediaType: .audio).first, let reader = try? AVAssetReader(asset: found.film) else { return [] }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: pace, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false
        ])
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: FilmOwnSound.mostListened, preferredTimescale: 600))
        guard reader.startReading() else { return [] }
        var samples: [Float] = []
        while !Task.isCancelled, let next = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(next) else { continue }
            var piece = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size)
            let status = piece.withUnsafeMutableBytes { bytes in
                bytes.baseAddress.map { CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: bytes.count, destination: $0) } ?? 0
            }
            guard status == 0 else { return [] }
            samples += piece
        }
        reader.cancelReading()
        return samples
    }

    /// What Apple's Sound Analysis hears in each window; the app's tests ask it too.
    static func heard(in samples: [Float]) async -> [FilmOwnSound.Heard] {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: (try? analysed(samples)) ?? []) }
        }
    }

    private static func analysed(_ samples: [Float]) throws -> [FilmOwnSound.Heard] {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: pace, channels: 1) else { return [] }
        let analyzer = SNAudioStreamAnalyzer(format: format), request = try SNClassifySoundRequest(classifierIdentifier: .version1), ear = Ear()
        request.windowDuration = CMTime(seconds: window, preferredTimescale: CMTimeScale(pace))
        request.overlapFactor = overlap
        try analyzer.add(request, withObserver: ear)
        let piece = 16_384
        for from in stride(from: 0, to: samples.count, by: piece) {
            let count = min(piece, samples.count - from)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                  let data = buffer.floatChannelData?[0] else { return [] }
            buffer.frameLength = AVAudioFrameCount(count)
            for index in 0..<count { data[index] = samples[from + index] }
            analyzer.analyze(buffer, atAudioFramePosition: AVAudioFramePosition(from))
        }
        analyzer.completeAnalysis()
        // A window nobody has heard is never played, so an analysis that does not come to its end costs nothing but this moment.
        _ = ear.done.wait(timeout: .now() + 3)
        analyzer.removeAllRequests()
        return ear.heard
    }

    private static func cut(_ stretch: FilmOwnSound.Stretch, from samples: [Float]) -> [Float] {
        let from = min(max(Int(stretch.start * pace), 0), samples.count), to = min(from + Int(stretch.seconds * pace), samples.count)
        // The film turns it down to its level again like every other file.
        let gain = Float(pow(10, (stretch.gain + FilmSound.level - FilmSoundScore.ownLevel) / 20))
        return samples[from..<to].map { min(max($0 * gain, -1), 1) }
    }

    /// Collects what the analysis says, on whatever thread it says it.
    private final class Ear: NSObject, SNResultsObserving {
        let done = DispatchSemaphore(value: 0)
        private let found = OSAllocatedUnfairLock(initialState: [FilmOwnSound.Heard]())
        var heard: [FilmOwnSound.Heard] { found.withLock { $0 } }

        func request(_ request: any SNRequest, didProduce result: any SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            // What it is hardly sure of at all is not kept.
            let labels = Dictionary(result.classifications.filter { $0.confidence >= 0.05 }.map { ($0.identifier, $0.confidence) }, uniquingKeysWith: max)
            let one = FilmOwnSound.Heard(start: result.timeRange.start.seconds, seconds: result.timeRange.duration.seconds, labels: labels)
            found.withLock { $0.append(one) }
        }

        func request(_ request: any SNRequest, didFailWithError error: any Error) { done.signal() }
        func requestDidComplete(_ request: any SNRequest) { done.signal() }
    }
}
