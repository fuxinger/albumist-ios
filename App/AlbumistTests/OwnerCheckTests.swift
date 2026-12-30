#if ALBUMIST_OWNER
import CryptoKit
import Foundation
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// The big self-test of Fuchs' own builds in the app (A226, A228): Apple's encryption, which Linux does not have, and one whole pass from
/// the tap to the file. What it checks and what the report holds is tested on Linux (`AlbumistOwnerCheckTests`).
@MainActor @Suite("Owner check", .serialized)
struct OwnerCheckTests {
    /// A key only for these tests: it opens no report of the app.
    static let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data(1...32))

    /// Files sealed by the program that opens the reports (Python, `cryptography`), once plain and once packed: Apple's encryption and that
    /// program mean the same, so what the app seals opens there.
    @Test(arguments: [
        "YWxidW1pc3Qtb3duZXItcmVwb3J0LWVudmVsb3BlLzEKmFr9nLPGcNf22Cqp/RbLbJcnW3DLTx1SRRnY7s4yFUhZdyvrIHLOVlTYy8Ep1OVlWOFBcdVnigo77vlDKa6uiVAXOWw=",
        "YWxidW1pc3Qtb3duZXItcmVwb3J0LWVudmVsb3BlLzEK9trxxY0Gw1s7ltZHLjMjnr+hIgw/Ejr2jrE9DxHejQ+pJ9FO1d7eXVRgvow2ptmDtVLt3jvNdXbcc1HnaDyVXpXXcWjicw==",
    ])
    func aFileOfTheOpeningProgramOpens(_ file: String) throws {
        let content = try OwnerEnvelope.open(#require(Data(base64Encoded: file)), with: #require(Self.key))
        #expect(content == Data("{\"made on\":\"Linux\"}".utf8))
    }

    /// Without „Hintergrundaktualisierung“ no night ever checks or sends, and the page says so (Z691).
    @Test func thePageSaysWhyNoNightRuns() {
        #expect(OwnerCheckText.noNights(.available) == nil)
        for refresh in [UIBackgroundRefreshStatus.denied, .restricted] {
            #expect(OwnerCheckText.noNights(refresh)?.contains("Hintergrundaktualisierung") == true)
        }
    }

    @Test func onlyTheRightKeyOpensIt() throws {
        let key = try #require(Self.key), text = Data(String(repeating: "München 48.137 ", count: 500).utf8)
        let file = try OwnerEnvelope.seal(text, for: key.publicKey.rawRepresentation.base64EncodedString())
        #expect(try OwnerEnvelope.open(file, with: key) == text)
        // Packed, and nothing of it to read.
        #expect(file.count < text.count / 10 && file.range(of: Data("48.137".utf8)) == nil)
        #expect(try OwnerEnvelope.seal(text, for: key.publicKey.rawRepresentation.base64EncodedString()) != file, "each report has a key of its own")
        #expect(throws: (any Error).self) { try OwnerEnvelope.open(file, with: Curve25519.KeyAgreement.PrivateKey()) }
        for place in [OwnerEnvelope.mark.utf8.count + 3, file.count / 2, file.count - 1] {
            var broken = file
            broken[broken.startIndex + place] ^= 1
            #expect(throws: (any Error).self, "byte \(place)") { try OwnerEnvelope.open(broken, with: key) }
        }
        // The key of the builds is one, and the tests' own does not open what it seals.
        let real = try OwnerEnvelope.seal(text)
        #expect(throws: (any Error).self) { try OwnerEnvelope.open(real, with: key) }
    }

    /// From the tap to the file and the share sheet: on the iPhone the report only lies encrypted, and it goes once it was handed on.
    @Test func oneWholePass() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("owner-check-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try await Self.analysedModel(), key = try #require(Self.key)
        let name = "OwnerCheckTests-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let store = OwnerCheckStore(folder: folder, defaults: defaults, recipient: key.publicKey.rawRepresentation.base64EncodedString(),
                                    editSeconds: 0)
        #expect(store.last == nil && !store.hasReport && store.archive() == nil)

        let started = ContinuousClock.now
        store.start(model)
        // The iPhone does not lock itself meanwhile (BEFUNDE Z803).
        #expect(store.isRunning && store.screen.isOn)
        await store.ended()
        #expect(!store.screen.isOn)
        print("OWNERCHECK_PASS \(started.duration(to: .now)), \(store.last?.bytes ?? 0) bytes")
        #expect(store.state == .resting && store.hasReport)
        let last = try #require(store.last)
        #expect(last.photos == Self.photos.count && last.faults.isEmpty && last.looked > 30, "\(last)")

        // One file, and it is encrypted.
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(files.count == 1)
        let sealed = try Data(contentsOf: #require(files.first))
        #expect(sealed.count == last.bytes && sealed.starts(with: Data(OwnerEnvelope.mark.utf8)))
        let report = try OwnerReport.decoded(OwnerEnvelope.open(sealed, with: key))
        #expect(report.library.assets.count == Self.photos.count && report.shown.suggestions.contains { $0.kind == "trip" })
        #expect(report.diagnosis.contains("Albumist diagnostic report") && report.app.version == AppInfo.version)
        // Where its time goes: the same pass took 66 to 149 s on the Macs of one night, nearly all of it the made-up papers.
        for line in report.diagnosis where line.hasPrefix(OwnerMemoryLog.mark) { print("OWNERCHECK_STEP \(line)") }

        // A start of the app keeps it; the share sheet gets a ZIP that iOS can open, and a cancelled sheet leaves the report.
        let again = OwnerCheckStore(folder: folder, defaults: defaults)
        #expect(again.last == last && again.hasReport)
        let archive = try #require(again.archive())
        #expect(archive.pathExtension == "zip" && FileManager.default.fileExists(atPath: archive.path))
        #expect(try Data(contentsOf: archive).range(of: sealed) != nil)
        again.shared(handedOn: false)
        #expect(!FileManager.default.fileExists(atPath: archive.path) && again.hasReport)
        _ = again.archive()
        again.shared(handedOn: true)
        #expect(!again.hasReport && again.last == last)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test func withoutAnAnalysisItSaysSo() async throws {
        let model = AppModel(), store = OwnerCheckStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        store.start(model)
        #expect(store.state == .resting, "before the app has loaded nothing starts")
        let database = try AlbumistStore(url: nil)
        model.attachForTesting(store: database, pipeline: AnalysisPipeline(
            store: database, reader: InMemoryLibraryReader(assets: []), analyzer: FakeContentAnalyzer(), geocoder: nil, map: nil,
            conditions: FakeConditions(), settings: model.settings))
        store.start(model)
        await store.ended()
        #expect(store.state == .failed(.nothingToCheck) && !store.hasReport)
        // The own landscape was open, or little memory is left: no pass before the next start of the app (the crash of Build 133).
        let full = OwnerCheckStore(folder: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), needsNewStart: { true })
        full.start(model)
        full.everything(model)
        #expect(full.state == .resting && !OwnerScreens.shared.isOpen && !OwnerFilms.shared.isOpen)
    }

    /// What the iPhone says of itself, in the simulator: it answers, quickly, and enough is there.
    @Test func theMemoryIsRead() throws {
        let begun = ContinuousClock.now, now = try #require(OwnerMemory.now())
        #expect(now.used > 0 && now.space != nil && !now.isShort && !OwnerMemory.needsNewStart(), "\(now)")
        #expect(begun.duration(to: .now) < .seconds(1))
        // Other tests run beside it, so it may take more than one try to see only this piece.
        let isSeen = (1...5).contains { _ in
            var address = vm_address_t()
            guard let before = OwnerMemory.glance(), vm_allocate(mach_task_self_, &address, 64 << 20, VM_FLAGS_ANYWHERE) == KERN_SUCCESS else { return false }
            defer { vm_deallocate(mach_task_self_, address, 64 << 20) }
            return OwnerMemory.glance().map { (60 << 20...68 << 20).contains($0.addresses - before.addresses) } ?? false
        }
        #expect(isSeen)
    }

    /// The report goes from the iPhone only when the inbox said it has it; until then it waits, and each build looks once by itself.
    @Test func itSendsItselfOnceForEachBuild() async throws {
        let key = try #require(Self.key), folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let name = "owner-check-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let inbox = try #require(OwnerInbox("https://x.oraclecloud.com/p/made-up/n/space/b/inbox/o/")), arrived = Arrived()
        // Four passes, none of them tries the edits: on the iPhone they take 90 s each (`oneWholePass` leaves them out too, Linux tests them).
        // Nor the papers, 63 of the 66 s of a pass on GitHub's Mac (29.12.2026): `oneWholePass` has them read.
        let recipient = key.publicKey.rawRepresentation.base64EncodedString()
        func made() -> OwnerCheckStore {
            OwnerCheckStore(folder: folder, defaults: defaults, recipient: recipient, editSeconds: 0, readsPapers: false, inbox: inbox,
                            carrier: { request, body in await arrived.take(request, body) })
        }
        let store = made()
        let model = try await Self.analysedModel()

        await store.doWhatIsOwed(model)
        #expect(await arrived.files.isEmpty && store.last == nil, "nothing before the first tap")

        // A tap that does not speak of sending: the report waits for the one that does, and nothing goes by itself from then on.
        store.start(model)
        await store.ended()
        #expect(await arrived.files.isEmpty && store.hasReport && !store.sending.hasBegun)

        await arrived.answer(503)
        store.start(model, sends: true)
        await store.ended()
        #expect(store.hasReport && store.sending.failure == .refused(503) && store.sending.sent == nil)
        await arrived.answer(200)
        await store.doWhatIsOwed(model)
        #expect(!store.hasReport && store.sending.failure == nil && store.sending.sent?.version == AppInfo.version)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
        let files = await arrived.files
        #expect(files.count == 2 && files[0] == files[1], "the same report again, no new pass")
        #expect(try OwnerReport.decoded(OwnerEnvelope.open(#require(files.last), with: key)).library.assets.count == Self.photos.count)
        await store.doWhatIsOwed(model)
        #expect(await arrived.files.count == 2, "this build has looked")

        // The next build: once by itself, unless it is switched off. (What was kept is read again as by a new start.)
        var kept = store.sending
        kept.checked = "0 (0)"
        defaults.set(try JSONEncoder().encode(kept), forKey: "ownerCheck.sending")
        let next = made()
        next.sendsByItself(false)
        await next.doWhatIsOwed(model)
        next.start(model)
        await next.ended()
        #expect(await arrived.files.count == 2 && next.hasReport, "switched off, a tap that does not say so sends nothing")
        // On again: the one that waits goes first, then the new build's own.
        next.sendsByItself(true)
        defaults.set(try JSONEncoder().encode(kept), forKey: "ownerCheck.sending")
        let after = made()
        await after.doWhatIsOwed(model)
        #expect(await arrived.files.count == 4 && after.sending.checked == AppInfo.version && !after.hasReport)
    }

    /// The inbox leads elsewhere: the report does not go there and stays on the iPhone (second check 28.12.2026, M1).
    @Test(arguments: [301, 302, 303, 307, 308])
    func aDetourIsNotTaken(_ status: Int) async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [Detour.self]
        let inbox = try #require(OwnerInbox("https://x.oraclecloud.com/p/made-up/n/space/b/inbox/o/")), sealed = Data((OwnerEnvelope.mark + "rest").utf8)
        await #expect(throws: OwnerInbox.Failure.refused(status)) { try await inbox.send(sealed, named: "\(status)", by: OwnerInbox.network(configuration)) }
    }

    /// Answers with a redirection by the file's name; whoever follows it gets a yes from another address.
    private final class Detour: URLProtocol {
        override static func canInit(with request: URLRequest) -> Bool { true }
        override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            guard let url = request.url, let other = URL(string: "https://example.org/") else { return }
            let status = Int(url.lastPathComponent)
            guard let answer = HTTPURLResponse(url: url, statusCode: status ?? 200, httpVersion: nil,
                                               headerFields: status == nil ? nil : ["Location": other.absoluteString]) else { return }
            if status != nil { client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: other), redirectResponse: answer) }
            client?.urlProtocol(self, didReceive: answer, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    /// What the inbox of the test got, and what it answers.
    private actor Arrived {
        var files: [Data] = []
        private var status = 200

        func answer(_ status: Int) { self.status = status }

        func take(_ request: URLRequest, _ body: Data) -> Int {
            files.append(body)
            return request.httpMethod == "PUT" && request.url?.pathExtension == "albumist" ? status : 400
        }
    }

    /// Never in a test's own app: neither the row nor a pass by itself.
    @Test func theTestHostDoesNotOfferIt() { #expect(!OwnerCheckStore.isOffered) }

    // MARK: Its library

    static let photos: [AssetSnapshot] = {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-01", to: "2025-06-30", at: Fixture.Places.munichHome, everyNthDay: 2, skipping: [("2025-05-01", "2025-05-06")])
        builder.daily(from: "2025-05-03", to: "2025-05-04", at: Fixture.Places.rome, perDay: 5)
        return builder.assets
    }()

    static func analysedModel() async throws -> AppModel {
        let model = AppModel(), database = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(store: database, reader: InMemoryLibraryReader(assets: photos), analyzer: FakeContentAnalyzer(),
                                        geocoder: FakeGeocoder(), map: nil, conditions: FakeConditions(), settings: model.settings,
                                        calendar: Fixture.calendar)
        try #require(try await pipeline.run().isComplete)
        model.attachForTesting(store: database, pipeline: pipeline)
        return model
    }
}
#endif
