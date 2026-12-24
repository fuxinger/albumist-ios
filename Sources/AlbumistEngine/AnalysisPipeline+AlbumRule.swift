import Foundation
import AlbumistCore
import AlbumistStore

/// The lines of the learned album rule in the diagnostic report (E30-149).
extension AnalysisPipeline {
    /// `facts`: those of the whole library, as the app holds them. The photos are the ones the suggestions were made of: without what
    /// the user ignored or excluded, and those of the trial year only while that is all Albumist looks at. Worked out when the
    /// report is asked for, never on the main actor. Nil while there are no suggestions, or none from every photo.
    public func albumRuleReport(of facts: [AssetFacts]) async throws -> AlbumRuleReport? {
        guard let snapshot = try await latestProposals(), !snapshot.isEarly else { return nil }
        let overrides = OverrideSet(try await store.overrides())
        let contents = try await store.results(ContentAnalysis.self, kind: "content")
        let engine = ProposalEngine(settings: settings, calendar: try await homeCalendar())
        let suggested = snapshot.proposals.count { if case .imageCategory = $0.kind { true } else { false } }
        return await offActor {
            let looked = facts.filter {
                !overrides.isExcluded($0.id) && !overrides.isIgnored($0.id) && snapshot.scope.includes($0, calendar: engine.calendar)
            }
            return AlbumRuleReport(facts: looked, contents: contents, suggested: suggested, engine: engine)
        }
    }
}
