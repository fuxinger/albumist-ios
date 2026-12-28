import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// The short questions (A228, E30-164): at most ten in a build, the most doubtful trips first, and each trip only once.
struct OwnerQuestionsTests {
    private static func trip(_ id: String, days: Double, photos: Int) -> AlbumProposal {
        let start = Fixture.date("2025-05-03 12:00")
        return AlbumProposal(id: AlbumistID(id), kind: .trip, title: id, assetIDs: Set((0..<photos).map { AssetID("\(id)-\($0)") }),
                             dateRange: DateInterval(start: start, duration: days * 86_400))
    }

    private static let trips = (0..<20).map { trip("t\($0)", days: Double(20 - $0), photos: 30) } + [trip("few", days: 1, photos: 6)]

    @Test func tenAtMostAndTheDoubtfulFirst() {
        let questions = OwnerAnswers().questions(trips: Self.trips, hasFilm: true, build: "7")
        #expect(questions.count == 10 && questions.prefix(3).map(\.kind) == [.sound, .beauty, .siri])
        #expect(questions.dropFirst(3).prefix(3).map(\.trip) == ["few", "t19", "t18"])
        #expect(Set(questions.map(\.id)).count == 10)
        #expect(OwnerAnswers().questions(trips: [], hasFilm: false, build: "7").isEmpty)
        #expect(OwnerAnswers().questions(trips: Self.trips, hasFilm: false, build: "7").allSatisfy { $0.kind == .trip })
    }

    @Test func eachTripIsAskedAboutOnce() {
        var answers = OwnerAnswers()
        var asked: [OwnerQuestion] = []
        while let next = answers.questions(trips: Self.trips, hasFilm: true, build: "7").first {
            asked.append(next)
            answers.answer(next, next.kind != .beauty && next.trip != "few", build: "7")
        }
        #expect(asked.count == 10 && Set(asked).count == 10)
        // The next build asks about other trips, and again about what was not right with the films.
        let next = answers.questions(trips: Self.trips, hasFilm: true, build: "8")
        #expect(next.first?.kind == .beauty && next.count == 10 && Set(next.compactMap(\.trip)).isDisjoint(with: Set(asked.compactMap(\.trip))))
        #expect(OwnerAnswers(try? JSONEncoder().encode(answers)) == answers)
        // In the report: how many, and the trip as its number. A trip that is gone has none.
        let snapshot = ProposalSnapshot(generatedAt: Fixture.date("2026-01-01 12:00"), scope: .all, proposals: Self.trips, matches: [:])
        let numbers = OwnerNumbers(OwnerLibrary(facts: [], snapshot: snapshot))
        let check = answers.check(numbers)
        #expect(check?.count == 2 && check?.isFault == false && check?.how == ["beauty"] && check?.tried == "10 answers")
        #expect(check?.suggestions == [numbers.number(of: AlbumistID("few"))].compactMap { $0 } && check?.suggestions.count == 1)
        #expect(answers.check(OwnerNumbers(OwnerLibrary(facts: [])))?.suggestions == [])
        #expect(OwnerAnswers().check(numbers) == nil)
    }
}
