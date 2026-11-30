import Testing
@testable import AlbumistCore

/// What VoiceOver says as the result of a run shows (senior review 4, V-03): the result's own
/// phrases in the screen's order, after "Jetzt anlegen" as after "Rückgängig machen", partly
/// done included. The words are the App's (`ResultText.spoken`, `VoiceOverEscapeAndAnnouncementSourceTests`).
@Suite("Result announcement")
struct ResultAnnouncementTests {
    private func headline(_ kind: PlanReceipt.Kind, _ lead: ResultHeadline.Lead, _ detail: ResultHeadline.Detail?) -> ResultHeadline {
        ResultHeadline(kind: kind, lead: lead, detail: detail, showsWhereNewAlbumsAre: false, undoNote: nil)
    }

    @Test func newAlbumsSayTheCountAndTheLineBelow() {
        let said = ResultAnnouncement.phrases(headline(.created, .newAlbums(10), .withPhotos(342)), failedSteps: 0)
        #expect(said == [.count(.newAlbums(10), 10), .detail(.withPhotos(342))])
    }

    @Test func aPartlyDoneRunSaysSoFirstAndWhatDidNotHappenLast() {
        let said = ResultAnnouncement.phrases(headline(.created, .newAlbums(3), nil), failedSteps: 2)
        #expect(said == [.partlyDone, .count(.newAlbums(3), 3), .failed(2, .created)])
    }

    @Test func anUndoSaysItsHeadingAndWhatItDid() {
        #expect(ResultAnnouncement.phrases(headline(.undone, .undone, .undoRemoved), failedSteps: 0)
                == [.heading(.undone, partly: false), .detail(.undoRemoved)])
        // A partial undo: "Teilweise rückgängig gemacht" is its heading, no "Teilweise fertig" above.
        #expect(ResultAnnouncement.phrases(headline(.undone, .undone, nil), failedSteps: 1)
                == [.heading(.undone, partly: true), .failed(1, .undone)])
    }

    @Test func aRemovalAndAPlainResultSayWhatTheyShow() {
        #expect(ResultAnnouncement.phrases(headline(.removed, .removedAlbums(1), .photosStay), failedSteps: 0)
                == [.count(.removedAlbums(1), 1), .detail(.photosStay)])
        #expect(ResultAnnouncement.phrases(headline(.created, .plain, nil), failedSteps: 0) == [.heading(.plain, partly: false)])
    }

    @Test func theCountIsTheResultCardsCount() {
        #expect(ResultHeadline.Lead.newAlbums(4).count == 4)
        #expect(ResultHeadline.Lead.takenOutPhotos(12).count == 12)
        #expect(ResultHeadline.Lead.undone.count == nil)
        #expect(ResultHeadline.Lead.plain.count == nil)
    }

    @Test func thePhrasesBecomeOneSentenceWithPauses() {
        #expect(ResultAnnouncement.sentence(["10 neue Alben", "mit 342 Fotos"]) == "10 neue Alben. mit 342 Fotos.")
        #expect(ResultAnnouncement.sentence(["Rückgängig gemacht", " Deine Fotos sind unverändert. "])
                == "Rückgängig gemacht. Deine Fotos sind unverändert.")
        #expect(ResultAnnouncement.sentence(["Nicht alles hat geklappt", "", "Fotos hat nicht geantwortet!"])
                == "Nicht alles hat geklappt. Fotos hat nicht geantwortet!")
        #expect(ResultAnnouncement.sentence([]).isEmpty)
    }
}
