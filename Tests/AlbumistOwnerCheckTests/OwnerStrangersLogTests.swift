import Foundation
import Testing
@testable import AlbumistOwnerCheck

/// When the check of the strangers' libraries waits, and what it writes down of its work (A243).
@Suite("Owner strangers: waits and log")
struct OwnerStrangersLogTests {
    private static let resting = OwnerStrangersWait.Iphone(battery: 0.8, isOnPower: true)

    @Test func itAlwaysComesLast() {
        #expect(OwnerStrangersWait(Self.resting, left: 5_677) == nil)
        func with(_ change: (inout OwnerStrangersWait.Iphone) -> Void, left: Int = 5_677) -> OwnerStrangersWait? {
            var iphone = Self.resting
            change(&iphone)
            return OwnerStrangersWait(iphone, left: left)
        }
        #expect(with { $0.analyses = true } == .ownPhotos)
        #expect(with { ($0.analyses, $0.isChecked, $0.isHot) = (true, true, true) } == .ownPhotos)
        #expect(with { $0.isChecked = true } == .selfTest)
        #expect(with { $0.savesPower = true } == .lowPowerMode)
        #expect(with { $0.isHot = true } == .warmth)
        #expect(with { $0.isShort = true } == .memory && with { ($0.isShort, $0.isHot) = (true, true) } == .warmth)
        #expect(with { $0.isOnWiFi = false } == .wifi)
        // The pictures are all there: working them out needs no internet.
        #expect(with({ $0.isOnWiFi = false }, left: 0) == nil)
    }

    /// The trial with 200 photos goes on the battery too, all of them only on power.
    @Test func manyPhotosNeedPower() {
        func on(battery: Double?, power: Bool?, left: Int) -> OwnerStrangersWait? { OwnerStrangersWait(.init(battery: battery, isOnPower: power), left: left) }
        #expect(on(battery: 0.9, power: false, left: 200) == nil && on(battery: 0.9, power: false, left: 500) == nil)
        #expect(on(battery: 0.9, power: false, left: 501) == .power)
        #expect(on(battery: 0.29, power: false, left: 200) == .battery && on(battery: 0.3, power: false, left: 200) == nil)
        #expect(on(battery: 0.1, power: true, left: 5_677) == nil)
        #expect(on(battery: nil, power: nil, left: 5_677) == nil, "the simulator says neither")
    }

    @Test func eachPlaceIsAStretch() {
        let begun = Date(timeIntervalSince1970: 1_798_000_000)
        var log = OwnerStrangersLog()
        for second in 0...20 {
            log.goes(on: .front, begun + Double(second), battery: 0.8 - Double(second) / 1_000, warmth: second == 7 ? 1 : 0)
            log.answered()
        }
        log.loaded(5_000)
        log.goes(on: .behind, begun + 22, battery: 0.78, warmth: 0)
        log.answered()
        log.goes(on: .behind, begun + 40, battery: 0.77, warmth: 2)
        log.ends("whole", begun + 41)
        #expect(log.stretches == [
            .init(place: .front, began: begun, seconds: 22, photos: 21, bytes: 5_000, battery: [0.8, 0.78], warmest: 1, end: "behind"),
            .init(place: .behind, began: begun + 22, seconds: 19, photos: 1, battery: [0.78, 0.77], warmest: 2, end: "whole"),
        ])
    }

    /// iOS holds the app and lets it go on hours later: the time between is no work.
    @Test func aLongSilenceIsNoWork() {
        let begun = Date(timeIntervalSince1970: 1_798_000_000)
        var log = OwnerStrangersLog()
        log.goes(on: .behind, begun)
        log.goes(on: .behind, begun + 12)
        log.answered()
        log.goes(on: .behind, begun + 7_200)
        log.answered()
        log.ends("ownPhotos", begun + 7_205)
        #expect(log.stretches.map(\.seconds) == [12, 5] && log.stretches.map(\.end) == [OwnerStrangersStretch.held, "ownPhotos"])
        #expect(log.stretches.map(\.photos) == [1, 1] && log.stretches.allSatisfy { $0.battery == nil })
        // Held, and then nothing goes on: what it says last counts only until it fell silent.
        log.goes(on: .night, begun + 8_000)
        log.ends("offline", begun + 9_000)
        #expect(log.stretches.last == .init(place: .night, began: begun + 8_000, end: "offline"))
    }

    @Test func aWaitIsNoWorkAndTheLogGoesOn() {
        let begun = Date(timeIntervalSince1970: 1_798_000_000)
        var log = OwnerStrangersLog([.init(place: .front, began: begun - 900, seconds: 60, photos: 80, end: "paused")])
        // Nothing runs: neither a photo nor an end is noted.
        log.answered()
        log.loaded(7)
        log.ends("warmth", begun)
        #expect(log.stretches.count == 1 && log.stretches[0].photos == 80 && log.stretches[0].bytes == 0)
        log.goes(on: .front, begun)
        log.ends("warmth", begun + 3)
        log.goes(on: .front, begun + 300)
        // The clock is set back meanwhile.
        log.goes(on: .front, begun + 200)
        #expect(log.stretches.map(\.seconds) == [60, 3, 0] && log.stretches.last?.end == nil)
    }
}
