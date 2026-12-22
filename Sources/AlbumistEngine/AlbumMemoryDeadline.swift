import Foundation
import AlbumistCore

/// The memory outside the app with a limit for each answer (A173): the keychain answers through another process and may be
/// slow or stuck, and the change being carried out waits for it (`AlbumMemoryKeeper.remember`). After the limit the answer is
/// "not now", as for a locked iPhone, and nothing more is asked while that call still hangs: a stuck keychain costs a change
/// one wait, never one per album.
public actor PatientAlbumMemory: AlbumMemoryStoring {
    private let base: any AlbumMemoryStoring
    private let limit: Duration
    private var hanging = 0
    /// Entries read in one call.
    static let part = 100

    public init(_ base: any AlbumMemoryStoring, limit: Duration = .seconds(5)) {
        self.base = base
        self.limit = limit
    }

    public func list() async -> [String: String]? { await ask(nil) { await $0.list() } }
    /// In parts, each with its own limit: a new installation reads everything there is, and a long history is not a stuck
    /// keychain. What a part does not give is missing, as an entry that cannot be read.
    public func read(_ accounts: [String]) async -> [String: Data] {
        var found: [String: Data] = [:]
        for start in stride(from: 0, to: accounts.count, by: Self.part) {
            let part = Array(accounts[start..<min(start + Self.part, accounts.count)])
            found.merge(await ask([:]) { await $0.read(part) }) { $1 }
        }
        return found
    }
    public func write(_ data: Data, digest: String, account: String) async -> Bool {
        await ask(false) { await $0.write(data, digest: digest, account: account) }
    }
    public func remove(_ account: String) async -> Bool { await ask(false) { await $0.remove(account) } }

    private func ask<Answer: Sendable>(_ notNow: Answer, _ call: @escaping @Sendable (any AlbumMemoryStoring) async -> Answer) async -> Answer {
        guard hanging == 0 else { return notNow }
        // Nil: the limit was up first.
        let answer = OneAnswer<Answer?, Never>(fallback: nil) { _ in }
        answer.limit(limit)
        Task.detached(priority: .userInitiated) { [base] in
            let value = await call(base)
            if !answer.finish(value) { await self.cameBack() }
        }
        if let value = await withCheckedContinuation({ continuation in _ = answer.begin(continuation) }) { return value }
        hanging += 1
        return notNow
    }

    private func cameBack() { hanging -= 1 }
}
