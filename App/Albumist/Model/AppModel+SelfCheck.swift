import Foundation
import AlbumistCore
import AlbumistEngine

/// The self-check as the settings show it (A157): its state, the trips worth a look, and „Stimmt“.
extension AppModel {
    /// What it found, for the trips still offered: one declined („Nicht jetzt“), picked or complete in Photos is decided and
    /// no hint any more. Newest trip first, like the trips' list.
    var selfCheckSummary: SelfCheckSummary {
        SelfCheckSummary(selfCheck.record, confirmed: selfCheck.confirmed,
                         offered: openProposals.filter { $0.kind == .trip }.inDisplayOrder().map(\.id),
                         futurePhotos: snapshot?.datedAfterwards ?? [])
    }

    /// The photos behind these hints, by trip; a trip nothing is unusual about any more is not in it.
    func selfCheckComparisons(of ids: [AlbumistID]) async -> [AlbumistID: SelfCheckComparison] {
        guard !ids.isEmpty, let trips = tripsOfCount else { return [:] }
        let facts = facts, byID = factsByID, words = proposalWords, takenOut = removedFromProposals, zone = await homeTimeZone() ?? .current
        return await Task.detached(priority: .userInitiated) {
            let suspicions = SelfCheckSuspicions(facts: facts, trips: trips, zone: zone), wanted = Set(ids)
            return trips.reduce(into: [:]) { found, trip in
                guard wanted.contains(trip.id) else { return }
                found[trip.id] = SelfCheckComparison(of: trip, in: suspicions, facts: byID, fallback: zone, words: words, takenOut: takenOut[trip.id] ?? [])
            }
        }.value
    }

    /// „Stimmt“ on a trip: the hint goes, with the note that brings it back. No trip, album or photo changes.
    func confirmInSelfCheck(_ proposal: AlbumProposal) async {
        let before = selfCheck.confirmed
        var confirmed = before
        confirmed.trips.insert(proposal.id)
        let title = userTitles[proposal.id] ?? proposal.title
        await confirmInSelfCheck(confirmed, before: before, note: String(localized: "Kein Hinweis mehr zu „\(title)“"))
    }

    /// „Stimmt“ on the photos dated in the future.
    func confirmInSelfCheck(future photos: Set<AssetID>) async {
        let before = selfCheck.confirmed
        var confirmed = before
        confirmed.photos.formUnion(photos)
        await confirmInSelfCheck(confirmed, before: before, note: String(localized: "Kein Hinweis mehr zu diesen Fotos"))
    }

    private func confirmInSelfCheck(_ confirmed: SelfCheckSummary.Confirmed, before: SelfCheckSummary.Confirmed, note: String) async {
        // Not stored: the hint stays, and the app says why.
        guard await storeSelfCheckConfirmed(confirmed) else { return }
        show(ChangeNote(text: note, symbol: "checkmark", undo: .confirmed(confirmed.minus(before))))
    }

    /// „Rückgängig“ after „Stimmt“: exactly these answers go, others given since stay.
    func takeBackConfirmed(_ given: SelfCheckSummary.Confirmed) async -> Bool {
        await storeSelfCheckConfirmed(selfCheck.confirmed.minus(given))
    }

    private func storeSelfCheckConfirmed(_ confirmed: SelfCheckSummary.Confirmed) async -> Bool {
        do {
            guard try await selfCheck.store(confirmed) else { return false }
            saveSafetyBackup()
            return true
        } catch {
            message = .failure(error.localizedDescription)
            return false
        }
    }
}
