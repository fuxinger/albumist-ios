import AVFoundation
import Metal
import UIKit
import AlbumistMap

/// A photo of the album that moves by itself (A185): the pictures of its video or Live Photo, without its sound. No player: whoever shows the
/// album asks for the picture of a moment (`picture(at:)`), so pausing, skipping and a slow iPhone need nothing of their own, and the
/// user's music goes on. A few pictures are kept ready, the rest is read while they are shown.
@MainActor
final class TravelBookClip {
    /// The size it is shown in; the middle part of the film's pictures of that shape (`TravelBookPrinter.fill`).
    struct Size: Sendable {
        var width, height: Int
    }

    private struct Picture: @unchecked Sendable {
        let at: Double
        let texture: any MTLTexture
    }

    private var ready: [Picture] = []
    private var shown: Picture?
    private var wanted = 0.0
    private var task: Task<Void, Never>?

    nonisolated static let rate = 30.0
    /// So many pictures wait to be shown at most.
    private static let most = 14
    /// Asked for at once: every new asking reads the film again from its last whole picture on.
    nonisolated private static let batch = 10

    init(seconds: Double, size: Size, press: TravelBookPress, load: @escaping @MainActor () async -> PhotoMotion.Found?) {
        task = Task { [weak self] in
            guard let found = await load() else { return }
            if !Task.isCancelled {
                await Self.read(found, seconds: seconds, size: size, press: press) { [weak self] picture in await self?.take(picture) ?? false }
            }
            PhotoMotion.done(found)
        }
    }

    /// There is enough to begin with.
    var isReady: Bool { ready.count >= 4 }

    /// The picture `time` seconds after it began; its last one stays.
    func picture(at time: Double) -> (any MTLTexture)? {
        wanted = max(wanted, time)
        while let next = ready.first, next.at <= time || shown == nil { shown = ready.removeFirst() }
        return shown?.texture
    }

    func stop() {
        task?.cancel()
        (task, ready, shown) = (nil, [], nil)
    }

    /// Takes a picture that was read, once there is room for it; false: no more.
    private func take(_ picture: Picture) async -> Bool {
        while ready.count >= Self.most, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(15)) }
        guard !Task.isCancelled else { return false }
        if picture.at >= wanted || ready.isEmpty { ready.append(picture) }
        return true
    }

    @concurrent
    nonisolated private static func read(_ found: PhotoMotion.Found, seconds: Double, size: Size, press: TravelBookPress,
                                         _ take: @Sendable (Picture) async -> Bool) async {
        guard let long = try? await found.film.load(.duration).seconds, long.isFinite, long > 0.4 else { return }
        // A Live Photo ends as the iPhone is lowered; a video often begins with finding the picture.
        let from = found.isLivePhoto ? 0.1 : min(long * 0.1, 1), lasts = min(seconds, long - from - (found.isLivePhoto ? 0.25 : 0))
        let count = Int(lasts * rate)
        guard count > 8 else { return }
        let reader = AVAssetImageGenerator(asset: found.film)
        reader.appliesPreferredTrackTransform = true
        reader.dynamicRangePolicy = .forceSDR
        // Large enough for the part that is shown, whatever the film's shape.
        let side = Double(max(size.width, size.height)) * 1.4
        reader.maximumSize = CGSize(width: side, height: side)
        (reader.requestedTimeToleranceBefore, reader.requestedTimeToleranceAfter) = (CMTime(value: 1, timescale: 60), CMTime(value: 1, timescale: 60))
        var next = 0
        while next < count, !Task.isCancelled {
            let numbers = next..<min(next + batch, count)
            let times = numbers.map { CMTime(seconds: from + Double($0) / rate, preferredTimescale: 600) }
            for await result in reader.images(for: times) {
                guard case .success(let asked, let image, _) = result, !Task.isCancelled else { continue }
                let drawn = try? press.drawn(size.width, size.height) { context in
                    TravelBookPrinter.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height), with: image, context)
                }
                if let drawn, await !take(Picture(at: asked.seconds - from, texture: drawn)) { return }
            }
            next = numbers.upperBound
        }
    }
}
