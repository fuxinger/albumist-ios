import Foundation
import Photos
import Testing
import UIKit
import UniformTypeIdentifiers
import Vision
import AlbumistCore
import AlbumistMap
@testable import Albumist

/// The tap on a trip's film or story waits a second at most for Apple's feature prints (Z537), and every photo gets its print in the end.
/// What is left out when is tested on Linux (`AlikePhotosTests`), what the prints tell of a picture on the Mac itself
/// (`PhotoPrintVisionTests`): here every picture gets the same print, whatever it shows (Z543).
/// Off everywhere but the Mac proof (`FilmProofGate`): it puts photos into the simulator's Photos, so that they come back the way the
/// app gets them. The photos are the film proof's (Wikimedia Commons, CC0). The log has numbers only.
@Suite("The tap waits a second at most for almost the same photos (Mac proof only)", .enabled(if: FilmProofGate.isOn), .serialized)
struct AlikePhotosFinderTests {
    private static let motifs = ["montepulciano", "san-quirico", "siena", "florenz-ponte-vecchio", "kopenhagen", "paris"]
    /// Three tries of each motif: the share of the picture's left and of its upper edge that the hand moved out of it.
    private static let tries = [CGPoint.zero, CGPoint(x: 0.03, y: 0), CGPoint(x: 0, y: 0.05)]

    @Test(.timeLimit(.minutes(5))) @MainActor
    func theTapWaitsASecondAtMost() async throws {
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
        let looks = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, PhotoPair.Look(taken: $0.date, keywords: [], aspect: 1.5)) })
        let all = saved.map(\.id)
        let photos = TripPhotos(all: all, byPlace: [all], preview: all, film: all, looks: looks)

        // Beside the first wait, only for the log: how long each thing the app needs was held at most while Vision loads for the first
        // time (`back`: a task of the main actor goes on after waiting), and how long the report's line takes to be written then.
        let main = Beat(.queue(.main)), queue = Beat(.queue(DispatchQueue(label: "a180.beat", qos: .userInitiated)))
        let pool = Beat(.pool(.userInitiated)), low = Beat(.pool(.medium)), back = Beat(.mainActor)
        for part in [0.3, 0.9] {
            DispatchQueue(label: "a180.store").asyncAfter(deadline: .now() + part) {
                let asked = ContinuousClock.now
                WorldMapDiagnostics.store(alike: AlikePhotos.Found(), milliseconds: 0)
                print("A180_STORE at=\(part) ms=\((ContinuousClock.now - asked) / .milliseconds(1))")
            }
        }
        var waits: [Duration] = [], last = AlikePhotos.Found()
        let began = ContinuousClock.now
        // The simulator makes a print in half a second and more, an iPhone's Neural Engine in far less: asked again until each is there.
        repeat {
            let asked = ContinuousClock.now
            last = await AlikePhotosFinder.inStory(AlbumistID("a180-proof"), places: nil, photos: photos)
            waits.append(ContinuousClock.now - asked)
            if waits.count == 1 {
                // A second more: what Vision still does then would hold up the film's start.
                try await Task.sleep(for: .seconds(1))
                print("A180_HELD main=\(main.stop()) queue=\(queue.stop()) pool=\(pool.stop()) low=\(low.stop()) back=\(back.stop()) "
                    + "priority=\(Task.currentPriority)")
            }
            print("A180_WAIT \(last.line(milliseconds: Int(waits[waits.count - 1] / .milliseconds(1))))")
            if !last.isWhole { try await Task.sleep(for: .seconds(2)) }
        } while !last.isWhole && ContinuousClock.now - began < .seconds(120)

        #expect(last.isWhole && last.asked == all.count, "Not every photo had its print after two minutes")
        // However slow the machine is; the rest is for the way there and back.
        #expect(waits.allSatisfy { $0 < AlikePhotosFinder.limit + .milliseconds(300) }, "\(waits)")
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

/// Beats every ten milliseconds on a queue, on Swift's shared pool or in a task of the main actor, and knows its longest pause.
private final class Beat: Sendable {
    enum Place {
        case queue(DispatchQueue), pool(TaskPriority), mainActor
    }
    private struct Seen {
        var last = ContinuousClock.now, longest = Duration.zero, stopped = false
    }
    private let seen = LockedBox(Seen())

    init(_ place: Place) {
        switch place {
        case .queue(let queue): next(on: queue)
        case .pool(let priority): Task.detached(priority: priority) { [self] in await beatOn() }
        case .mainActor:
            Task { @MainActor [self] in
                while !seen.value.stopped {
                    await withCheckedContinuation { back in DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(10)) { back.resume() } }
                    beat()
                }
            }
        }
    }

    private func beatOn() async {
        while !seen.value.stopped {
            try? await Task.sleep(for: .milliseconds(10))
            beat()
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
