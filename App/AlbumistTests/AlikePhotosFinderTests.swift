import Foundation
import Photos
import Testing
import UIKit
import UniformTypeIdentifiers
import Vision
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// E30-117 with Apple's own feature prints: of photos of one motif taken a moment apart, the story and the film keep the best. What is
/// left out when, with numbers for prints, is tested on Linux (`AlikePhotosTests`); the limits were measured on real trips (A180).
/// Off everywhere but the Mac proof (`FilmProofGate`): it puts photos into the simulator's Photos, so that they come back the way the
/// app gets them. The photos are the film proof's (Wikimedia Commons, CC0). The log has numbers only.
@Suite("Almost the same photos with Apple's prints (Mac proof only)", .enabled(if: FilmProofGate.isOn), .serialized)
struct AlikePhotosFinderTests {
    private static let motifs = ["montepulciano", "san-quirico", "siena", "florenz-ponte-vecchio", "kopenhagen", "paris"]
    /// Three tries of each motif: the share of the picture's left and of its upper edge that the hand moved out of it.
    private static let tries = [CGPoint.zero, CGPoint(x: 0.03, y: 0), CGPoint(x: 0, y: 0.05)]

    @Test(.timeLimit(.minutes(5))) @MainActor
    func ofThreeTriesOneStays() async throws {
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        try #require(access == .authorized, "Mode film of mac-proof.yml gives the app photo access before the tests")
        let start = Date(timeIntervalSince1970: 1_757_678_400)
        var items: [DemoLibrary.Item] = []
        for (number, name) in Self.motifs.enumerated() {
            let photo = try #require(FilmProofTests.photo(named: name)), taken = start.addingTimeInterval(Double(number) * 60)
            for (index, one) in Self.tries.enumerated() {
                items.append(DemoLibrary.Item(data: Self.moved(photo, one), type: .jpeg, name: "A180_\(number)_\(index).JPG",
                                              date: taken.addingTimeInterval(Double(index) * 4), location: nil))
            }
        }
        try await DemoLibrary.save(items)
        let saved = Self.saved(from: start, to: start.addingTimeInterval(Double(Self.motifs.count) * 60))
        try #require(saved.map(\.date) == items.map(\.date), "Photos gives back the photos just made, in their order")
        let ids = Self.motifs.indices.map { motif in Self.tries.indices.map { saved[motif * Self.tries.count + $0].id } }
        let looks = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, PhotoPair.Look(taken: $0.date, keywords: [], aspect: 1.5)) })
        // All within one moment of the next motif's too: only the pictures say which are the same.
        let all = ids.flatMap { $0 }
        let photos = TripPhotos(all: all, byPlace: [all], preview: all, film: all, looks: looks)

        // Beside the wait, only for the log: how long the main thread, a queue of its own and Swift's shared pool were held at most (Z537).
        let main = Beat(on: .main), queue = Beat(on: DispatchQueue(label: "a180.beat", qos: .userInitiated)), pool = Beat(on: nil)
        let began = ContinuousClock.now
        let first = await AlikePhotosFinder.inStory(AlbumistID("a180-proof"), places: nil, photos: photos)
        let took = ContinuousClock.now - began
        print("A180_WAIT photos=\(all.count) missing=\(first.missing) ms=\(took / .milliseconds(1)) "
              + "held_ms main=\(main.stop()) queue=\(queue.stop()) pool=\(pool.stop())")
        // The simulator makes a print in half a second and more, an iPhone's Neural Engine in far less. So the story is asked for again until
        // every print is there: what is asked here is what the pictures say, not how fast the Mac is.
        var last = first, asked = 1
        while last.missing > 0, ContinuousClock.now - began < .seconds(120) {
            try await Task.sleep(for: .seconds(2))
            last = await AlikePhotosFinder.inStory(AlbumistID("a180-proof"), places: nil, photos: photos)
            asked += 1
        }
        print("A180_PRINTS asked=\(asked) \(last.line(milliseconds: Int((ContinuousClock.now - began) / .milliseconds(1))))")
        for (name, own) in zip(Self.motifs, ids) {
            print("A180_MOTIF \(name) left_out=\(own.map { last.leftOut.contains($0) ? "1" : "0" }.joined())")
        }
        try await Self.bothDistances(ids)

        // The best of each motif stays, and no motif is taken for another.
        for own in ids { #expect(!first.leftOut.contains(own[0]) && !last.leftOut.contains(own[0])) }
        #expect(last.missing == 0, "Not every print was there after two minutes: that says nothing about the pictures")
        #expect(last.leftOut == Set(ids.flatMap { $0.dropFirst() }))
        // The tap never waits longer, however slow the machine is; half a second for the way there and back.
        withKnownIssue("Z537: the wait took 2.2 and 2.5 s on the Mac, the cause is looked for", isIntermittent: true) {
            #expect(took < AlikePhotosFinder.limit + .milliseconds(500))
        }
    }

    /// For the log: how far apart the app says two photos are and how far Apple's own `distance(to:)`, for the same pairs; and how long
    /// it takes to call Vision off while it looks at a picture.
    @MainActor private static func bothDistances(_ ids: [[AssetID]]) async throws {
        struct Made {
            var name: String, vision: FeaturePrintObservation, own: PhotoPrint
        }
        var made: [Made] = []
        for (name, own) in zip(motifs, ids) {
            for (index, id) in own.enumerated() {
                let asset = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [id.rawValue], options: nil).firstObject)
                let image = try #require(try await ImageLoader.preview(of: asset))
                let vision = try await AlikePhotosFinder.request.perform(on: image.cgImage, orientation: image.orientation)
                let own = try #require(PhotoPrint(vision.data), "\(vision.data.count) bytes")
                made.append(Made(name: "\(name)-\(index)", vision: vision, own: own))
            }
        }
        let lengths = made.map { $0.vision.data.withUnsafeBytes { $0.bindMemory(to: Float.self).reduce(0) { $0 + $1 * $1 }.squareRoot() } }
        print("A180_LENGTH least=\(lengths.min() ?? 0) most=\(lengths.max() ?? 0)")
        for (index, a) in made.enumerated() {
            // Each try against its own motif's others, and the first of each motif against the other motifs' first.
            for (other, b) in made.enumerated().dropFirst(index + 1)
            where index / tries.count == other / tries.count || (index % tries.count == 0 && other % tries.count == 0) {
                print("A180_APART \(a.name) \(b.name) app=\(a.own.distance(to: b.own)) apple=\(try a.vision.distance(to: b.vision))")
            }
        }

        let asset = try #require(PHAsset.fetchAssets(withLocalIdentifiers: [ids[0][0].rawValue], options: nil).firstObject)
        let image = try #require(try await ImageLoader.preview(of: asset))
        let running = (0..<4).map { _ in
            Task.detached { try? await AlikePhotosFinder.request.perform(on: image.cgImage, orientation: image.orientation) }
        }
        try await Task.sleep(for: .milliseconds(100))
        let calling = ContinuousClock.now
        for one in running { one.cancel() }
        let called = ContinuousClock.now - calling
        for one in running { _ = await one.value }
        print("A180_CANCEL ms=\(called / .milliseconds(1)) done_after_ms=\((ContinuousClock.now - calling) / .milliseconds(1))")
    }

    /// The photo as the next try shows it.
    private static func moved(_ photo: UIImage, _ away: CGPoint) -> Data {
        let size = CGSize(width: photo.size.width * (1 - away.x), height: photo.size.height * (1 - away.y))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { _ in
            photo.draw(at: CGPoint(x: -photo.size.width * away.x, y: -photo.size.height * away.y))
        }
    }

    /// The photos made (`DemoLibrary.save`: the one way for photos into the simulator's library, `PhotoChangeSourceTests`), by their dates.
    private static func saved(from start: Date, to end: Date) -> [(id: AssetID, date: Date)] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", start as NSDate, end as NSDate)
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        let found = PHAsset.fetchAssets(with: options)
        return (0..<found.count).map { (AssetID(found.object(at: $0).localIdentifier), found.object(at: $0).creationDate ?? .distantPast) }
    }
}

/// Beats every ten milliseconds on a queue, or on Swift's shared pool, and knows its longest pause.
private final class Beat: Sendable {
    private struct Seen {
        var last = ContinuousClock.now, longest = Duration.zero, stopped = false
    }
    private let seen = LockedBox(Seen())

    init(on queue: DispatchQueue?) {
        if let queue {
            next(on: queue)
        } else {
            Task.detached { [self] in
                while !seen.value.stopped {
                    try? await Task.sleep(for: .milliseconds(10))
                    beat()
                }
            }
        }
    }

    private func next(on queue: DispatchQueue) {
        queue.asyncAfter(deadline: .now() + .milliseconds(10)) { [self] in
            beat()
            if !seen.value.stopped { next(on: queue) }
        }
    }

    private func beat() {
        seen.update {
            let now = ContinuousClock.now
            if !$0.stopped { $0.longest = max($0.longest, now - $0.last) }
            $0.last = now
        }
    }

    /// The longest pause in milliseconds, one still going on too.
    func stop() -> Int {
        beat()
        seen.update { $0.stopped = true }
        return Int(seen.value.longest / .milliseconds(1))
    }
}
