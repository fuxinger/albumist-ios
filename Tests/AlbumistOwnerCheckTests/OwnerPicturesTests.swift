import Foundation
import Testing
import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// The photos shown as covers and in films, read once more on the iPhone (A228): each kind of fault is found by the number of the photo, a
/// street with signs is none, and what was not read is never called sound.
struct OwnerPicturesTests {
    typealias Look = OwnerPicture.Look

    /// iOS 27 may hold back the reading behind (Z670): both paces stand in the report, of what could be read.
    @Test func howLongItTookInFrontAndBehind() {
        func read(_ seconds: Double, _ isBehind: Bool, _ look: Look? = Look(pixels: 9)) -> OwnerPicture {
            .init(photo: "\(seconds)", build: "7", look: look, seconds: seconds, isBehind: isBehind)
        }
        #expect(OwnerPictures.pace([]).isEmpty && OwnerPictures.pace([read(9, false, nil)]).isEmpty)
        #expect(OwnerPictures.pace([read(0.3, false), read(0.5, false), read(9, false, nil)]) == ", in front 2 at 400 ms each")
        #expect(OwnerPictures.pace([read(0.3, false), read(2, true)]) == ", in front 1 at 300 ms each, in the background 1 at 2000 ms each")
    }

    private static func picture(_ look: Look?) -> OwnerPicture { .init(photo: "a", build: "7", look: look, seconds: 0.4) }

    @Test func eachKindOfFaultIsNamed() {
        let card = Look(pixels: 2_400, lines: 9, textShare: 20, isSecret: true, paper: 60, isUtility: true)
        #expect(Self.picture(card).faults(.photo) == [.secret] && Self.picture(card).isFaulty)
        // A bank's sign in a street, a menu, a blink, a black picture, a sound photo.
        #expect(Self.picture(Look(pixels: 2_400, lines: 2, textShare: 1, isSecret: true)).faults(.photo) == [.secretWord])
        #expect(Self.picture(Look(pixels: 2_400, lines: 30, textShare: 40)).faults(.photo) == [.paper])
        #expect(Self.picture(Look(pixels: 2_400, faces: 2, eyesClosed: 1)).faults(.photo) == [.eyes])
        #expect(Self.picture(Look(pixels: 2_400, beauty: -0.7)).faults(.photo) == [.dull])
        #expect(Self.picture(Look(pixels: 2_400, lines: 3, textShare: 2, codes: 1, paper: 90, beauty: 0.4, isUtility: true, faces: 1)).faults(.photo).isEmpty)
        // The app knows it itself and shows it all the same; the one it calls unfit is not named twice.
        #expect(Self.picture(Look(pixels: 2_400)).faults(.document) == [.kind] && Self.picture(Look(pixels: 2_400)).faults(.sensitive) == [.kind])
        #expect(Self.picture(Look(pixels: 2_400, beauty: -0.7)).faults(.unfit) == [.unfit])
        #expect(Self.picture(nil).faults(.unknown) == [.unread])
        #expect(OwnerPicture.Rule.allCases.filter(\.isFault) == [.secret, .kind])
    }

    private struct Gone: Error {}

    private static func shown(_ photos: [String], _ place: OwnerPicture.Place = .film, of suggestion: String = "trip") -> [OwnerPicture.Shown] {
        photos.map { .init(photo: AssetID($0), suggestion: AlbumistID(suggestion), place: place) }
    }

    /// The covers first, each photo once; stopped, it keeps what it has, and the next pass goes on with what is left.
    @Test func itGoesOnWhereItStopped() async throws {
        let read = Locked<[String]>([]), kept = Locked<[Int]>([])
        func pictures(_ before: OwnerKept<OwnerPicture>, failsAt: Int = .max) -> OwnerPictures {
            OwnerPictures(shown: Self.shown((0..<50).map { "f\($0)" }) + Self.shown(["c", "f3"], .cover), kept: before, seconds: 60, look: { photo in
                if read.withLock({ $0.count }) >= failsAt { throw Gone() }
                read.withLock { $0.append(photo.rawValue) }
                return photo.rawValue == "f9" ? nil : Look(pixels: 2_400)
            }, keep: { some in kept.withLock { $0.append(some.items.count) } })
        }
        let first = await pictures(.init(build: "7"), failsAt: 30).looked(stoppingWhen: { false })
        #expect(first.items.count == 30 && read.withLock { Array($0.prefix(3)) } == ["c", "f3", "f0"] && kept.withLock { $0 } == [20, 30])
        let steps = Locked<[Double]>([])
        let second = await pictures(first).looked(stoppingWhen: { false }, progress: { part in steps.withLock { $0.append(part) } })
        #expect(second.items.count == 51 && Set(read.withLock { $0 }).count == 51 && read.withLock { $0.count } == 51)
        #expect(steps.withLock { $0.last == 1 && $0 == $0.sorted() })
        #expect(await pictures(second).looked(stoppingWhen: { false }) == second)
        #expect(await pictures(.init(build: "8")).looked(stoppingWhen: { true }).items.isEmpty)
    }

    /// The whole pass: the report names the photo by its number and says nothing of what stands on it; without pictures it says nothing.
    @Test func thePassReadsThemAndNamesThemByNumber() async throws {
        let world = try await OwnerChecksTests.sound.value
        let trips = try await world.trips(), trip = try #require(trips.first), photo = try #require(trip.assetIDs.min())
        let letter = try #require(world.assets.first { $0.id.rawValue.hasPrefix("asset-letter") }).id
        var surroundings = world.surroundings()
        surroundings.pictures = OwnerPictures(
            shown: [.init(photo: photo, suggestion: trip.id, place: .cover), .init(photo: letter, suggestion: trip.id, place: .film)],
            kept: .init(build: "7"), seconds: 60, look: { $0 == photo ? Look(pixels: 2_400, lines: 12, textShare: 30, isSecret: true) : Look(pixels: 2_400) },
            keep: { _ in })
        surroundings.readsPaper = { $0.kind.lines.joined(separator: "\n") }
        let report = try await world.work.run(surroundings, made: OwnerCheckWorld.made)
        func line(_ rule: OwnerPicture.Rule) -> OwnerReport.CheckResult? { report.checks.first { $0.code == rule.rawValue } }
        let numbers = OwnerNumbers(OwnerLibrary(facts: try await world.facts(), snapshot: try await world.pipeline.latestProposals()))
        let secret = try #require(line(.secret)), number = try #require(numbers.number(of: trip.id)), its = try #require(numbers.number(of: photo))
        #expect(secret.count == 1 && secret.isFault && secret.tried == "2 of 2 photos" && secret.suggestions == [number])
        #expect(secret.how == ["cover of suggestion \(number): photo \(its)"])
        #expect(line(.kind)?.count == 1 && line(.eyes)?.count == 0 && report.pictures?.count == 2)
        #expect(report.pictures?.first?.look?.lines == 12 && report.pictures?.first?.rules == [OwnerPicture.Rule.secret.rawValue])
        let json = try #require(String(bytes: try report.encoded(), encoding: .utf8))
        #expect(!OwnerCheckWorld.secrets.contains { json.contains($0) })
        // The made-up papers are in it as well, without a word of theirs.
        #expect(report.checks.filter { $0.code.hasPrefix("W") }.map(\.count) == [0, 0] && !json.contains("MUSTERMANN") && !json.contains("sonne-am-see"))
        let without = try await world.report()
        #expect(without.pictures == nil && !without.checks.contains { $0.code.hasPrefix("C1") || $0.code.hasPrefix("W") })
    }

    /// Nothing read is no sound photo.
    @Test func nothingReadIsNotSound() {
        let checks = OwnerPictures.checks(Self.shown(["a"]), .init(build: "7"), facts: [], numbers: OwnerNumbers(OwnerLibrary(facts: []))).checks
        #expect(checks.count == 8 && checks.allSatisfy { $0.count == nil && $0.why == SelfCheckKind.Skip.stopped.rawValue && $0.tried == "0 of 1 photos" })
        #expect(OwnerPictures.checks([], .init(build: "7"), facts: [], numbers: OwnerNumbers(OwnerLibrary(facts: []))).checks.isEmpty)
    }
}
