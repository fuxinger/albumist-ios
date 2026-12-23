import Foundation
import Photos
import Testing
import UIKit
import UniformTypeIdentifiers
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

        let began = ContinuousClock.now
        let first = await AlikePhotosFinder.inStory(AlbumistID("a180-proof"), places: nil, photos: photos)
        let took = ContinuousClock.now - began, again = ContinuousClock.now
        let second = await AlikePhotosFinder.inStory(AlbumistID("a180-proof"), places: nil, photos: photos)
        print("A180_PRINTS photos=\(all.count) missing=\(first.missing) left_out=\(first.leftOut.count) ms=\(took / .milliseconds(1)) "
              + "again_missing=\(second.missing) again_left_out=\(second.leftOut.count) again_ms=\((ContinuousClock.now - again) / .milliseconds(1))")
        for (name, own) in zip(Self.motifs, ids) {
            print("A180_MOTIF \(name) left_out=\(own.map { second.leftOut.contains($0) ? "1" : "0" }.joined())")
        }

        // The tap never waits longer, however slow the machine is; half a second for the way there and back.
        #expect(took < AlikePhotosFinder.limit + .milliseconds(500))
        // The best of each motif stays, and no motif is taken for another.
        for own in ids { #expect(!first.leftOut.contains(own[0]) && !second.leftOut.contains(own[0])) }
        try #require(second.missing == 0, "The prints were not there in time: a slow simulator says nothing about the pictures")
        #expect(second.leftOut == Set(ids.flatMap { $0.dropFirst() }))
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
