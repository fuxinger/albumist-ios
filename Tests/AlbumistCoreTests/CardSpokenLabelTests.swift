import Testing
import AlbumistTestSupport

/// A suggestion's card says its button the same way wherever it shows one: „Toskana“ ergänzen names
/// the album that gets the photos (the start page named the card's title instead; its trips have no
/// button since Entwurf A, E30-100). A ticked card says so on its body, where VoiceOver starts, not only on the
/// tick (handoff of the suggestion screens, round 2, 20.11.).
@Suite("Suggestion cards speak alike")
struct CardSpokenLabelTests {
    @Test func theStartPageUsesTheListsWords() throws {
        // The list's button, with the album it acts on.
        let list = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        #expect(list.contains("card.spokenAction"))
        #expect(list.contains(".accessibilityInputLabels(card.actionInputLabels)"))
        #expect(list.contains(".accessibilityLabel(card.spokenMade)"))
        // The page, its trips' card (`StartTripCard`) and its other cards (`StartPageCards`), files
        // of their own.
        let start = try ["App/Albumist/Views/Start/StartSections.swift", "App/Albumist/Views/Start/StartTripCard.swift",
                         "App/Albumist/Views/Start/StartPageCards.swift"]
            .map { AppSource.code(try AppSource.read($0), keepStrings: true) }.joined(separator: "\n")
        // While its album is made or its preview prepared, the list's words for that
        // ("Album wird angelegt", "Wird vorbereitet"; review A of design wave 1, 7).
        #expect(start.contains("TripWorkingRing(spoken: workingLabel)"))
        #expect(!start.contains("“ ergänzen\")"), "a second wording of the card's button")
    }

    @Test func aTickedCardSaysSoOnItsBody() throws {
        let card = AppSource.code(try AppSource.read("App/Albumist/DesignSystem/PhotoCard.swift"))
        #expect(card.contains(".accessibilityAddTraits(isSelected ? .isSelected : [])"))
        let list = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"))
        #expect(list.contains(".selected(selecting && isSelected)"))
    }
}
