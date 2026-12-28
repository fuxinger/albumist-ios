#if ALBUMIST_OWNER
import CryptoKit
import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// „Fremde Mediathek prüfen“ in the app (A243), with made-up people and drawn pictures and without the internet: from the list he opens to the
/// encrypted result, a pause, a new start, a night, and that nothing of it stays. Loading, keeping and working it out are tested on Linux
/// (`OwnerStrangersAskTests`, `OwnerStrangersTests`, `OwnerStrangersWorkTests`).
@MainActor @Suite("Owner strangers", .serialized)
struct OwnerStrangersAppTests {
    private func until(_ what: String, _ isSo: () -> Bool) async throws {
        for _ in 0..<600 where !isSo() { try await Task.sleep(for: .milliseconds(100)) }
        #expect(isSo(), "\(what)")
    }

    @Test func fromTheListToTheResult() async throws {
        let place = try Place(), store = try place.store()
        defer { place.close() }
        #expect(store.state == .none && place.isEmpty)
        await store.take(place.archive.list)
        #expect(store.state == .ready && store.size?.photos == place.archive.photos && store.size?.bytesLeft == place.archive.data.count, "\(store.state)")
        #expect(OwnerStrangersText.start(try #require(store.size), sends: true) == "Prüfen und senden")
        let facts = place.model.facts.count, begun = ContinuousClock.now
        store.start(place.model)
        #expect(store.isRunning && store.staysOpen)
        try await until("the result is there") { store.sent != nil && !store.isSending }
        print("OWNERSTRANGERS_RUN \(place.archive.photos) photos \(begun.duration(to: .now))")
        #expect(place.looked.value.count == place.archive.photos && Set(place.looked.value).count == place.archive.photos)
        // It arrived, only encrypted, and nothing of it is left.
        let sealed = try #require(place.arrived.value.first), key = try #require(OwnerCheckTests.key)
        let result = try #require(try JSONSerialization.jsonObject(with: OwnerEnvelope.open(sealed, with: key)) as? [String: Any])
        #expect(result["schema"] as? String == "albumist-strangers-result/1" && result["id"] as? String == "made-up")
        let library = try #require((result["libraries"] as? [[String: Any]])?.first), suggestions = try #require(library["suggestions"] as? [[String: Any]])
        #expect((library["looks"] as? [Any])?.count == place.archive.photos && suggestions.contains { $0["kind"] as? String == "trip" })
        #expect((result["stretches"] as? [[String: Any]])?.first?["photos"] as? Int == place.archive.photos)
        #expect(place.arrived.value.count == 1 && place.isEmpty && store.state == .none && store.size == nil)
        #expect(place.model.facts.count == facts && place.model.snapshot == nil, "nothing of it is his")
    }

    /// „Pause“, or the app ends: what has its answer is not asked again, also by a new start of the app.
    @Test func itGoesOnWhereItWas() async throws {
        let place = try Place(), store = try place.store()
        defer { place.close() }
        await store.take(place.archive.list)
        place.stopsAt.value = 10
        store.start(place.model)
        try await until("ten have their answer") { store.size?.answered == 10 }
        store.pause()
        await store.rested()
        #expect(store.state == .ready && store.problem == nil && place.arrived.value.isEmpty)
        // The same list opened once more changes nothing; a file of another kind neither.
        await store.take(place.archive.list)
        #expect(store.size?.answered == 10)
        await store.take(Data("[]".utf8))
        #expect(store.problem == .list(.unreadable) && store.size?.answered == 10 && store.state == .ready)

        let next = try place.store()
        await next.looks()
        #expect(next.state == .ready && next.size?.answered == 10)
        #expect(OwnerStrangersText.start(try #require(next.size), sends: true) == "Weiter mit den restlichen \(place.archive.photos - 10) Fotos")
        place.stopsAt.value = .max
        next.start(place.model)
        try await until("the result is there") { next.sent != nil && !next.isSending }
        #expect(place.looked.value.count == place.archive.photos && Set(place.looked.value).count == place.archive.photos)
    }

    @Test func hisOwnPhotosGoFirst() async throws {
        let place = try Place(), store = try place.store()
        defer { place.close() }
        await store.take(place.archive.list)
        place.iphone.analyses = true
        store.start(place.model)
        try await until("it waits") { store.state == .asking(.ownPhotos) }
        try await Task.sleep(for: .seconds(1))
        #expect(place.looked.value.isEmpty && !UIApplication.shared.isIdleTimerDisabled, "while it waits the iPhone may lock itself")
        place.iphone.analyses = false
        try await until("it goes on") { store.sent != nil }
    }

    /// A night goes on only with what he began and did not stop, and leaves when it would have to wait.
    @Test func aNightOnlyGoesOnWithWhatHeBegan() async throws {
        let place = try Place(), store = try place.store()
        defer { place.close() }
        await store.take(place.archive.list)
        await store.night(place.model)
        #expect(place.looked.value.isEmpty && store.state == .ready, "never begun")
        place.stopsAt.value = 5
        store.start(place.model)
        try await until("five have their answer") { store.size?.answered == 5 }
        store.pause()
        await store.rested()
        await store.night(place.model)
        #expect(place.looked.value.count == 5, "he stopped it")

        // Begun, and the app ended with it: a new start of the app knows.
        store.start(place.model)
        try await until("it runs") { store.state == .asking(nil) }
        let next = try place.store()
        place.iphone.isHot = true
        await next.night(place.model)
        #expect(place.looked.value.count == 5 && next.state == .ready, "too warm: the next night looks again")
        (place.iphone.isHot, place.stopsAt.value) = (false, .max)
        store.pause()
        await store.rested()
        UserDefaults(suiteName: place.name)?.set(true, forKey: "ownerCheck.strangers.begun")
        let last = try place.store()
        await last.night(place.model)
        #expect(last.sent != nil && place.arrived.value.count == 1 && place.isEmpty)
    }

    /// Without an inbox he shares it. The share sheet does not say whether it arrived, so the result stays until he puts it away.
    @Test func withoutAnInboxHeSharesIt() async throws {
        let place = try Place(), store = try place.store(inbox: false)
        defer { place.close() }
        await store.take(place.archive.list)
        store.start(place.model)
        try await until("the result is there") { store.state == .finished }
        let archive = try #require(store.archive())
        #expect(archive.lastPathComponent.hasPrefix("albumist-fremde-mediathek-") && archive.pathExtension == "zip")
        // Worked out, nothing but the sealed result is left, also before he shared it.
        let left = try FileManager.default.contentsOfDirectory(atPath: place.folder.path).sorted()
        #expect(left == ["label.json", "result"], "\(left)")
        store.shared(handedOn: false)
        #expect(!store.isShared)
        store.shared(handedOn: true)
        #expect(store.isShared)
        let next = try place.store(inbox: false)
        await next.looks()
        #expect(next.state == .finished && next.isShared && next.archive() != nil)
        await next.remove()
        #expect(next.state == .none && place.isEmpty)
    }

    /// The inbox does not take it: the result stays, and the next night tries again.
    @Test func whatDoesNotArriveStays() async throws {
        let place = try Place(), store = try place.store()
        defer { place.close() }
        place.inboxAnswers.value = 503
        await store.take(place.archive.list)
        store.start(place.model)
        try await until("it was not taken") { store.problem == .inbox && !store.isSending }
        #expect(store.state == .finished && store.sent == nil)
        place.inboxAnswers.value = 200
        let next = try place.store()
        await next.night(place.model)
        #expect(next.sent != nil && place.isEmpty)
    }

    @Test func onceItsTimeIsOverNothingIsLeft() async throws {
        let place = try Place(), store = try place.store(inbox: false)
        defer { place.close() }
        await store.take(place.archive.list)
        store.start(place.model)
        try await until("the result is there") { store.state == .finished }
        await store.looks(now: Date(timeIntervalSince1970: 4_102_444_800))
        #expect(store.state == .none && place.isEmpty)
    }

    /// Whoever ends first does not take the screen from the others: an album plan goes on while the check beside it has ended.
    @Test func theScreenStaysOnUntilTheLastOneEnds() {
        #expect(!UIApplication.shared.isIdleTimerDisabled)
        let first = ExecutionGuard(), second = ExecutionGuard()
        first.end()
        first.end()
        #expect(UIApplication.shared.isIdleTimerDisabled)
        let third = ExecutionGuard()
        second.end()
        #expect(UIApplication.shared.isIdleTimerDisabled)
        third.end()
        #expect(!UIApplication.shared.isIdleTimerDisabled)
    }

    /// The first question right after the start of the app, as in the night, waits for what iOS says of the network.
    @Test func theNetworkIsKnownBeforeItIsAsked() async {
        let begun = ContinuousClock.now
        await NetworkStatus.shared.settled()
        let took = begun.duration(to: .now)
        await NetworkStatus.shared.settled(within: .zero)
        print("OWNERSTRANGERS_NETWORK \(took)")
        #expect(took < .seconds(4))
    }

    // MARK: Vision

    /// Answers and words are sealed with the iPhone's key, and with another one nothing opens.
    @Test func theAnswersAreSealed() throws {
        let one = SymmetricKey(size: .bits256), other = SymmetricKey(size: .bits256), words = Data("GEHEIM".utf8)
        let seal = OwnerStrangersKey.seal(load: { one }, forget: {}), sealed = try seal.seal(words)
        #expect(sealed.range(of: words) == nil && seal.open(sealed) == words && seal.open(Data(sealed.dropLast())) == nil)
        #expect(OwnerStrangersKey.seal(load: { other }, forget: {}).open(sealed) == nil)
        #expect(throws: OwnerStrangersKey.NoKeychain.self) {
            _ = try OwnerStrangersKey.seal(load: { throw OwnerStrangersKey.NoKeychain() }, forget: {}).seal(words)
        }
    }

    @Test func visionSeesADrawnPicture() async {
        #expect(await OwnerStrangersEyes.sees())
    }

    /// The same picture gets the same answer as from the analysis, and one that cannot be opened says so.
    @Test func itAsksWhatTheAnalysisAsks() async throws {
        let photo = OwnerStrangers.Photo(library: "m01", id: "a")
        for kind in [SecondLookReadingTests.Drawn.landscape, .page] {
            let picture = try Self.jpeg(kind), begun = ContinuousClock.now
            let answer = try await OwnerStrangersEyes.look(picture, photo), took = begun.duration(to: .now)
            let image = try #require(UIImage(data: picture).flatMap(LoadedImage.init)), content = try await VisionAnalyzer.content(of: image, classify: true)
            print("OWNERSTRANGERS_LOOK \(kind.rawValue) \(took) labels \(answer.labels.count) of \(content.labels.count) text \(answer.text != nil)")
            #expect(answer.problem == nil && answer.width == 512 && answer.height == 384)
            // The two are opened in two ways: near the least a label needs, one may have it and the other not.
            let known = Set(content.labels.map(\.identifier)), named = Set(answer.labels.map(\.name))
            #expect(answer.labels.allSatisfy { $0.confidence < 0.3 || known.contains($0.name) }, "\(answer.labels) \(content.labels)")
            #expect(content.labels.allSatisfy { $0.confidence < 0.3 || named.contains($0.identifier) }, "\(answer.labels) \(content.labels)")
            #expect((answer.text != nil) == content.needsTextRecognition(for: AssetSnapshot(id: "a")))
        }
        #expect(try await OwnerStrangersEyes.look(Data("no picture".utf8), photo).problem == .unreadable)
    }

    // MARK: The page

    @Test(arguments: [
        ScreenVariant(name: "light-402", width: 402, height: 874, top: 62, bottom: 34),
        ScreenVariant(name: "dark-375-xxxl", dark: true, largest: true),
    ])
    func thePartOfThePageInEachState(_ variant: ScreenVariant) async throws {
        let place = try Place(), store = try place.store(inbox: false)
        defer { place.close() }
        func shows(_ name: String, _ expected: [String]) async throws {
            let page = NavigationRoot { List { OwnerStrangersSection(store: store) }.onPageGround() }
            let shown = try await ScreenRendering.render(page, variant, height: variant.largest ? 2_600 : nil, model: place.model, expecting: expected)
            defer { shown.close() }
            ScreenRendering.emit("screen-ownerstrangers-\(name)-\(variant.name)", shown)
            let found = Set(shown.elements().map(\.identifier))
            for id in expected { #expect(found.contains(id), "\(name): \(id) was not read back, but \(found.sorted())") }
        }
        try await shows("none", ["ownerCheck.strangersList"])
        await store.take(Data())
        try await shows("wrong", ["ownerCheck.strangersList", "ownerCheck.strangersProblem"])
        await store.take(place.archive.list)
        try await shows("ready", ["ownerCheck.strangersStart", "ownerCheck.strangersRemove"])
        place.stopsAt.value = 12
        store.start(place.model)
        try await until("twelve have their answer") { store.size?.answered == 12 }
        try await shows("asking", ["ownerCheck.strangersProgress", "ownerCheck.strangersPause"])
        store.pause()
        await store.rested()
        place.iphone.isOnWiFi = false
        store.start(place.model)
        try await until("it waits") { store.state == .asking(.wifi) }
        try await shows("waiting", ["ownerCheck.strangersProgress", "ownerCheck.strangersPause"])
        (place.iphone.isOnWiFi, place.stopsAt.value) = (true, .max)
        try await until("the result is there") { store.state == .finished }
        try await shows("finished", ["ownerCheck.strangersShare", "ownerCheck.strangersRemove"])
    }
}

extension OwnerStrangersAppTests {
    /// An archive with a few drawn pictures, packed as the real one, and its list: a year at home with four days in Rome.
    struct Archive {
        var data = Data()
        var list = Data()
        var photos = 0

        @MainActor init(id: String = "made-up", until: String = "2099-01-06T00:00:00Z") throws {
            var builder = LibraryBuilder(), pictures: [String: Any] = [:], assets: [[String: Any]] = []
            builder.daily(from: "2025-01-01", to: "2025-12-30", at: Fixture.Places.munichHome, everyNthDay: 4, skipping: [("2025-04-30", "2025-05-10")])
            builder.daily(from: "2025-05-03", to: "2025-05-06", at: Fixture.Places.rome, perDay: 4)
            let drawn = try [SecondLookReadingTests.Drawn.landscape, .page].map { try OwnerStrangersAppTests.jpeg($0) }, instants = ISO8601DateFormatter()
            for (index, asset) in builder.assets.enumerated() {
                let isRome = asset.location.map { GeoMath.distance($0, Fixture.Places.rome) < 50_000 } == true
                let picture = drawn[index % 9 == 4 ? 1 : 0], packed = try (picture as NSData).compressed(using: .zlib) as Data
                pictures[asset.id.rawValue] = ["from": data.count, "bytes": packed.count, "size": picture.count,
                                               "crc32": String(format: "%08x", ZipArchive.checksum(picture))]
                data.append(packed)
                let location = asset.location.map { ["lat": $0.latitude, "lon": $0.longitude, "city": isRome ? "Rom" : "München",
                                                     "country": isRome ? "IT" : "DE", "timezone": isRome ? "Europe/Rome" : "Europe/Berlin"] as [String: Any] }
                assets.append(["id": asset.id.rawValue, "kind": "photo", "subtypes": [String](), "ignored": false, "excluded": false, "offset_minutes": 0,
                               "captured_at": asset.creationDate.map { instants.string(from: $0) } as Any? ?? NSNull(), "location": location ?? NSNull()])
            }
            photos = assets.count
            let settings: [String: Any] = ["scope_year": NSNull(), "trips": true, "cities": true, "months": false, "home_album": false,
                                           "main_areas": ["trips", "cities"]]
            let library: [String: Any] = ["schema": "a137-library/1", "assets": assets, "albums": [String](), "settings": settings]
            list = try JSONSerialization.data(withJSONObject: [
                "schema": "albumist-strangers/1", "id": id, "until": until, "clock": "2026-01-05T12:00:00Z", "source": "https://example.org/archive.zip",
                "packed": true, "libraries": [["id": "m01", "library": library, "pictures": pictures]],
            ] as [String: Any], options: .sortedKeys)
        }

        var load: OwnerStrangersAsk.Loader {
            { [data] request in
                let ends = (request.value(forHTTPHeaderField: "Range") ?? "").dropFirst("bytes=".count).split(separator: "-").compactMap { Int($0) }
                guard ends.count == 2, ends[1] < data.count else { return .init(status: 416) }
                return .init(status: 206, data: data.subdata(in: ends[0]..<ends[1] + 1), range: "bytes \(ends[0])-\(ends[1])/\(data.count)")
            }
        }
    }

    static func jpeg(_ kind: SecondLookReadingTests.Drawn) throws -> Data {
        let image = try SecondLookReadingTests.picture(kind)
        return try #require(UIImage(cgImage: image.cgImage).jpegData(compressionQuality: 0.8))
    }

    /// What the stores of one test share: a folder, defaults, and what was asked and sent.
    @MainActor final class Place {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-strangers-\(UUID().uuidString)", isDirectory: true)
        let name = "OwnerStrangers-\(UUID().uuidString)"
        let archive: Archive
        let model = AppModel()
        var iphone = OwnerStrangersWait.Iphone()
        /// A key of its own: the tests' host has no keychain.
        let seal: OwnerStrangersSeal
        let looked = LockedBox<[OwnerStrangers.Photo]>([]), arrived = LockedBox<[Data]>([])
        /// From this picture on Vision takes for ever.
        let stopsAt = LockedBox(Int.max)
        let inboxAnswers = LockedBox(200)

        init(_ archive: Archive? = nil) throws {
            self.archive = try archive ?? Archive()
            let key = SymmetricKey(size: .bits256)
            seal = OwnerStrangersKey.seal(load: { key }, forget: {})
        }

        func store(inbox: Bool = true, eyes: OwnerStrangersAsk.Eyes? = nil) throws -> OwnerStrangersStore {
            let key = try #require(OwnerCheckTests.key).publicKey.rawRepresentation.base64EncodedString(), (looked, stopsAt) = (looked, stopsAt)
            let defaults = try #require(UserDefaults(suiteName: name)), (arrived, inboxAnswers) = (arrived, inboxAnswers)
            return OwnerStrangersStore(
                folder: folder, seal: seal, defaults: defaults, recipient: key,
                inbox: inbox ? OwnerInbox("https://x.oraclecloud.com/p/made-up/n/space/b/inbox/o/") : nil,
                carrier: { _, body in
                    if inboxAnswers.value == 200 { arrived.update { $0.append(body) } }
                    return inboxAnswers.value
                },
                load: archive.load,
                look: eyes ?? { picture, photo in
                    #expect(UIImage(data: picture) != nil)
                    // Counted in one step: four are asked at the same time.
                    let most = stopsAt.value
                    var isIn = false
                    looked.update { all in
                        isIn = all.count < most
                        if isIn { all.append(photo) }
                    }
                    if !isIn { try await Task.sleep(for: .seconds(3_600)) }
                    return .init(photo: photo, width: 512, height: 384, labels: [.init(name: "sky", confidence: 0.9, isPrecise: true)],
                                 beauty: 0.3, isUtility: false)
                },
                sees: { true }, iphone: { [weak self] _ in self?.iphone ?? .init() }, goesOnBehind: { false })
        }

        func close() {
            UserDefaults.standard.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }

        var isEmpty: Bool { !FileManager.default.fileExists(atPath: folder.path) }
    }
}
#endif
