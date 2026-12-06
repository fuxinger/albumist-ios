import SwiftUI
import AlbumistCore

/// "Ergänzen …" on a card of the start page (`StartSections.perform`): the plan of this one suggestion, shown before
/// anything changes in the user's own album (Punkt 5).
@MainActor
enum StartPreview {
    /// The preview of this one suggestion, as "Album ergänzen" on its page makes it: selected
    /// only while the preview is open, pushed only if this page is still the one on top. The
    /// albums changed meanwhile: made once more, then said to be busy, as on the page.
    static func show(_ proposal: AlbumProposal, model: AppModel, navigator: Navigator?, attempt: Int = 1) async {
        let request = PlanRequest(model: model, navigator: navigator)
        let chosen = model.decision(for: proposal)
        let pick = chosen.isAccepted ? chosen : model.recommendedDecision(for: proposal)
        let selection = model.selectForPreview([(proposal, pick)])
        guard let plan = await model.singlePlan(for: proposal) else {
            // Nothing to change after all (the album holds every photo by now): its page says
            // what there is, if this page is still the one on top (review A of design wave 1).
            model.endPreview(selection)
            if model.message == nil {
                Navigator.push(.proposal(ProposalRef(proposal)), on: navigator, ifStill: request.mark)
            }
            return
        }
        switch request.verdict(model: model, navigator: navigator) {
        case .show:
            let token = PlanToken(plan)
            if Navigator.push(.prebuiltPlan(token), on: navigator, ifStill: request.mark) == .pushed, let navigator {
                navigator.onLeave(.prebuiltPlan(token)) { [model] in model.endPreview(selection) }
            } else {
                model.endPreview(selection)
            }
        case .busy:
            model.endPreview(selection)
            model.message = .busy
        case .stale:
            model.endPreview(selection)
            if attempt > 1 {
                model.message = .busy
            } else {
                await show(proposal, model: model, navigator: navigator, attempt: attempt + 1)
            }
        case .wait, .gone:
            // Another tab, or another screen on this one meanwhile: nothing is pushed there,
            // the card can be tapped again.
            model.endPreview(selection)
        }
    }
}
