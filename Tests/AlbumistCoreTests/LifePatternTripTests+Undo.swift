import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

// MARK: - "Rückgängig" right after an answer (A159 point 13)

extension LifePatternTripTests {
    /// "Rückgängig" right after "Keine Reise, hier bin ich öfter" (A159 point 13; second review of A159 D1, M2): the place
    /// is as it was before the tap, not "Nein". Without an earlier answer the trips and the question come back; an earlier
    /// answer comes back whole; an answer changed since in "Dein Zuhause" stays.
    @Test func undoingAnAnswerLeavesThePlaceAsItWas() throws {
        let library = LifePatterns.holidayFlat()
        let before = outcome(library)
        let question = try #require(before.questions.first)
        let yes = answer(true, question)
        let given = try #require(yes.places.first)
        let undone = yes.restoring(given, to: nil)
        #expect(undone.places.isEmpty)
        let back = outcome(library, answers: undone)
        #expect(back.trips == before.trips)
        #expect(back.questions == before.questions, "the question did not come back")

        // An earlier "Nein", with its name and date, comes back as it was.
        let no = RecurringPlaceAnswers().answering(false, at: question.center, name: "Ferienwohnung", date: Fixture.date("2025-06-01"))
        let earlier = try #require(no.places.first)
        let yesAfterNo = no.answering(true, at: question.center, name: nil, date: Self.answeredAt)
        let givenAfterNo = try #require(yesAfterNo.places.first)
        #expect(givenAfterNo.id == earlier.id)
        #expect(yesAfterNo.restoring(givenAfterNo, to: earlier) == no)

        // Changed since: nothing changes.
        let changedSince = yes.withdrawing(given.id, date: Fixture.date("2026-02-01"))
        #expect(changedSince.restoring(given, to: nil) == changedSince)
    }
}
