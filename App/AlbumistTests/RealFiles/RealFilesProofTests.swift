import CoreLocation
import Foundation
import Photos
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// A140: real files with a free licence go through Photos and the app, in the Mac proof only.
///
/// The short proof of new test data on the Mac (CLAUDE.md „Immer“ 8, with its minutes): each file of `RealFile.list` is
/// loaded from its source and checked against its SHA-256 (`RealFileLoader`), put into the simulator's Photos the way an
/// app imports a file (Photos reads time and place from the file itself), read back the way Albumist reads every photo
/// (`PhotoKitLibrary.snapshot`, `MediaTypeClassifier`, `VisionAnalyzer`), and at the end one analysis run of the app goes
/// over the whole library. The log has numbers and yes or no only: no picture, no name of a file.
/// Hard is only what the approach needs: the checksums, and that a JPEG photo with time and place in its EXIF comes
/// back from Photos with both (the place where the file says). Everything else is what the proof is there to measure.
/// Off everywhere but the Mac proof (`FilmProofGate`); its mode film is the one that gives the app photo access before
/// the tests start.
@Suite("A140: real files through Photos and the app (Mac proof only)", .enabled(if: FilmProofGate.isOn))
struct RealFilesProofTests {
    /// A file that came through: where it is in Photos and what the file itself says.
    struct Imported: Sendable {
        let index: Int
        let file: RealFile
        let id: String
        let facts: RealFileFacts
    }

    @Test(.timeLimit(.minutes(25)))
    func realFilesComeThroughPhotosAndTheApp() async throws {
        let started = Date()
        let access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        print("A140_START files=\(RealFile.list.count) access=\(access.rawValue) mb=\(FilmMemory.megabytes() ?? -1)")
        try #require(access == .authorized, "Mode film of mac-proof.yml gives the app photo access before the tests")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("a140-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let loader = RealFileLoader()
        var imported: [Imported] = []
        var loaded = 0
        for (index, file) in RealFile.list.enumerated() {
            guard let local = await loader.load(file, index: index, into: folder) else { continue }
            loaded += 1
            let facts = RealFileFacts.read(local)
            if let id = await Self.put(local, file: file, index: index) {
                imported.append(Imported(index: index, file: file, id: id, facts: facts))
            }
            try? FileManager.default.removeItem(at: local)
        }
        #expect(loaded * 2 >= RealFile.list.count, "Fewer than half of the files could be loaded: the proof says nothing")
        for item in imported {
            await Self.readBack(item)
        }
        try await Self.analysisRun(over: Set(imported.map { AssetID($0.id) }), folder: folder)
        print("A140_SUMMARY files=\(RealFile.list.count) loaded=\(loaded) imported=\(imported.count) "
              + "seconds=\(Self.seconds(since: started)) mb=\(FilmMemory.megabytes() ?? -1)")
    }

    /// Into Photos as an app imports a file: only the file, no time or place given, so Photos reads both from it.
    static func put(_ local: URL, file: RealFile, index: Int) async -> String? {
        let made = LockedBox<String?>(nil)
        let started = Date()
        let name = "A140_\(index).\(file.ending)"
        let type: PHAssetResourceType = file.kind == .video ? .video : .photo
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                options.originalFilename = name
                request.addResource(with: type, fileURL: local, options: options)
                made.value = request.placeholderForCreatedAsset?.localIdentifier
            }
            print("A140_IMPORT i=\(index) kind=\(file.kind.rawValue) ok=\(made.value != nil) seconds=\(seconds(since: started))")
            return made.value
        } catch {
            let failure = error as NSError
            print("A140_IMPORT i=\(index) kind=\(file.kind.rawValue) ok=false error=\(failure.domain)/\(failure.code) "
                  + "seconds=\(seconds(since: started))")
            return nil
        }
    }

    /// Reads the photo back as Albumist reads every photo and compares it with what the file itself says.
    static func readBack(_ item: Imported) async {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject else {
            print("A140_READ i=\(item.index) found=false")
            Issue.record("File \(item.index) went into Photos but is not found again")
            return
        }
        let snapshot = PhotoKitLibrary.snapshot(asset, withResources: true)
        let categories = MediaTypeClassifier().categories(for: snapshot).map(\.rawValue).sorted().joined(separator: ",")
        let compared = RealFileComparison(facts: item.facts, snapshot: snapshot)
        print("A140_READ i=\(item.index) kind=\(item.file.kind.rawValue) asset=\(snapshot.kind) "
              + "size=\(snapshot.pixelWidth)x\(snapshot.pixelHeight) file_size=\(item.facts.size) "
              + "type=\(snapshot.uniformTypeIdentifier ?? "-") duration=\(Int(snapshot.duration)) categories=\(categories) \(compared.line)")
        if item.file.kind == .photo, item.facts.hasTimeAndPlace {
            compared.expectBoth(index: item.index)
        }
        await look(at: snapshot, item: item)
    }

    /// Albumist's own look at the picture, as in the analysis: labels, how good a photo it is, whether it is a document.
    static func look(at snapshot: AssetSnapshot, item: Imported) async {
        let started = Date()
        do {
            let result = try await VisionAnalyzer().analyzeContent(snapshot, request: ContentAnalysisRequest())
            let top = result.labels.max { $0.confidence < $1.confidence }?.identifier ?? "-"
            let aesthetics = result.aestheticsScore.map { String(format: "%.2f", $0) } ?? "-"
            print("A140_LOOK i=\(item.index) kind=\(item.file.kind.rawValue) labels=\(result.labels.count) top=\(top) "
                  + "aesthetics=\(aesthetics) utility=\(result.isUtility.map { "\($0)" } ?? "-") "
                  + "check_failed=\(result.utilityCheckFailed == true) seconds=\(seconds(since: started)) mb=\(FilmMemory.megabytes() ?? -1)")
        } catch {
            print("A140_LOOK i=\(item.index) kind=\(item.file.kind.rawValue) error=\(type(of: error)) seconds=\(seconds(since: started))")
        }
        guard item.file.kind == .document else { return }
        let reading = Date()
        do {
            let text = try await VisionAnalyzer().recognizeText(snapshot, allowNetwork: false)
            print("A140_TEXT i=\(item.index) characters=\(text.text.count) seconds=\(seconds(since: reading))")
        } catch {
            print("A140_TEXT i=\(item.index) error=\(type(of: error)) seconds=\(seconds(since: reading))")
        }
    }

    /// One analysis run of the app over the simulator's whole library: the real files among the photos already there.
    static func analysisRun(over real: Set<AssetID>, folder: URL) async throws {
        let started = Date()
        let store = try AlbumistStore(url: folder.appendingPathComponent("albumist.sqlite"))
        let pipeline = AnalysisPipeline(store: store, reader: PhotoKitLibrary(), analyzer: VisionAnalyzer(), geocoder: nil, map: nil,
                                        conditions: FakeConditions(), settings: OrganizationSettings())
        let report = try await pipeline.run(scope: .all)
        print("A140_RUN seconds=\(seconds(since: started)) read=\(report.newOrChanged) looked=\(report.contentAnalyzed) "
              + "set_aside=\(report.setAside) paused=\(report.pausedBecause.map { "\($0)" } ?? "-") mb=\(FilmMemory.megabytes() ?? -1)")
        #expect(report.pausedBecause == nil, "The analysis run over the real files stopped early")
        let proposals = try await pipeline.latestProposals()?.proposals ?? []
        for proposal in proposals {
            print("A140_PROPOSAL kind=\(proposal.kind) photos=\(proposal.assetIDs.count) real=\(proposal.assetIDs.intersection(real).count)")
        }
    }

    static func seconds(since start: Date) -> String {
        String(format: "%.1f", Date().timeIntervalSince(start))
    }
}

/// Time and place as the file says them, against what Photos gives Albumist.
struct RealFileComparison {
    /// Photos' time minus the file's time; `nil` when one of them has none.
    let secondsOff: Double?
    /// Metres between the file's place and Photos' place; `nil` when one of them has none.
    let metersOff: Double?
    let line: String

    init(facts: RealFileFacts, snapshot: AssetSnapshot) {
        if let fileTime = facts.time, let photosTime = snapshot.creationDate {
            secondsOff = photosTime.timeIntervalSince(fileTime)
        } else {
            secondsOff = nil
        }
        if let place = facts.place, let photosPlace = snapshot.location {
            metersOff = CLLocation(latitude: place.latitude, longitude: place.longitude)
                .distance(from: CLLocation(latitude: photosPlace.latitude, longitude: photosPlace.longitude))
        } else {
            metersOff = nil
        }
        line = "file_time=\(facts.time != nil) zone=\(facts.zone != nil) photos_time=\(snapshot.creationDate != nil) "
            + "seconds_off=\(secondsOff.map { "\(Int($0))" } ?? "-") file_place=\(facts.place != nil) "
            + "photos_place=\(snapshot.location != nil) meters_off=\(metersOff.map { "\(Int($0))" } ?? "-")"
    }

    /// A photo with time and place in its EXIF keeps both in Photos, the place where the file says. The time is only
    /// measured (`seconds_off`): a file without a zone leaves it to Photos which clock it means.
    func expectBoth(index: Int) {
        #expect(secondsOff != nil, "Photo \(index): the file has a time, Photos gives the app none")
        #expect(metersOff.map { $0 <= 50 } == true, "Photo \(index): Photos gives the app another place than the file, or none")
    }
}
