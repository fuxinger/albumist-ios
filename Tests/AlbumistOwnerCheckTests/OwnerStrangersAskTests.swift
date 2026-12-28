import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// Loading the strangers' pictures and asking about them (A243): what goes wrong on the way, and where an interrupted check goes on.
struct OwnerStrangersAskTests {
    let world: OwnerStrangersWorld
    init() throws { world = try OwnerStrangersWorld() }

    /// What a run kept, and how long it waited.
    final class Kept: Sendable {
        let answers = Locked<[OwnerStrangersAnswer]>([])
        let bytes = Locked(0)
        let slept = Locked<[Duration]>([])
        var photos: Set<OwnerStrangers.Photo> { Set(answers.withLock { $0 }.map(\.photo)) }
        var problems: [OwnerStrangers.Photo: OwnerStrangersAnswer.Problem] {
            answers.withLock { $0 }.reduce(into: [:]) { $0[$1.photo] = $1.problem }
        }

        func hear(_ event: OwnerStrangersAsk.Event) {
            switch event {
            case .loaded(let more): bytes.withLock { $0 += more }
            case .answered(let answer): answers.withLock { $0.append(answer) }
            }
        }
    }

    private func ask(_ server: OwnerStrangersServer, _ kept: Kept,
                     look: @escaping OwnerStrangersAsk.Eyes = { OwnerStrangersWorld.answer($0, $1) }) throws -> OwnerStrangersAsk {
        OwnerStrangersAsk(strangers: try world.strangers(), load: server.loader, look: look, sleep: { pause in
            try Task.checkCancellation()
            kept.slept.withLock { $0.append(pause) }
        })
    }

    private var every: Set<OwnerStrangers.Photo> { get throws { Set(try world.strangers().pieces(without: []).flatMap(\.pictures).map(\.photo)) } }

    @Test func everyPictureIsAskedOnceAndIsTheRightOne() async throws {
        let server = OwnerStrangersServer(world), kept = Kept(), atOnce = Locked((now: 0, most: 0))
        let end = try await ask(server, kept) { picture, photo in
            #expect(picture == OwnerStrangersWorld.picture(photo.id))
            atOnce.withLock { $0.now += 1; $0.most = max($0.most, $0.now) }
            try await Task.sleep(for: .milliseconds(1))
            atOnce.withLock { $0.now -= 1 }
            return OwnerStrangersWorld.answer(picture, photo)
        }.run(without: []) { kept.hear($0) }
        #expect(try end == .whole && kept.photos == every && kept.answers.withLock { $0.count } == every.count)
        #expect(kept.problems.isEmpty && kept.slept.withLock { $0.isEmpty })
        #expect(atOnce.withLock { $0.most } <= 4)
        #expect(server.asked.withLock { $0.reduce(0) { $0 + $1.count } } == kept.bytes.withLock { $0 })
    }

    /// The app ends anywhere: what it had asked is not loaded again, and nothing is missing in the end.
    @Test(arguments: [1, 5, 23, 60, 97]) func anInterruptedCheckGoesOnWhereItWas(_ after: Int) async throws {
        struct Ends: Error {}
        let kept = Kept()
        await #expect(throws: Ends.self) {
            try await ask(OwnerStrangersServer(world), kept).run(without: []) { event in
                kept.hear(event)
                if kept.answers.withLock({ $0.count }) >= after { throw Ends() }
            }
        }
        let done = kept.photos, server = OwnerStrangersServer(world)
        #expect(done.count == after)
        #expect(try await ask(server, kept).run(without: done) { kept.hear($0) } == .whole)
        #expect(try kept.photos == every && kept.answers.withLock { $0.count } == every.count)
        let before = try world.strangers().pieces(without: []).flatMap(\.pictures).filter { done.contains($0.photo) }
        for range in server.asked.withLock({ $0 }) {
            #expect(!before.contains { $0.picture.from < range.upperBound && $0.picture.from + $0.picture.bytes > range.lowerBound })
        }
    }

    @Test func stoppedItAsksNothingMore() async throws {
        let server = OwnerStrangersServer(world), kept = Kept()
        let ask = try ask(server, kept) { picture, photo in
            try await Task.sleep(for: .seconds(30))
            return OwnerStrangersWorld.answer(picture, photo)
        }
        let run = Task { try await ask.run(without: []) { kept.hear($0) } }
        while server.asked.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(1)) }
        let begun = ContinuousClock.now
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(begun.duration(to: .now) < .seconds(5) && kept.photos.isEmpty)
    }

    @Test func aLineThatDiesIsAskedAgain() async throws {
        let server = OwnerStrangersServer(world, instead: [nil, .init(status: 503), .init(status: 429, wait: 45), nil]), kept = Kept()
        #expect(try await ask(server, kept).run(without: []) { kept.hear($0) } == .whole)
        #expect(try kept.photos == every && kept.problems.isEmpty)
        #expect(kept.slept.withLock { $0 }.prefix(3) == [.seconds(2), .seconds(5), .seconds(45)])
    }

    @Test func withoutInternetItEndsAfterAWhile() async throws {
        let kept = Kept(), dead = OwnerStrangersServer(world, instead: Array(repeating: nil, count: 99))
        #expect(try await ask(dead, kept).run(without: []) { kept.hear($0) } == .offline)
        #expect(kept.photos.isEmpty && kept.slept.withLock { $0 }.reduce(.zero, +) > .seconds(500))
    }

    /// The whole archive in place of a piece, another piece, one that is too short, or no way in.
    @Test(arguments: [OwnerStrangersNetwork.Answer(status: 200), .init(status: 206, data: Data("short".utf8), range: "bytes 0-4/9"), .init(status: 404),
                      .init(status: 403), .init(status: 302)])
    func anotherAnswerThanThePieceEndsIt(_ answer: OwnerStrangersNetwork.Answer) async throws {
        let kept = Kept(), server = OwnerStrangersServer(world, instead: [answer])
        #expect(try await ask(server, kept).run(without: []) { kept.hear($0) } == .refused)
        #expect(kept.photos.isEmpty && server.asked.withLock { $0.count } == 1)
    }

    @Test func aPictureThatIsNotTheOneOfTheListIsAskedForTwiceAndThenSaysSo() async throws {
        let broken = try OwnerStrangersWorld { list in
            var libraries = list["libraries"] as? [[String: Any]] ?? [], pictures = libraries[0]["pictures"] as? [String: [String: Any]] ?? [:]
            pictures["asset-000005"]?["crc32"] = "00000000"
            libraries[0]["pictures"] = pictures
            list["libraries"] = libraries
        }
        let server = OwnerStrangersServer(broken), kept = Kept(), strangers = try broken.strangers()
        let ask = OwnerStrangersAsk(strangers: strangers, load: server.loader, look: { OwnerStrangersWorld.answer($0, $1) }, sleep: { _ in })
        #expect(try await ask.run(without: []) { kept.hear($0) } == .whole)
        #expect(kept.problems == [.init(library: "m01", id: "asset-000005"): .wrongPicture])
        #expect(try kept.photos == every)
        let bad = try #require(strangers.libraries[0].pictures["asset-000005"])
        #expect(server.asked.withLock { $0.count { $0.contains(bad.from) } } == 2 && server.asked.withLock { $0.last } == bad.from..<(bad.from + bad.bytes))
    }

    struct VisionFailed: Error {}

    @Test func anErrorOfVisionGetsASecondTry() async throws {
        let server = OwnerStrangersServer(world), kept = Kept(), tries = Locked<[String: Int]>([:])
        #expect(try await ask(server, kept) { picture, photo in
            let count = tries.withLock { $0[photo.library + photo.id, default: 0] += 1; return $0[photo.library + photo.id] ?? 0 }
            // Four pictures fail once, one always.
            if ["asset-000010", "asset-000012"].contains(photo.id), count == 1 || photo == .init(library: "m01", id: "asset-000012") { throw VisionFailed() }
            return OwnerStrangersWorld.answer(picture, photo)
        }.run(without: []) { kept.hear($0) } == .whole)
        #expect(try kept.photos == every && kept.problems == [.init(library: "m01", id: "asset-000012"): .noAnswer])
        #expect(tries.withLock { $0.values.max() } == 2)
    }

    /// Behind other apps iOS may give no computing power to Vision: that says nothing about the pictures, and none of them is given up.
    @Test func whenVisionAnswersNothingNoPictureIsGivenUp() async throws {
        let kept = Kept(), works = Locked(true)
        var ask = try ask(OwnerStrangersServer(world), kept) { picture, photo in
            guard works.withLock({ $0 }) else { throw VisionFailed() }
            return OwnerStrangersWorld.answer(picture, photo)
        }
        ask.sees = { works.withLock { $0 } }
        let end = try await ask.run(without: []) { event in
            kept.hear(event)
            if kept.answers.withLock({ $0.count }) == 30 { works.withLock { $0 = false } }
        }
        #expect(end == .noAnswers && kept.problems.isEmpty && (30..<40).contains(kept.photos.count))
        works.withLock { $0 = true }
        #expect(try await ask.run(without: kept.photos) { kept.hear($0) } == .whole)
        #expect(try kept.photos == every && kept.problems.isEmpty)
    }

    /// Also not when only a few are left.
    @Test func theLastPhotosAreNotGivenUpEither() async throws {
        let kept = Kept(), all = try world.strangers().pieces(without: []).flatMap(\.pictures).map(\.photo)
        var ask = try ask(OwnerStrangersServer(world), kept) { _, _ in throw VisionFailed() }
        ask.sees = { false }
        #expect(try await ask.run(without: Set(all.dropLast(10))) { kept.hear($0) } == .noAnswers)
        #expect(kept.photos.isEmpty)
    }

    /// Pictures Vision never has an answer for, however many: each says so, and the others go on.
    @Test(arguments: [11, 12, 23, 40]) func picturesVisionCannotReadDoNotHoldItUp(_ number: Int) async throws {
        let kept = Kept(), all = try world.strangers().pieces(without: []).flatMap(\.pictures).map(\.photo)
        let broken = Set(stride(from: 0, to: all.count, by: all.count / number).prefix(number).map { all[$0] })
        let ask = try ask(OwnerStrangersServer(world), kept) { picture, photo in
            guard !broken.contains(photo) else { throw VisionFailed() }
            return OwnerStrangersWorld.answer(picture, photo)
        }
        #expect(try await ask.run(without: []) { kept.hear($0) } == .whole)
        #expect(try kept.photos == every && Set(kept.problems.keys) == broken && Set(kept.problems.values) == [.noAnswer])
    }

    /// Another archive lies at the address now: it ends at once, and no picture counts as asked.
    @Test func anotherArchiveIsNotTakenForTheList() async throws {
        func other(_ number: Int) throws -> OwnerStrangers {
            try OwnerStrangersWorld { list in
                list["libraries"] = (list["libraries"] as? [[String: Any]] ?? []).map { library in
                    var library = library
                    let some = (library["pictures"] as? [String: [String: Any]] ?? [:]).sorted { $0.key < $1.key }.prefix(number)
                    library["pictures"] = Dictionary(uniqueKeysWithValues: some.map { ($0.key, $0.value.merging(["crc32": "00000001"]) { $1 }) })
                    return library
                }
            }.strangers()
        }
        for number in [500, 3] {
            let kept = Kept(), server = OwnerStrangersServer(world), strangers = try other(number)
            let ask = OwnerStrangersAsk(strangers: strangers, load: server.loader, look: { OwnerStrangersWorld.answer($0, $1) }, sleep: { _ in })
            #expect(try await ask.run(without: []) { kept.hear($0) } == .refused, "\(number)")
            #expect(kept.photos.isEmpty && server.asked.withLock { $0.count } <= 2, "\(server.asked.withLock { $0.count })")
        }
        // Only one is left, and it alone was never right: that is the picture's.
        let kept = Kept(), strangers = try other(3), all = strangers.pieces(without: []).flatMap(\.pictures).map(\.photo)
        let load = OwnerStrangersServer(world).loader
        let ask = OwnerStrangersAsk(strangers: strangers, load: load, look: { OwnerStrangersWorld.answer($0, $1) }, sleep: { _ in })
        #expect(try await ask.run(without: Set(all.dropLast())) { kept.hear($0) } == .whole)
        #expect(Array(kept.problems.values) == [.wrongPicture])
    }

    @Test func aBeautyThatIsNoNumberIsLeftOut() async throws {
        let kept = Kept()
        let ask = try ask(OwnerStrangersServer(world), kept) { picture, photo in
            var answer = OwnerStrangersWorld.answer(picture, photo)
            answer.beauty = .nan
            return answer
        }
        #expect(try await ask.run(without: []) { kept.hear($0) } == .whole)
        #expect(kept.answers.withLock { $0 }.allSatisfy { $0.beauty == nil })
    }

    /// While the iPhone is hot, has no Wi-Fi or works for its owner, nothing new begins.
    @Test func itBeginsNothingWhileItHasToWait() async throws {
        let server = OwnerStrangersServer(world), kept = Kept(), waits = Locked(false), begunWhileWaiting = Locked(0)
        var ask = try ask(server, kept) { picture, photo in
            if waits.withLock({ $0 }) { begunWhileWaiting.withLock { $0 += 1 } }
            return OwnerStrangersWorld.answer(picture, photo)
        }
        ask.isReady = { while waits.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) } }
        let end = try await ask.run(without: []) { event in
            kept.hear(event)
            if kept.answers.withLock({ $0.count }) == 20 {
                waits.withLock { $0 = true }
                Task { try? await Task.sleep(for: .milliseconds(60)); waits.withLock { $0 = false } }
            }
        }
        #expect(try end == .whole && kept.photos == every)
        #expect(begunWhileWaiting.withLock { $0 } <= 4, "only those that were under way")
    }

    @Test func aFullIphoneEndsIt() async throws {
        struct Full: Error {}
        await #expect(throws: Full.self) { try await ask(OwnerStrangersServer(world), Kept()).run(without: []) { _ in throw Full() } }
    }
}
