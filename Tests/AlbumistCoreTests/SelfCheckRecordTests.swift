import Foundation
import Testing
@testable import AlbumistCore

/// A157: what the self-check keeps, and the lines of the diagnostic report made from it.
struct SelfCheckRecordTests {
    static func pass(_ build: String, photos: Int = 100) -> SelfCheckRecord.Pass { .init(build: build, photos: photos, seconds: 0.25) }

    /// A pass that looked at every kind of the day and found `counts`.
    static func findings(_ counts: [SelfCheckKind: Int] = [:]) -> SelfCheckFindings {
        var found = SelfCheckFindings()
        for kind in SelfCheckKind.allCases where !kind.isAtNight { found.note(kind, count: counts[kind] ?? 0) }
        return found
    }

    // MARK: The kinds

    /// Codes, texts and examples are there once each; the letter of a code says what a number means.
    @Test func everyKindHasItsOwnCodeTextAndExample() {
        let kinds = SelfCheckKind.allCases
        #expect(kinds.count == 31)
        #expect(Set(kinds.map(\.rawValue)).count == kinds.count)
        #expect(Set(kinds.map(\.reportText)).count == kinds.count)
        #expect(Set(kinds.map(\.example)).count == kinds.count)
        #expect(kinds.allSatisfy { $0.isSuspicion == $0.rawValue.hasPrefix("V") && $0.isAtNight == ($0.rawValue.hasPrefix("N") || $0.rawValue == "V5") })
        #expect(kinds.filter { !$0.isSuspicion && !$0.isAtNight }.allSatisfy { $0.rawValue.hasPrefix("S") })
    }

    // MARK: The findings

    @Test func aFindingCountsEachSuggestionOnce() {
        let a = AlbumistID("a"), b = AlbumistID("b")
        var found = SelfCheckFindings()
        found.note(.tripWithoutAlbum, at: [b, a, b])
        #expect(found.counts[.tripWithoutAlbum] == 2 && found.subjects[.tripWithoutAlbum] == [b, a])
        found.note(.secondRunDiffers, at: [a], count: 3)
        #expect(found.counts[.secondRunDiffers] == 3 && found.subjects[.secondRunDiffers] == [a])
        found.note(.sortedListDiffers, count: -1)
        #expect(found.counts[.sortedListDiffers] == 0)
        found.skip([.tripWithoutAlbum], .tripsOff)
        #expect(found.counts[.tripWithoutAlbum] == nil && found.subjects[.tripWithoutAlbum] == nil && found.skipped[.tripWithoutAlbum] == .tripsOff)
        found.note(.tripWithoutAlbum, at: [])
        #expect(found.counts[.tripWithoutAlbum] == 0 && found.skipped[.tripWithoutAlbum] == nil)
    }

    // MARK: The record

    @Test func theRecordKeepsTheLastFiveBuildsAndSinceWhen() {
        var record = SelfCheckRecord()
        for (build, count) in [("1", 0), ("2", 3), ("3", 0), ("4", 2), ("5", 2), ("6", 1)] {
            record.add(Self.findings([.tripWithoutAlbum: 9]), pass: Self.pass(build))
            record.add(Self.findings([.tripWithoutAlbum: count]), pass: Self.pass(build))
        }
        let entry = record[.tripWithoutAlbum]
        #expect(entry.builds.map(\.build) == ["2", "3", "4", "5", "6"] && entry.builds.map(\.count) == [3, 0, 2, 2, 1])
        #expect(entry.count == 1 && entry.most == 9 && entry.sinceBuild == "2")
        var clean = SelfCheckRecord()
        for (build, count) in [("1", 1), ("2", 0), ("3", 1), ("4", 1)] { clean.add(Self.findings([.sameNameTwice: count]), pass: Self.pass(build)) }
        #expect(clean[.sameNameTwice].sinceBuild == "3")
        clean.add(Self.findings(), pass: Self.pass("5"))
        #expect(clean[.sameNameTwice].sinceBuild == nil && clean[.sameNameTwice].count == 0)
        #expect(clean.found(.rule).isEmpty)
    }

    /// A kind that was not checked keeps its last number and never reads as 0; a pass of the day leaves the night's kinds.
    @Test func whatWasNotCheckedIsNeverZero() {
        var record = SelfCheckRecord()
        record.add(Self.findings([.tripWithoutAlbum: 2]), pass: Self.pass("1"))
        var off = Self.findings()
        off.skip([.tripWithoutAlbum, .tripAlbumLacksPhotos], .tripsOff)
        record.add(off, pass: Self.pass("2"))
        #expect(record[.tripWithoutAlbum].count == 2 && record[.tripWithoutAlbum].skipped == .tripsOff)
        #expect(record[.tripsChangeWithMidnight].count == nil && record.atNight == nil)
        let lines = record.reportLines
        #expect(lines.contains { $0.hasPrefix("self-check 0 found: ") && !$0.contains("S1a") && !$0.contains("S1c") && !$0.contains("N1") })
        #expect(lines.contains("self-check not checked last time (trips are off): S1a (2 in build 1) S1c (0 in build 1)"))
        #expect(lines.contains("self-check never checked: N1 N2a N2b N2c V5"))
        var night = SelfCheckFindings()
        night.note(.tripsChangeWithMidnight, count: 0)
        night.skip([.tripsChangeInAnotherWorld], .stopped)
        record.add(night, pass: Self.pass("2"), atNight: true)
        #expect(record.atNight?.build == "2" && record.afterRun?.build == "2" && record[.tripWithoutAlbum].count == 2)
        #expect(record.reportLines.contains("self-check not checked last time (stopped): N2a"))
        #expect(record.reportLines.contains("self-check never checked: N2b N2c V5"))
    }

    /// The line of a finding, word for word.
    @Test func theLineOfAFinding() {
        var record = SelfCheckRecord()
        #expect(record.reportLines == ["self-check not done yet"])
        record.add(Self.findings([.tripWithoutAlbum: 1]), pass: Self.pass("1.0 (101)"))
        record.add(Self.findings([.tripWithoutAlbum: 3, .jumpOnOneDay: 2]), pass: Self.pass("1.0 (102)", photos: 5_000))
        record.add(Self.findings([.tripWithoutAlbum: 2, .jumpOnOneDay: 2]), pass: Self.pass("1.0 (102)", photos: 5_001))
        let lines = record.reportLines
        #expect(lines.first == "self-check build 1.0 (102), 5001 photos in 250 ms; at night not yet")
        #expect(lines.contains("self-check S1a FAULT: 2 trips without a suggestion or an album that stands for them, 3 before in this build, "
            + "since build 1.0 (101) (1.0 (101): 1, 1.0 (102): 3). "
            + "Made-up example: a trip of 10 photos on 2 days that is in no list of suggestions"))
        #expect(lines.contains("self-check V1 suspicious: 2 day trips no one can have reached from their photos at home, "
            + "since build 1.0 (102) (1.0 (101): 0, 1.0 (102): 2). "
            + "Made-up example: at home at 12:00, 1,000 km away at 12:05, at home at 12:20"))
    }

    /// Fuchs 22.12.2026 (E30-106 point 9): kind, number and a made-up example, nothing else. Whatever the record holds, every
    /// line is made of the constant texts, numbers and builds; the suggestions a finding is at are in no line.
    @Test func theReportHoldsNothingOfTheLibrary() {
        var record = SelfCheckRecord(), found = SelfCheckFindings()
        let secrets = ["Zanzibar mit Quendoline", "48.137154", "asset-QX7", "Reisen › Tansania"]
        for (i, kind) in SelfCheckKind.allCases.enumerated() { found.note(kind, at: secrets.map { AlbumistID("\($0)\(i)") }) }
        record.add(found, pass: Self.pass("7"))
        record.add(found, pass: Self.pass("7"), atNight: true)
        let lines = record.reportLines, text = lines.joined(separator: "\n")
        #expect(secrets.allSatisfy { !text.contains($0) })
        #expect(lines.count == SelfCheckKind.allCases.count + 1)
        for kind in SelfCheckKind.allCases {
            let label = kind.isSuspicion ? "suspicious" : "FAULT"
            #expect(lines.contains("self-check \(kind.rawValue) \(label): 4 \(kind.reportText), since build 7. Made-up example: \(kind.example)"))
        }
    }

    // MARK: Stored

    @Test func theRecordSurvivesTheDatabase() throws {
        var record = SelfCheckRecord(), found = Self.findings([.photosInTwoTrips: 2])
        found.note(.photosInTwoTrips, at: [AlbumistID("a"), AlbumistID("b")])
        record.add(found, pass: Self.pass("3"))
        #expect(try JSONDecoder().decode(SelfCheckRecord.self, from: JSONEncoder().encode(record)) == record)
    }

    /// A record of a later build with a kind and a reason this one does not know: the rest stays readable.
    @Test func aRecordOfALaterBuildIsReadAsFarAsItGoes() throws {
        let later = #"{"entries":{"S1a":{"builds":[{"build":"9","count":2,"most":4}],"subjects":["a"]},"Z9":{"builds":[],"subjects":[]},"#
            + #""S2a":{"builds":[{"build":"9","count":1,"most":1}],"subjects":[],"skipped":"on the moon"}},"afterRun":{"build":"9","photos":3,"seconds":1}}"#
        let record = try JSONDecoder().decode(SelfCheckRecord.self, from: Data(later.utf8))
        #expect(record[.tripWithoutAlbum].count == 2 && record[.tripWithoutAlbum].most == 4)
        #expect(record[.photosInTwoTrips].count == nil && record.afterRun?.build == "9" && record.atNight == nil)
        #expect(try JSONDecoder().decode(SelfCheckRecord.self, from: Data("{}".utf8)) == SelfCheckRecord())
    }
}
