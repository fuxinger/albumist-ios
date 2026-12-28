import Foundation

// "Nur Erledigtes behalten" after a change that was cut off right after it made an album: nothing is in the album, and the user wants
// nothing more in it. Albumist removes it (iOS asks first), and it costs no free album (E30-92 T2-F6; BEFUNDE Z643).

extension ChangePlan {
    /// The albums this kept change made whose photos the user left out before any arrived: they use no free album, also where they
    /// stay ("Nicht erlauben"). Filled later, by another change or "Fehlendes erneut versuchen", they count with that one. A step cut off
    /// in the middle, of which no photo arrived (`ChangeExecutor.reconcileInterrupted`), left it empty too, and in such a change one that
    /// Photos had refused before.
    public var leftEmpty: Set<CollectionID> {
        let ends: [StepState] = [.skipped(reason: StepState.leftByUserReason), .failed(reason: StepState.interruptedReason)]
        guard steps.contains(where: { ends.contains($0.state) }) else { return [] }
        var fills: [String: [PlanStep]] = [:]
        for step in steps {
            if case .addAssets(.planned(let key), _) = step.operation { fills[key, default: []].append(step) }
        }
        return Set(fills.compactMap { key, steps in
            guard let album = resolvedKeys[key], createdVerifiably(album) else { return nil }
            let nothingCame = steps.allSatisfy { ends.contains($0.state) && (record?.media[$0.id] ?? []).isEmpty || wasRefused($0) }
            return nothingCame ? album : nil
        })
    }

    /// Photos took none of this step's photos. A change of a version without a journal does not say: its album may hold some.
    private func wasRefused(_ step: PlanStep) -> Bool {
        guard let record else { return false }
        return step.state.isFailed && (record.media[step.id] ?? []).isEmpty
    }

    /// Going on with "Nur Erledigtes behalten" leaves an album without a photo, so iOS asks whether it may go: said with the button,
    /// before the change is settled (`ChangeExecutor.reconcileInterrupted`).
    public var keepingLeavesAnEmptyAlbum: Bool {
        guard reverts == nil else { return false }
        return steps.contains { step in
            guard case .createAlbum(let key, _, _) = step.operation, (resolvedKeys[key] ?? record?.maybeCreated[key]) != nil,
                  record?.adoptedKeys.contains(key) != true else { return false }
            let fills = steps.filter { if case .addAssets(.planned(key), _) = $0.operation { true } else { false } }
            let nothingCame = fills.allSatisfy { step in
                step.state.isFailed ? wasRefused(step) : !step.state.isFinished && confirmedMedia(of: step).isEmpty
            }
            return !fills.isEmpty && nothingCame
        }
    }

    /// The empty albums, and the folders this change made that hold nothing else.
    func leftEmptyWithFolders(in current: CollectionInventory) -> Set<CollectionID> {
        var going = leftEmpty.filter { current[$0]?.assetIDs.isEmpty ?? true }
        guard !going.isEmpty else { return [] }
        let folders = steps.compactMap { step -> CollectionID? in
            guard case .createFolder(let key, _, _) = step.operation, case .succeeded = step.state,
                  record?.adoptedKeys.contains(key) != true else { return nil }
            return resolvedKeys[key]
        }
        var grew = true
        while grew {
            grew = false
            for folder in folders where !going.contains(folder) {
                let inside = current.collections.values.filter { $0.parentID == folder }
                if !inside.isEmpty, inside.allSatisfy({ going.contains($0.id) }) { grew = going.insert(folder).inserted || grew }
            }
        }
        return going
    }

    /// This kept change as if it had never made these albums and folders: "Fehlendes erneut versuchen" makes them again.
    func withoutMaking(_ gone: Set<CollectionID>, current: CollectionInventory) -> ChangePlan {
        var plan = self
        for index in plan.steps.indices {
            switch plan.steps[index].operation {
            case .createAlbum(let key, _, _), .createFolder(let key, _, _):
                guard let made = plan.resolvedKeys[key], gone.contains(made) else { continue }
                plan.steps[index].state = .skipped(reason: StepState.leftByUserReason)
                plan.resolvedKeys[key] = nil
                plan.record?.maybeCreated[key] = nil
            default:
                continue
            }
        }
        return plan.keptAsIs(current: current)
    }
}

extension ChangeExecutor {
    /// `kept` (`ChangePlan.keptAsIs`) without the albums it left empty, once Photos no longer has them. Where the user answers
    /// "Nicht erlauben", or Photos does not say, they stay, recorded as Albumist's. An album that holds a photo by now stays.
    public func removingLeftEmpty(of kept: ChangePlan) async -> ChangePlan {
        guard !kept.leftEmpty.isEmpty, let before = try? await library.currentInventory() else { return kept }
        let going = kept.leftEmptyWithFolders(in: before)
        let there = going.filter { before[$0] != nil }
        if !there.isEmpty {
            let empty = Dictionary(uniqueKeysWithValues: kept.leftEmpty.intersection(there).map { ($0, Set<AssetID>()) })
            try? await library.deleteCollections(there.sorted(), onlyHolding: empty)
        }
        var gone = Set<CollectionID>()
        for id in going {
            do {
                if try await library.collection(id) == nil { gone.insert(id) }
            } catch {
                continue
            }
        }
        guard !gone.isEmpty else { return kept }
        return kept.withoutMaking(gone, current: (try? await library.currentInventory()) ?? before)
    }
}
