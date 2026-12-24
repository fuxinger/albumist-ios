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
        let texts = try await store.results(TextResult.self, kind: "text", minimumVersion: Self.textVersion)
        let engine = ProposalEngine(settings: settings, calendar: try await homeCalendar())
        let suggested = snapshot.proposals.count { if case .imageCategory = $0.kind { true } else { false } }
        return await offActor {
            let looked = facts.filter {
                !overrides.isExcluded($0.id) && !overrides.isIgnored($0.id) && snapshot.scope.includes($0, calendar: engine.calendar)
            }
            let waiting = looked.filter { fact in contents[fact.id].map { Self.needsSecondLook(fact.asset, $0, texts[fact.id]) } ?? false }
            return AlbumRuleReport(facts: looked, contents: contents, suggested: suggested, waiting: Set(waiting.map(\.id)), engine: engine)
        }
    }
}
