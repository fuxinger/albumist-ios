import Foundation
import AlbumistCore
import AlbumistEngine

/// The question after the first analysis (A154, `HomeQuestion`): what the start page asks now and its answers. The
/// answers go through the same calls as "Dein Zuhause" in the settings (`chooseHome`, `chooseNoHome`,
/// `answerRecurringPlace`), so every one stays changeable there.
extension AppModel {
    /// What the start page asks now (nil: nothing). Read by its own small view (`HomeQuestionSlot`), so the naming of
    /// the home (which reads the facts) redraws only that view. In UI runs only when a test asks for it
    /// (`UITestSupport.asksHomeQuestion`): the start page would change under every other test and its audits.
    var homeQuestionStep: HomeQuestion.Step? {
        guard !UITestSupport.isRunning || UITestSupport.asksHomeQuestion else { return nil }
        let store = HomeQuestionStore.shared
        // While an answer is stored the card stays and says so (`HomeQuestionStore.answering`): the settings change
        // before the new suggestions are made, and the card would vanish and come back.
        if let answering = store.answering { return answering }
        guard analysedOnce else { return nil }
        let question = store.question, now = Date.now
        // The home's name takes a pass over the photos (off the main thread, `detectedHomePlace`): only asked for while
        // the home can be asked at all.
        let named = question.mayAskHome(settings: homeSettings, now: now, calendar: .current) && detectedHomeCandidate != nil
        let step = question.step(analysedOnce: true, settings: homeSettings, homeNamed: named,
                                 candidates: recurringPlaceReport?.candidates ?? [], answers: recurringPlaces, now: now,
                                 calendar: .current)
        // A place is asked about by its name: its card shows once the name is known.
        if case .place(let candidate) = step, homeQuestionPlaceName(candidate) == nil { return nil }
        return step
    }

    /// The name a place is asked about by ("Bist du öfter in Augsburg?"): the town near it, offline the region. Nil
    /// while it is worked out, started here once per place, off the main thread (it goes over the photos); the
    /// observed store draws the start page again when it is known.
    func homeQuestionPlaceName(_ candidate: RecurringPlaceCandidate) -> String? {
        let store = HomeQuestionStore.shared
        if let name = store.placeNames[candidate.id] { return name }
        guard store.startsNaming(candidate.id) else { return nil }
        let facts = facts, center = candidate.center, id = candidate.id
        Task {
            let components = await Task.detached(priority: .userInitiated) { HomeName.components(near: center, facts: facts) }.value
            let name = HomeName(components)
            store.named(id, name.town ?? name.region)
        }
        return nil
    }

    /// The home Albumist found as a place to choose: "Stimmt" chooses it with the day the user moved there
    /// (`chooseHome`). Nil without a found home, while it is named, and without a name (nothing to recognise).
    var detectedHomeCandidate: HomeCandidate? {
        guard let place = detectedHomePlace, let components = place.components else { return nil }
        return HomeCandidate(id: "detected", center: place.center, components: components, photoCount: 0,
                             photoDays: detectedHome?.photoDays ?? 0)
    }

    /// "Stimmt", or a day chosen under "Seit wann wohnst du dort?": the home Albumist found is the user's home since
    /// `since`, also for the photos of the past up to that day (`chooseHome`; not `confirmDetectedHome`, which holds
    /// only from the tap and repairs nothing at the start, Bau thread 16.12.2026). Before `since` the detection decides.
    func answerHomeQuestion(_ candidate: HomeCandidate, since: Date) async {
        await answeringHomeQuestion(.home) { await self.chooseHome(candidate, since: since) }
    }

    /// "Ändern" on the card, then "Kein Zuhause festlegen".
    func answerHomeQuestionWithoutHome() async {
        await answeringHomeQuestion(.home) { await self.chooseNoHome() }
    }

    /// "Später" on the home: asked again on a later day, the second time never again.
    func postponeHomeQuestion() {
        HomeQuestionStore.shared.postponed()
    }

    /// "Ja, da bin ich öfter" or "Nein, das sind Reisen" about a place, the same answers as on its trips.
    func answerPlaceQuestion(_ oftenHere: Bool, about candidate: RecurringPlaceCandidate, name: String?) async {
        await answeringHomeQuestion(.place(candidate)) {
            await self.answerRecurringPlace(oftenHere, at: candidate.center, name: name)
        }
    }

    /// "Später" on a place: the places are asked on their trips, as before.
    func endPlaceQuestions() {
        HomeQuestionStore.shared.endPlaces()
    }

    /// Stores an answer of the card while the card shows that it is stored. Not stored (busy, an error; the user was
    /// told): the question stays. Stored: the overview's card about a change in "Dein Zuhause" goes (the question was
    /// that card's news, and the user just gave it), and once no place is open any more the questions are over.
    private func answeringHomeQuestion(_ step: HomeQuestion.Step, _ store: () async -> Bool) async {
        let questions = HomeQuestionStore.shared
        guard questions.answering == nil else { return }
        questions.answering = step
        defer { questions.answering = nil }
        guard await store() else { return }
        if case .home = step { questions.answeredHome() }
        if homeChangeNotice != nil { dismissHomeChangeNotice() }
        questions.settle(candidates: recurringPlaceReport?.candidates ?? [], answers: recurringPlaces)
    }
}
