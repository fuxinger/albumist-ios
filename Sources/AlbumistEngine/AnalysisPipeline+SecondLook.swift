import Foundation
import AlbumistCore
import AlbumistStore

/// The second look at photos whose text was read before E30-149. An empty stored text did not say whether nothing stood on the photo or
/// nothing of it may be stored (an ID, a password), so covers and the film left out both, roughly 50 of 1,000 photos. Each is looked at
/// once, only on its small preview on the iPhone.
extension AnalysisPipeline {
    /// Whether the photo waits for its second look: nothing of its text is stored and nothing says why, and only that keeps it from the
    /// covers. Not one that stays a paper (`ContentAnalysis.isPaper`), nor a screenshot: neither would become a cover. Nor one of which
    /// only the small preview was read (Z595): that is what this look asks, and only the original says more.
    static func needsSecondLook(_ asset: AssetSnapshot, _ content: ContentAnalysis, _ text: TextResult?) -> Bool {
        guard let text, text.nothingOnIt == nil, text.readsOriginal, text.text?.text.isEmpty == true, text.document == nil,
              text.messengerTerms == nil else { return false }
        return asset.kind == .image && !asset.isScreenshotLike && !content.isPaper(textRead: true)
    }

    /// Whether nothing at all stands on a photo that was just read. Nil when only its small preview was (Z595), where a note with a PIN
    /// may be too small to read, and when the look for codes failed: then the second look says it.
    static func nothingStands(on text: TextAnalysis) -> Bool? {
        guard text.source == .original else { return nil }
        guard text.text.isEmpty, text.barcodePayloads.isEmpty, text.openCode != .unread else { return false }
        return text.openCode == nil ? true : nil
    }

    /// Looks at `photos` once more, the last part of the text step, and keeps for each whether nothing stood on it. One try each: a
    /// preview that is not there or cannot be read leaves the photo hidden for good. Only when Vision reads nothing any more they wait
    /// untouched for the next run. Nothing else of the results changes. `total`: the screenshots and documents of the step, all others
    /// of them done. Returns why the run has to stop here, if it has to.
    func lookAgain(at photos: [AssetSnapshot], of all: [AssetSnapshot], done: [AssetID: TextResult], total: Int,
                   onProgress: @Sendable (Progress) -> Void) async throws -> PauseReason? {
        let control = activeControl ?? AnalysisRunControl()
        var looks = SecondLooks(count: TextCount(completed: total - photos.count, total: total, shown: now())), rest = photos[...]
        do {
            while !rest.isEmpty {
                let (reason, width) = await admission(lanes: textLanes)
                if let reason { return reason }
                for (photo, look) in await self.looks(at: rest.prefix(max(1, width)), control: control) {
                    if let progress = try await note(look, of: photo, in: &looks, done: done) { onProgress(progress) }
                }
                rest = rest.dropFirst(max(1, width))
                if let stop = looks.stop { throw stop }
                if looks.accessChanged { return .accessRevoked }
                guard looks.suspects.count >= Self.analyzerFailureLimit || rest.isEmpty && !looks.suspects.isEmpty else { continue }
                let answer = try await stillReadsText(looks.last, of: all, done: done, control: control) { [analyzer] in
                    _ = try await analyzer.previewShowsNoText($0)
                }
                guard try await goesOn(after: answer, &looks, done: done) else { return nil }
            }
        } catch is CancellationError where control.isPaused && !Task.isCancelled {
            return .userPaused
        }
        return nil
    }

    /// Whether the look at the others goes on, once it is known what the failures in a row mean.
    private func goesOn(after answer: VisionAnswer, _ looks: inout SecondLooks, done: [AssetID: TextResult]) async throws -> Bool {
        switch answer {
        case .reads: try await giveUpSuspects(of: &looks, done: done)
        case .fails: return false
        // Nobody can say it: these wait for the next run.
        case .unknown: looks.suspects = []
        }
        return true
    }

    /// Where the second look stands.
    private struct SecondLooks {
        var count: TextCount
        /// The last photo it could look at.
        var last: AssetSnapshot?
        /// Errors of Vision in a row, not held against the photos yet (see `recognizeText`).
        var suspects: [AssetID] = []
        /// What ends the run: a Pause, the end of the background time, or Photos that does not answer.
        var stop: (any Error)?
        var accessChanged = false
    }

    /// Keeps what one look said; the number to show now, if any.
    private func note(_ look: Result<Bool, any Error>, of photo: AssetSnapshot, in looks: inout SecondLooks,
                      done: [AssetID: TextResult]) async throws -> Progress? {
        switch look {
        case .success(let isEmpty):
            try await keepSecondLook(isEmpty, of: photo.id, done: done)
            try await giveUpSuspects(of: &looks, done: done)
            looks.last = photo
        case .failure(let error) where error is CancellationError || error is PhotosNotResponding:
            looks.stop = error
            return nil
        case .failure(let error) where error is AnalysisError:
            guard await !accessChanged() else {
                looks.accessChanged = true
                return nil
            }
            try await keepSecondLook(false, of: photo.id, done: done)
        case .failure:
            looks.suspects.append(photo.id)
        }
        return looks.count.add(at: now())
    }

    /// Vision reads other photos: these are the problem, and stay hidden.
    private func giveUpSuspects(of looks: inout SecondLooks, done: [AssetID: TextResult]) async throws {
        for id in looks.suspects { try await keepSecondLook(false, of: id, done: done) }
        looks.suspects = []
    }

    /// Looks at some photos at the same time; a Pause ends the looks under way at once.
    private func looks(at photos: ArraySlice<AssetSnapshot>, control: AnalysisRunControl) async -> [(AssetSnapshot, Result<Bool, any Error>)] {
        await withTaskGroup(of: (AssetSnapshot, Result<Bool, any Error>).self) { [analyzer] group in
            for photo in photos {
                group.addTask {
                    do {
                        return (photo, .success(try await control.cancellingOnPause { try await analyzer.previewShowsNoText(photo) }))
                    } catch {
                        return (photo, .failure(error))
                    }
                }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }
    }

    private func keepSecondLook(_ isEmpty: Bool, of id: AssetID, done: [AssetID: TextResult]) async throws {
        guard var result = done[id] else { return }
        result.nothingOnIt = isEmpty
        try await store.saveResult(result, kind: "text", asset: id, version: Self.textVersion)
    }
}
