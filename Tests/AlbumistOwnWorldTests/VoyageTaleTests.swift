import Foundation
import Testing
@testable import AlbumistVoyage

/// Which photos the first opening of the new start page tells with (A299, parts I to V).
@Suite("What the first opening tells")
struct VoyageTaleTests {
    private typealias Photo = VoyageTale.Photo

    /// A photo of trip `trip`, one trip every hundred days, at a place of its own.
    private func photo(_ trip: Int, _ name: String = "a", worth: Double = 0.5, spot: SIMD2<Double>? = nil, day: Int? = nil, month: Int? = nil) -> Photo {
        Photo(id: "\(trip)-\(name)", trip: trip, day: day ?? 16_000 + trip * 100, spot: spot ?? SIMD2(-40 + Double(trip) * 2, 10), worth: worth,
              month: month ?? trip * 100 / 30 % 12 + 1)
    }

    private let lake = SIMD2(46.694, 12.085)

    private func trips(_ parts: [VoyageTale.Part]) -> [Int] {
        parts.flatMap { part -> [Int] in
            switch part {
            case .calm(let photo), .arrival(let photo): [photo.trip]
            case .quick(let photos): photos.map(\.trip)
            case .again(_, let new, _): [new.trip]
            }
        }
    }

    @Test("It begins at the place it comes back to, and the years pass in between")
    func theTaleComesBack() throws {
        var photos = (0..<30).map { photo($0) }
        photos += [photo(3, "lake", worth: 0.9, spot: lake), photo(20, "lake", worth: 0.8, spot: lake + SIMD2(0.002, 0.002))]
        let tale = try #require(VoyageTale(from: photos, last: photo(30, "last")))
        #expect(tale.parts.first == .calm(photo(3, "lake", worth: 0.9, spot: lake)))
        let pairs = tale.parts.compactMap { part -> [Int]? in
            if case .again(let old, let new, true) = part { [old.trip, new.trip] } else { nil }
        }
        #expect(pairs == [[3, 20]])
        #expect(tale.parts.last == .arrival(photo(30, "last")))
        let order = trips(tale.parts)
        #expect(order == order.sorted() && Set(order).count == order.count, "\(order)")
        #expect(tale.parts.count == 7 && order.count == 1 + VoyageTale.calm + VoyageTale.quick + 1 + VoyageTale.late + 1, "\(tale.parts.count), \(order)")
        #expect(tale.photos.count == order.count && Set(tale.photos.map(\.id)).count == tale.photos.count)
    }

    @Test("A place one lives with is no return, nor one of the same year or a street further")
    func theTaleWithoutAReturn() throws {
        func isSame(_ more: [Photo]) throws -> Bool {
            let tale = try #require(VoyageTale(from: (0..<20).map { photo($0) } + more, last: photo(20, "last")))
            return tale.parts.contains { if case .again(_, _, true) = $0 { true } else { false } }
        }
        #expect(try isSame([photo(2, "x", spot: lake), photo(9, "x", spot: lake)]))
        #expect(try !isSame([photo(2, "x", spot: lake), photo(4, "x", spot: lake)]), "200 days")
        #expect(try !isSame([photo(2, "x", spot: lake), photo(9, "x", spot: lake + SIMD2(0.01, 0))]), "1.1 km")
        #expect(try !isSame((1..<9).map { photo($0, "x", spot: lake) }), "eight trips to the same place")
        #expect(try isSame([photo(2, "x", spot: lake), photo(20, "x", spot: lake)]), "the newest trip may bring one back")
        #expect(try !isSame([photo(2, "x", worth: 0, spot: lake), photo(9, "x", spot: lake)]), "a photo that is not good enough")
    }

    @Test("Never returned anywhere: two memories from different times of the year, and it says so")
    func neverReturned() throws {
        let photos = [photo(0, month: 4), photo(1, month: 5), photo(2, month: 10), photo(3, month: 6)]
        let tale = try #require(VoyageTale(from: photos, last: photo(4, "last")))
        guard case .again(let old, let new, let same)? = tale.parts.first(where: { if case .again = $0 { true } else { false } }) else {
            Issue.record("no pair")
            return
        }
        #expect(!same && old.trip == 0 && new.trip == 2)
        #expect(tale.parts.first == .calm(old))
    }

    @Test("Hardly any trips: no gap and nothing twice", arguments: 0...4)
    func aTaleOfFewPhotos(count: Int) throws {
        #expect(VoyageTale(from: (0..<count).map { photo($0) }, last: nil) == nil)
        let tale = try #require(VoyageTale(from: (0..<count).map { photo($0) }, last: photo(count, "last")))
        #expect(tale.parts.last == .arrival(photo(count, "last")))
        #expect(Set(tale.photos.map(\.trip)) == Set(0...count), "every trip is seen: \(tale.parts)")
        if count < 2 { #expect(tale.parts.count == count + 1) }
        for part in tale.parts { if case .quick(let photos) = part { #expect(photos.count > 1) } }
    }

    @Test("Photos that do not come leave no gap; without the last one there is nothing to tell")
    func aTaleWithoutMissingPhotos() throws {
        var photos = (0..<30).map { photo($0) }
        photos += [photo(3, "lake", worth: 0.9, spot: lake), photo(20, "lake", worth: 0.8, spot: lake)]
        let tale = try #require(VoyageTale(from: photos, last: photo(30, "last")))
        #expect(tale.without([]) == tale && tale.without(["30-last"]) == nil)
        let noNew = try #require(tale.without(["20-lake"])), noOld = try #require(tale.without(["3-lake"]))
        #expect(!noNew.photos.contains { $0.id == "20-lake" } && !noNew.parts.contains { if case .again = $0 { true } else { false } })
        #expect(noOld.parts.contains(.calm(photo(20, "lake", worth: 0.8, spot: lake))) && noOld.parts.count == tale.parts.count - 1)
        #expect(tale.without(Set(tale.photos.map(\.id)).subtracting(["30-last"]))?.parts == [.arrival(photo(30, "last"))])
    }

    @Test("What the tale cannot do without is asked for first, and every photo once")
    func theLastPhotoIsBroughtFirst() throws {
        var photos = (0..<30).map { photo($0) }
        photos += [photo(3, "lake", worth: 0.9, spot: lake), photo(20, "lake", worth: 0.8, spot: lake)]
        let tale = try #require(VoyageTale(from: photos, last: photo(30, "last"))), asked = tale.asBrought.map(\.id)
        #expect(asked.prefix(3) == ["30-last", "3-lake", "20-lake"])
        #expect(asked.count == tale.photos.count && Set(asked) == Set(tale.photos.map(\.id)))
        // Time runs out after three: it still arrives, and the place is found again.
        let left = try #require(tale.without(Set(asked.dropFirst(3))))
        #expect(left.parts.last == .arrival(photo(30, "last")) && Set(left.photos.map(\.id)) == Set(asked.prefix(3)), "\(left.parts)")
        #expect(left.parts.contains { if case .again = $0 { true } else { false } }, "\(left.parts)")
    }

    @Test("Thousands of photos are looked through in a moment, and a broken place is none")
    func aTaleOfManyPhotos() throws {
        let photos = (0..<200).flatMap { trip in
            (0..<60).map { photo(trip, "\($0)", spot: SIMD2(-40 + Double(trip) * 0.4, 10 + Double($0) * 0.01)) }
        } + [photo(3, "x", worth: 0.9, spot: SIMD2(.nan, 8)), photo(90, "x", worth: 0.9, spot: SIMD2(400, 8))]
        let from = ContinuousClock.now
        let tale = try #require(VoyageTale(from: photos, last: photo(200, "last")))
        #expect(ContinuousClock.now - from < .seconds(8), "\(ContinuousClock.now - from)")
        #expect(!tale.parts.contains { if case .again(_, _, true) = $0 { true } else { false } })
    }

    @Test("The same library tells the same, in whatever order its photos come")
    func theTaleIsAlwaysTheSame() {
        let photos = (0..<40).flatMap { trip in ["a", "b", "c"].map { photo(trip, $0, worth: 0.5) } }
        let one = VoyageTale(from: photos, last: photo(40, "last"))
        for turn in [3, 5, 11, 29] {
            let mixed = photos.sorted { ($0.day * turn % 97, $0.id) < ($1.day * turn % 97, $1.id) }
            #expect(VoyageTale(from: mixed, last: photo(40, "last")) == one)
        }
    }

    private func full(_ trips: Int = 60) throws -> VoyageTale {
        let photos = (0..<trips).map { photo($0) } + [photo(3, "lake", worth: 0.9, spot: lake), photo(trips * 2 / 3, "lake", worth: 0.8, spot: lake)]
        return try #require(VoyageTale(from: photos, last: photo(trips, "last")))
    }

    @Test("One photo after the other, never more than one new one in nine tenths of a second, and at the end it stands")
    func theTalesScore() throws {
        let two = try #require(VoyageTale(from: [photo(0)], last: photo(1, "last"))), one = try #require(VoyageTale(from: [], last: photo(0, "last")))
        for tale in [try full(), try full(12), two, one] {
            let score = VoyageTaleScore(tale), scenes = score.scenes
            #expect(score.arrives < 60, "\(score.arrives) s")
            #expect(scenes.first?.from == 0 && scenes.last?.photo == tale.photos.last && scenes.last?.kind == .arrival)
            #expect(scenes.filter(\.isFirst).count == 1 && scenes.first?.isFirst == true)
            // The thread sets out, has the photo, it stands, sinks back and is gone.
            #expect(scenes.allSatisfy { $0.from <= $0.caught && $0.caught < $0.stands && $0.stands < $0.leaves && $0.leaves < $0.gone })
            for (old, new) in zip(scenes, scenes.dropFirst()) {
                #expect(new.from == old.leaves && new.stands - old.stands >= 1 / VoyageTaleScore.fastest - 1e-9, "\(new.stands - old.stands) s")
                #expect(old.photo.trip < new.photo.trip)
            }
            for (number, scene) in scenes.enumerated() {
                #expect(score.scene(at: scene.from) == number && score.scene(at: scene.leaves - 1e-6) == number)
                #expect(scene.isThere(at: scene.caught) == 0 && scene.isThere(at: scene.stands) == 1 && scene.isThere(at: scene.gone) == 0)
                #expect(score.seen(at: scene.stands).contains(number) && !score.seen(at: scene.gone).contains(number))
            }
            #expect(score.scene(at: score.arrives + 9) == scenes.count - 1 && score.scene(at: -1) == 0)
            #expect(score.grown(at: score.grows) == 0 && score.grown(at: score.arrives) == 1 && score.grows > (scenes.last?.stands ?? 99))
            // The start page's words come once its photo stands, and the small words of before are long gone.
            let words = score.arrives - VoyageTaleScore.ahead
            #expect(score.grown(at: words) == 1 && score.words(of: scenes.count - 1, at: words - 2) == 0)
        }
    }

    /// Fetched by the thread, as Fuchs wants it (1.1.2027): it sets out before there is anything of the photo; only the very first hangs on it already.
    @Test("No photo is simply there: the thread runs ahead and has it first")
    func everyPhotoIsFetched() throws {
        let scenes = VoyageTaleScore(try full()).scenes
        #expect(scenes.count > 8 && scenes.dropFirst().allSatisfy { $0.runs > 0.25 && $0.comes >= 0.55 && $0.isThere(at: $0.caught - 0.01) == 0 })
        // The quick ones are quickest in the middle.
        let waits = zip(scenes, scenes.dropFirst()).filter { $0.kind == .quick && $1.kind == .quick }.map { $1.stands - $0.stands }
        #expect(waits.count > 3 && (waits.min() ?? 0) < (waits.first ?? 0) && (waits.min() ?? 0) < (waits.last ?? 0), "\(waits)")
    }

    @Test("Every catch is felt once, when the thread has the photo; the first photo hangs on it already")
    func everyCatchIsFelt() throws {
        let score = VoyageTaleScore(try full()), end = score.arrives
        let felt = stride(from: 0, through: end, by: 1.0 / 60).map(score.caught(by:))
        #expect(felt.first == 0 && felt.last == score.scenes.count - 1)
        #expect(zip(felt, felt.dropFirst()).allSatisfy { $1 == $0 || $1 == $0 + 1 }, "two at once, or one is taken back")
        for (number, scene) in score.scenes.enumerated().dropFirst() {
            #expect(score.caught(by: scene.caught - 0.01) == number - 1 && score.caught(by: scene.caught + 0.01) == number)
        }
    }

    @Test("Never two names at once, every word with its own photo, and never a blink between the years")
    func theTalesWords() throws {
        let score = VoyageTaleScore(try full()), again = try #require(score.again), scenes = score.scenes
        #expect(scenes[again.scene].photo.trip == 40 && scenes[again.scene].kind == .again(old: photo(3, "lake", worth: 0.9, spot: lake), isSamePlace: true))
        #expect(score.words(of: again.scene, at: again.stands + 1) == 1 && abs(again.until - again.stands - VoyageTaleScore.pause) < 1e-9)
        for step in 0...Int(score.arrives * 30) {
            let time = Double(step) / 30, seen = scenes.indices.filter { score.words(of: $0, at: time) > 0.01 }
            #expect(seen.count <= 2, "\(time) s: \(seen)")
            // Two at once only from year to year.
            if seen.count == 2 { #expect(seen.allSatisfy { scenes[$0].kind == .quick }, "\(time) s: \(seen)") }
            #expect(seen.allSatisfy { score.seen(at: time).contains($0) }, "\(time) s: words without their photo")
        }
        // The next thread runs up where they stood: they have gone before its tip is there.
        let looped = scenes.indices.filter { scenes[$0].isLooped }
        #expect(looped.count > 1 && looped.allSatisfy { score.words(of: $0, at: scenes[$0].leaves + 0.2) < 0.01 && scenes[$0 + 1].hangs > 0 },
                "\(looped): \(looped.map { score.words(of: $0, at: scenes[$0].leaves + 0.2) })")
        for (number, scene) in scenes.enumerated() {
            // It can be read.
            let long = Double((0...Int(score.arrives * 30)).count { score.words(of: number, at: Double($0) / 30) > 0.9 }) / 30
            #expect(long > (scene.kind == .quick ? 0.35 : scene.kind == .arrival ? 0.9 : 1.1), "the words of \(number) stand only \(long) s")
            guard number > 0, scene.kind == .quick, scenes[number - 1].kind == .quick else { continue }
            for part in stride(from: -0.1, through: 0.5, by: 0.05) {
                let time = scene.from + part
                #expect(score.words(of: number - 1, at: time) + score.words(of: number, at: time) > 0.45, "a blink at \(time) s")
            }
        }
        #expect(score.words(of: 99, at: 1) == 0 && score.words(of: -1, at: 1) == 0)
        #expect(VoyageTaleScore.shows(after: 0) == 0 && VoyageTaleScore.shows(after: 3) == 1 && VoyageTaleScore.shows(after: VoyageTaleScore.pause) == 0)
    }
}
