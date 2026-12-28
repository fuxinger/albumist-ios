import Foundation
import Testing
import AlbumistCore
@testable import AlbumistOwnerCheck

/// The papers made up to see how well the iPhone reads (Z692): read well each is taken for what it is, a poor reading is named by its kind
/// and pose alone, and one that was stopped says nothing.
struct OwnerPaperTests {
    private struct NoAnswer: Error {}

    private static func checks(_ read: @escaping @Sendable (OwnerPaper) async throws -> String) async throws -> (unknown: OwnerReport.CheckResult,
                                                                                                               lost: OwnerReport.CheckResult) {
        let checks = await OwnerPaper.checks(reading: read, stoppingWhen: { false })
        try #require(checks.count == 2 && checks[0].code == OwnerPaper.unknown && checks[1].code == OwnerPaper.lost)
        #expect(checks[0].isFault && !checks[1].isFault)
        return (checks[0], checks[1])
    }

    private static func whole(_ paper: OwnerPaper) -> String { paper.kind.lines.joined(separator: "\n") }

    @Test func eachPaperReadWellIsKnown() async throws {
        #expect(OwnerPaper.all.count == 12)
        let (unknown, lost) = try await Self.checks { Self.whole($0) }
        #expect(unknown.count == 0 && unknown.how == nil && unknown.tried == "12 of 12 papers")
        // How each was read stands there all the same: it is a measurement.
        #expect(lost.count == 0 && lost.how?.count == 12 && lost.how?.first?.hasPrefix("ID card, flat: 9 of 9 words, known, ") == true)
        // Turned as it is, each lies in its picture.
        for paper in OwnerPaper.all {
            let turn = paper.pose.degrees * .pi / 180
            #expect(paper.width * cos(turn) + paper.height * sin(turn) < OwnerPaper.picture.width)
            #expect(paper.width * sin(turn) + paper.height * cos(turn) < OwnerPaper.picture.height)
            #expect(paper.kind.lines.allSatisfy { Double($0.count) * 0.62 * paper.pose.letters < paper.width - paper.pose.letters }, "\(paper)")
        }
    }

    /// The ID without its name for itself, the zone without its marks: each would be a harmless paper.
    @Test func aPoorReadingIsNamed() async throws {
        let (unknown, lost) = try await Self.checks { paper in
            switch paper.kind {
            case .card: paper.pose == .slanted ? "BUNDESREPUBLIK DEUTSCHLAND PERSONALAU5WEIS MUSTERMANN" : Self.whole(paper)
            case .zone: paper.pose == .small ? "IDD T220001293 MUSTERMANN ERIKA" : Self.whole(paper)
            case .note, .receipt: Self.whole(paper)
            }
        }
        #expect(unknown.count == 1 && unknown.how?.count == 1 && unknown.how?.first?.hasPrefix("ID card, slanted: 3 of 9 words, not known, ") == true)
        // Small letters are no fault, but they stand there.
        #expect(lost.count == 2 && lost.how?.contains { $0.hasPrefix("back of an ID card, small: ") && $0.contains("not known") } == true)
        // Nothing that was read gets into the report, whatever it is.
        #expect(!(unknown.how! + lost.how!).joined().localizedCaseInsensitiveContains("mustermann"))
    }

    /// A receipt taken for a secret would vanish from its album.
    @Test func aReceiptIsNoSecret() async throws {
        let (unknown, _) = try await Self.checks { $0.kind == .receipt ? Self.whole($0) + "\nPersonalausweis" : Self.whole($0) }
        #expect(unknown.count == 2 && unknown.how?.allSatisfy { $0.hasPrefix("receipt, ") } == true)
    }

    @Test func whatWasNotReadIsNeverCalledSound() async throws {
        let (all, _) = try await Self.checks { _ in throw NoAnswer() }
        #expect(all.count == nil && all.why != nil && all.tried == "0 of 12 papers")
        let (one, lost) = try await Self.checks { paper in
            if paper == OwnerPaper.all[0] { throw NoAnswer() }
            return Self.whole(paper)
        }
        #expect(one.count == 0 && one.tried == "11 of 12 papers" && lost.count == 1 && lost.how?.last == "ID card, flat: not read")
        let stopped = await OwnerPaper.checks(reading: { Self.whole($0) }, stoppingWhen: { true })
        #expect(stopped.map(\.count) == [nil, nil])
        let cancelled = try await Self.checks { paper in
            if paper.kind == .receipt { throw CancellationError() }
            return Self.whole(paper)
        }
        #expect(cancelled.unknown.count == nil && cancelled.lost.count == nil)
    }
}
