import CoreLocation
import Foundation
import Photos
import Testing
@testable import Albumist

/// A263 (29.12.2026), Mac proof only (`FilmProofGate`, mode film gives photo access): whether iOS 27 still hands out the
/// "moments" of the photo library with Apple's own place names (`localizedLocationNames` is not deprecated, the type `.moment`
/// is since iOS 13). They would give town names without the net and without Apple's limit. Public squares and the simulator's
/// own sample photos only. Prints only, changes nothing in the app.
@Suite("A263: place names the photo library knows itself (Mac proof only)", .enabled(if: FilmProofGate.isOn))
struct PhotoMomentProbe {
    static let squares: [(name: String, north: Double, east: Double, date: String)] = [
        ("Marienplatz", 48.1374, 11.5755, "2024:06:01 12:00:00"),
        ("PiazzaSignoria", 43.7696, 11.2558, "2024:07:03 12:00:00"),
        ("Hallgrimskirkja", 64.1417, -21.9266, "2024:08:05 12:00:00"),
        ("OperaSydney", -33.8568, 151.2153, "2024:09:07 12:00:00")
    ]

    @Test(.timeLimit(.minutes(8)))
    func whatTheLibraryCallsThem() async throws {
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        print("A263_MOMENT_START access=\(access.rawValue) photos=\(PHAsset.fetchAssets(with: nil).count)")
        try #require(access == .authorized)
        Self.say("before")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("a263m-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var ids: [String: String] = [:]
        for square in Self.squares {
            let file = folder.appendingPathComponent("\(square.name).jpg")
            guard PhotoHeightProbe.write(.init(name: square.name), to: file, north: square.north, east: square.east, date: square.date),
                  let id = try await PhotoZoneProbe.put(file, kind: .photo, one: PhotoZoneProbe.Case(name: square.name)) else {
                print("A263_MOMENT put \(square.name) failed")
                continue
            }
            ids[square.name] = id
        }
        for round in 1...12 {
            try await Task.sleep(for: .seconds(20))
            var named = 0
            for (name, id) in ids.sorted(by: { $0.key < $1.key }) {
                guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { continue }
                let around = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .moment, options: nil)
                if let moment = around.firstObject {
                    if moment.localizedTitle != nil || !moment.localizedLocationNames.isEmpty { named += 1 }
                    if round == 1 || round == 12 || named > 0 { print("A263_MOMENT \(round * 20)s \(name) \(Self.line(moment))") }
                } else if round == 1 || round == 12 {
                    print("A263_MOMENT \(round * 20)s \(name) no moment")
                }
            }
            if named == ids.count { break }
        }
        Self.say("after")
    }

    static func say(_ when: String) {
        let begun = Date()
        let all = PHAssetCollection.fetchAssetCollections(with: .moment, subtype: .any, options: nil)
        print("A263_MOMENT \(when) moments=\(all.count) seconds=\(Date().timeIntervalSince(begun))")
        all.enumerateObjects { moment, index, stop in
            print("A263_MOMENT \(when) \(index) \(line(moment))")
            if index >= 20 { stop.pointee = true }
        }
    }

    static func line(_ moment: PHAssetCollection) -> String {
        "title=\(moment.localizedTitle ?? "nil") names=\(moment.localizedLocationNames) assets=\(moment.estimatedAssetCount) "
            + "place=\(moment.approximateLocation.map { "\($0.coordinate.latitude),\($0.coordinate.longitude)" } ?? "nil")"
    }
}
