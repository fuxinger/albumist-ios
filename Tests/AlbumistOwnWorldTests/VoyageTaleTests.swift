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
    func theReturn() throws {
        var photos = (0..<30).map { photo($0) }
        photos += [photo(3, "lake", worth: 0.9, spot: lake), photo(20, "lake", worth: 0.8, spot: lake + SIMD2(0.002, 0.002))]
        let tale = try #require(VoyageTale(from: photos, last: photo(30, "last")))
        #expect(tale.parts.first == .calm(photo(3, "lake", worth: 0.9, spot: lake)))
        let pairs = tale.parts.compactMap { part -> (Int, Int, Bool)? in
            if case .again(let old, let new, let same) = part { (old.trip, new.trip, same) } else { nil }
        }
        #expect(pairs.count == 1 && pairs[0] == (3, 20, true))
        #expect(tale.parts.last == .arrival(photo(30, "last")))
        let order = trips(tale.parts)
        #expect(order == order.sorted() && Set(order).count == order.count, "\(order)")
        #expect(tale.parts.count == 7 && order.count == 1 + VoyageTale.calm + VoyageTale.quick + 1 + VoyageTale.late + 1, "\(tale.parts.count), \(order)")
        #expect(tale.photos.count == order.count && Set(tale.photos.map(\.id)).count == tale.photos.count)
    }

    @Test("A place one lives with is no return, nor one of the same year or a street further")
    func noReturn() throws {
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
    func few(count: Int) throws {
        #expect(VoyageTale(from: (0..<count).map { photo($0) }, last: nil) == nil)
        let tale = try #require(VoyageTale(from: (0..<count).map { photo($0) }, last: photo(count, "last")))
        #expect(tale.parts.last == .arrival(photo(count, "last")))
        #expect(Set(tale.photos.map(\.trip)) == Set(0...count), "every trip is seen: \(tale.parts)")
        if count < 2 { #expect(tale.parts.count == count + 1) }
        for part in tale.parts { if case .quick(let photos) = part { #expect(photos.count > 1) } }
    }

    @Test("Photos that do not come leave no gap; without the last one there is nothing to tell")
    func missing() throws {
        var photos = (0..<30).map { photo($0) }
        photos += [photo(3, "lake", worth: 0.9, spot: lake), photo(20, "lake", worth: 0.8, spot: lake)]
        let tale = try #require(VoyageTale(from: photos, last: photo(30, "last")))
        #expect(tale.without([]) == tale && tale.without(["30-last"]) == nil)
        let noNew = try #require(tale.without(["20-lake"])), noOld = try #require(tale.without(["3-lake"]))
        #expect(!noNew.photos.contains { $0.id == "20-lake" } && !noNew.parts.contains { if case .again = $0 { true } else { false } })
        #expect(noOld.parts.contains(.calm(photo(20, "lake", worth: 0.8, spot: lake))) && noOld.parts.count == tale.parts.count - 1)
        #expect(tale.without(Set(tale.photos.map(\.id)).subtracting(["30-last"]))?.parts == [.arrival(photo(30, "last"))])
    }

    @Test("Thousands of photos are looked through in a moment, and a broken place is none")
    func many() throws {
        let photos = (0..<200).flatMap { trip in
            (0..<60).map { photo(trip, "\($0)", spot: SIMD2(-40 + Double(trip) * 0.4, 10 + Double($0) * 0.01)) }
        } + [photo(3, "x", worth: 0.9, spot: SIMD2(.nan, 8)), photo(90, "x", worth: 0.9, spot: SIMD2(400, 8))]
        let from = ContinuousClock.now
        let tale = try #require(VoyageTale(from: photos, last: photo(200, "last")))
        #expect(ContinuousClock.now - from < .seconds(8), "\(ContinuousClock.now - from)")
        #expect(!tale.parts.contains { if case .again(_, _, true) = $0 { true } else { false } })
    }

    @Test("The same library tells the same, in whatever order its photos come")
    func sameEachTime() {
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

    @Test("The thread never runs back, never rushes, and stands where there is something to read")
    func score() throws {
        let two = try #require(VoyageTale(from: [photo(0)], last: photo(1, "last"))), one = try #require(VoyageTale(from: [], last: photo(0, "last")))
        for tale in [try full(), try full(12), two, one] {
            let score = VoyageTaleScore(tale)
            #expect(score.pages.last == tale.photos.last && score.arrives < 55, "\(score.arrives) s")
            var last = -1e-9, quickest = 0.0
            for step in 0...Int(score.arrives * 60) + 60 {
                let place = score.place(at: Double(step) / 60)
                #expect(place >= last - 1e-9, "it runs back at \(Double(step) / 60) s")
                if step > 0 { quickest = max(quickest, (place - last) * 60) }
                last = place
            }
            #expect(last == Double(score.pages.count - 1) && quickest < 2.45, "\(quickest) photos a second")
        }
    }

    @Test("Words stand only over a photo that stands")
    func words() throws {
        let score = VoyageTaleScore(try full()), again = try #require(score.again), returns = try #require(score.returns)
        #expect(score.pages[again.page].trip == 40 && again.old.trip == 3 && again.isSamePlace)
        #expect(score.place(at: returns) == Double(again.page) && score.place(at: returns + VoyageTaleScore.pause) == Double(again.page))
        #expect(score.words(of: again.page, at: returns + 1) == 1 && score.words(of: 0, at: 2) == 1)
        for step in 0...Int(score.arrives * 20) {
            let time = Double(step) / 20, place = score.place(at: time), seen = score.pages.indices.filter { score.words(of: $0, at: time) > 0.01 }
            #expect(seen.count <= 1, "\(time) s: \(seen)")
            if let page = seen.first { #expect(abs(place - Double(page)) < 0.12, "\(time) s: words of \(page) at \(place)") }
            #expect((0...1).contains(score.distance(at: time)))
        }
        #expect(score.distance(at: 2) == 0 && score.distance(at: score.arrives) < 1e-9)
    }
}
