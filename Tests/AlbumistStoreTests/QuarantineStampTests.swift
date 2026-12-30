import Foundation
import Testing
@testable import AlbumistStore

/// The names of the databases set aside, which the start compares in the background (finding Z797).
@Suite("The time in the name of a database set aside")
struct QuarantineStampTests {
    @Test func theNameIsTheTimeInMilliseconds() {
        #expect(AlbumistStore.quarantineStamp(Date(timeIntervalSince1970: 1_798_594_200.0194)) == "2026-12-30T01-30-00.019Z")
        #expect(AlbumistStore.quarantineStamp(Date(timeIntervalSince1970: 1_709_164_800)) == "2024-02-29T00-00-00.000Z")
    }

    /// Folders of earlier versions carry the formatter's names: the same but for the last millisecond, which it rounds.
    @Test func theNamesOfEarlierVersionsAreTheSame() throws {
        let earlier = ISO8601DateFormatter()
        earlier.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var last = ""
        for step in 0..<2_000 {
            // Every 20 hours and a bit, over four and a half years with a leap day.
            let date = Date(timeIntervalSince1970: 1_700_000_000 + Double(step) * 72_061.25), stamp = AlbumistStore.quarantineStamp(date)
            #expect(stamp == earlier.string(from: date).replacingOccurrences(of: ":", with: "-"))
            #expect(last < stamp)
            last = stamp
        }
    }
}
