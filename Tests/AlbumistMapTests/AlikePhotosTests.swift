import Foundation
import Synchronization
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// E30-117: of photos that show almost the same, taken a moment apart, the film shows only the best. The prints are numbers here
/// (the distance is their difference); what Apple's prints say was measured (A180) and is proven on a Mac (`AlikePhotosFinderTests`).
@Suite("Trip film: almost the same photos")
struct AlikePhotosTests {
    static let start = Date(timeIntervalSince1970: 1_757_678_400)

    /// What was asked for, over all rounds.
    final class Asked: Sendable {
        private let ids = Locked<[AssetID]>([])
        var all: [AssetID] { ids.withLock { $0 } }
        func add(_ new: [AssetID]) { ids.withLock { $0 += new } }
    }

    struct Photo {
        var id: AssetID
        var second: Double?
        var print: Double?
    }

    /// `photos`: the best first; `showing` of them at a time.
    static func found(_ photos: [Photo], showing: Int = 100, asked: Asked = Asked()) async -> AlikePhotos.Found {
        let byID = Dictionary(uniqueKeysWithValues: photos.map { ($0.id, $0) }), pool = photos.map(\.id)
        return await AlikePhotos.leftOut(
            pool: pool, taken: { byID[$0]?.second.map(start.addingTimeInterval) },
            shown: { left in Array(pool.filter { !left.contains($0) }.prefix(showing)) },
            prints: { ids in
                asked.add(ids)
                return ids.reduce(into: [AssetID: Double]()) { $0[$1] = byID[$1]?.print }
            },
            apart: { abs($0 - $1) }
        )
    }

    @Test("0.39 apart is the same photo, the better one stays; 0.41 apart are two")
    func limit() async {
        #expect(await Self.found([Photo(id: "a", second: 10, print: 0), Photo(id: "b", second: 0, print: 0.39)]).leftOut == ["b"])
        #expect(await Self.found([Photo(id: "a", second: 0, print: 0), Photo(id: "b", second: 10, print: 0.41)]).leftOut.isEmpty)
    }

    @Test("The same view three minutes later is the same moment, any longer another")
    func moment() async {
        #expect(await Self.found([Photo(id: "a", second: 0, print: 0), Photo(id: "b", second: 180, print: 0)]).leftOut == ["b"])
        let asked = Asked()
        #expect(await Self.found([Photo(id: "a", second: 0, print: 0), Photo(id: "b", second: 181, print: 0)], asked: asked).leftOut.isEmpty)
        #expect(asked.all.isEmpty, "no photo is looked at that has no other near it")
    }

    @Test("Three in a chain: the middle one goes, the third stays because it differs from the first")
    func chain() async {
        let photos = [Photo(id: "a", second: 0, print: 0), Photo(id: "b", second: 5, print: 0.3), Photo(id: "c", second: 10, print: 0.6)]
        #expect(await Self.found(photos).leftOut == ["b"])
        // The middle one is the best: both others are the same as it.
        #expect(await Self.found([photos[1], photos[0], photos[2]]).leftOut == ["a", "c"])
    }

    @Test("A photo without a print or without a date is the same as none")
    func missing() async {
        let found = await Self.found([Photo(id: "a", second: 0, print: 0), Photo(id: "b", second: 0, print: nil)])
        #expect(found.leftOut.isEmpty && found.asked == 2 && found.missing == 1)
        #expect(await Self.found([Photo(id: "a", second: nil, print: 0), Photo(id: "b", second: nil, print: 0)]).asked == 0)
        #expect(await Self.found([]).asked == 0)
    }

    @Test("A burst of sixty at a stop that shows three: one stays, and what follows it is shown")
    func burst() async {
        let burst = (0..<60).map { Photo(id: AssetID("burst\($0)"), second: Double($0), print: Double($0) * 0.001) }
        let others = (0..<5).map { Photo(id: AssetID("other\($0)"), second: 3_600 * Double($0 + 1), print: 5 + Double($0)) }
        let found = await Self.found(burst + others, showing: 3)
        #expect(found.leftOut.count == 59 && !found.leftOut.contains("burst0"))
        #expect(found.asked == 60 && found.asked <= AlikePhotos.most)
    }

    @Test("Never more photos looked at than the limit, and each left out has a better one that stays")
    func limits() async {
        var random = SplitMix64(seed: 180)
        for round in 0..<60 {
            let photos = (0..<Int(random.next() % 400)).map { index in
                Photo(id: AssetID("p\(index)"), second: Double(random.next() % 6_000), print: random.nextUnit() * 4)
            }
            let asked = Asked()
            let found = await Self.found(photos, showing: 1 + Int(random.next() % 40), asked: asked)
            #expect(asked.all.count == Set(asked.all).count && asked.all.count <= AlikePhotos.most && found.asked == asked.all.count, "round \(round)")
            for (index, photo) in photos.enumerated() where found.leftOut.contains(photo.id) {
                let better = photos[..<index].contains { other in
                    guard !found.leftOut.contains(other.id), let a = other.print, let b = photo.print,
                          let first = other.second, let second = photo.second else { return false }
                    return abs(a - b) <= AlikePhotos.distance && abs(first - second) <= AlikePhotos.within
                }
                #expect(better, "round \(round): \(photo.id.rawValue)")
            }
        }
    }

    // MARK: In the film

    /// Prints by the photo's name: "a-0", "a-1", … of the same `group` are the same.
    static func prints(group: @escaping @Sendable (String) -> Double) -> ([AssetID]) async -> [AssetID: Double] {
        { ids in Dictionary(uniqueKeysWithValues: ids.map { ($0, group($0.rawValue)) }) }
    }

    @Test("The diagnostic report counts them, without a photo's name")
    func reportLine() async {
        let found = await Self.found([Photo(id: "a", second: 0, print: 1), Photo(id: "b", second: 5, print: 1.1), Photo(id: "c", second: 9, print: nil)])
        #expect(found.line(milliseconds: 412) == "map film photos of the same: looked at 3, without a print 1, left out 1, 412 ms, "
                + "pairs apart to 0.2: 1, to 0.4: 0, to 0.6: 0, to 0.8: 0, more: 0")
    }

    @Test("The film shows each motif once; stops, route and counts stay; the trip keeps every photo")
    func inTheFilm() async {
        let places = FilmJourneyTests.tuscany
        let geometry = PlaybackFixture.geometry((0..<3).map { (places[$0], $0) }), id = geometry.id
        // Twelve photos a place, ten seconds apart, always four in a row of the same.
        let facts = (0..<3).flatMap { FilmJourneyTests.facts("p\($0)", 12, at: places[$0], day: $0, trip: id, beauty: 0.4, minutes: 1.0 / 6) }
        var photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true)
        let before = FilmJourney(geometry: geometry, photos: photos, choices: 3)
        let motif: @Sendable (String) -> Double = { name in
            let parts = name.dropFirst().split(separator: "-").compactMap { Double($0) }
            return parts[0] * 100 + (parts[1] / 4).rounded(.down)
        }
        let found = await photos.alikeInFilm(geometry: geometry, choices: 3, prints: Self.prints(group: motif), apart: { abs($0 - $1) })
        photos.alike = found.leftOut
        let after = FilmJourney(geometry: geometry, photos: photos, choices: 3)
        #expect(after.direction.stops == before.direction.stops && after.direction.placeCount == before.direction.placeCount)
        for stop in after.best.indices {
            #expect(Set(after.best[stop].map { motif($0.rawValue) }).count == 3, "stop \(stop): \(after.best[stop])")
        }
        let shown = Set(after.shownPhotos)
        #expect(Set(shown.map { motif($0.rawValue) }).count == shown.count)
        #expect(photos.all.count == 36 && photos.film.count == 36)
    }

    @Test("A stop whose only photos are the same as the stop's before still shows one of its own")
    func nothingElse() async {
        let places = FilmJourneyTests.tuscany
        let geometry = PlaybackFixture.geometry((0..<3).map { (places[$0], $0) }), id = geometry.id
        var facts = FilmJourneyTests.facts("a", 3, at: places[0], day: 0, trip: id, minutes: 0.1)
        facts += FilmJourneyTests.facts("b", 3, at: places[1], day: 0, trip: id, beauty: 0.05, minutes: 0.1)
        facts += FilmJourneyTests.facts("c", 3, at: places[2], day: 2, trip: id, minutes: 60)
        var photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true)
        photos.alike = await photos.alikeInFilm(geometry: geometry, choices: 3, prints: Self.prints { $0.hasPrefix("c") ? 9 : 0 },
                                                apart: { abs($0 - $1) }).leftOut
        let journey = FilmJourney(geometry: geometry, photos: photos, choices: 3)
        for (stop, place) in journey.direction.stops.enumerated() {
            #expect(!journey.best[stop].isEmpty)
            #expect(journey.best[stop].allSatisfy { photos.byPlace[place].contains($0) })
        }
        #expect(journey.best[0].count == 1)
    }

    @Test("The story of a place leaves them out too, in the order they were taken")
    func inTheStory() async {
        let places = FilmJourneyTests.tuscany
        let geometry = PlaybackFixture.geometry([(places[0], 0)])
        let facts = FilmJourneyTests.facts("a", 9, at: places[0], day: 0, trip: geometry.id, beauty: 0.4, minutes: 0.1)
        var photos = TripPhotos.collect(geometry: geometry, facts: facts)
        let taken = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0.asset.creationDate) })
        let group: @Sendable (String) -> Double = { name in ((Double(name.dropFirst(2)) ?? 0) / 3).rounded(.down) }
        photos.alike = await photos.alikeInStory(ofPlaces: nil, taken: { taken[$0] ?? nil }, prints: Self.prints(group: group),
                                                 apart: { abs($0 - $1) }).leftOut
        #expect(photos.story(ofPlaces: nil).map { group($0.rawValue) } == [0, 1, 2])
        #expect(photos.story(ofPlaces: nil).first == "a-0")
    }

    // MARK: The tap waits for it

    @Test("What is found in time is the answer")
    func inTime() async {
        let found = await AlikePhotos.inTime(.seconds(600)) {
            await Self.found([Photo(id: "a", second: 0, print: 0), Photo(id: "b", second: 5, print: 0.1), Photo(id: "c", second: 9, print: nil)])
        }
        #expect(found.leftOut == ["b"] && found.missing == 1 && !found.isLate && !found.isWhole)
        #expect(await AlikePhotos.inTime(.seconds(600)) { AlikePhotos.Found() }.isWhole)
    }

    /// Z537: whatever Vision holds up, the search itself or being told to stop. Not how long it took (a busy machine wakes a test late),
    /// but that the tap went on although nothing ever came back.
    @Test("The tap goes on at the limit although the search never comes back and stopping it takes long", .timeLimit(.minutes(10)))
    func stuck() async {
        let (never, release) = AsyncStream.makeStream(of: Void.self)
        let stopping = DispatchSemaphore(value: 0), stoppedLong = Locked(false)
        let found = await AlikePhotos.inTime(.milliseconds(50)) {
            await withTaskCancellationHandler {
                await Task.detached { for await _ in never {} }.value
            } onCancel: {
                // Held until the tap has gone on (below); if the tap waited for this, nobody would let go. Five minutes, because the test
                // itself waits for a thread of the pool beside the whole suite, half a minute and more.
                if stopping.wait(timeout: .now() + 300) == .timedOut { stoppedLong.withLock { $0 = true } }
            }
            return AlikePhotos.Found()
        }
        #expect(found.isLate && !found.isWhole && found.leftOut.isEmpty)
        #expect(!stoppedLong.withLock { $0 }, "the tap waited until the search had stopped")
        #expect(found.line(milliseconds: 1_003) == "map film photos of the same: not known in time, 1003 ms")
        stopping.signal()
        release.finish()
    }

    /// Set once, by any thread; its lock is one Thread Sanitizer knows.
    private final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false

        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }

    /// Z537: as Vision does while it loads for the first time. The threads are held until the tap has gone on; if it needed one of them,
    /// nobody would let go before the time runs out.
    @Test("The tap goes on at the limit although every thread of Swift's shared pool is held", .timeLimit(.minutes(5))) @MainActor
    func poolHeld() async {
        // `Flag`, not `Mutex`: Thread Sanitizer cannot see the lock of Swift's own library on Linux and took the two threads that
        // hold it one after the other for a data race (night run 51699489425, Z583).
        let goesOn = Flag(), poolIsFree = Flag()
        for priority in [TaskPriority.userInitiated, .medium] {
            for _ in 0..<(ProcessInfo.processInfo.activeProcessorCount * 2) {
                Task.detached(priority: priority) {
                    // Not asleep: Linux gives the pool another thread for one that sleeps.
                    let end = ContinuousClock.now + .seconds(20)
                    while !goesOn.isSet, ContinuousClock.now < end {}
                }
            }
            Task.detached(priority: priority) { poolIsFree.set() }
        }
        let found = await AlikePhotos.inTime(.milliseconds(50)) { AlikePhotos.Found() }
        #expect(!poolIsFree.isSet, "the tap went on only when the pool had a thread again")
        goesOn.set()
        #expect(found.isLate)
    }

    @Test("A trip of 50,000 photos at 300 places: the search itself in a fraction of a second")
    func longTripQuickly() async {
        let (geometry, photos) = FilmJourneyWorkTests.longTrip(places: 300, photos: 50_000, atOnePlace: 3_000)
        let clock = ContinuousClock(), began = clock.now
        let found = await photos.alikeInFilm(geometry: geometry, choices: 3, prints: Self.prints { _ in 0 }, apart: { abs($0 - $1) })
        let took = clock.now - began
        #expect(found.asked <= AlikePhotos.most)
        #expect(TimingLimit.holds(took, under: .seconds(8), "looking for the same photos among 50,000"), "\(took), \(found.asked) asked")
    }
}
