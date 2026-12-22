import Foundation
import AlbumistCore

/// The memory outside the app (`AlbumMemoryStoring`) for tests: a dictionary that outlives the "app".
public actor InMemoryAlbumMemory: AlbumMemoryStoring {
    public private(set) var items: [String: (data: Data, digest: String)] = [:]
    /// Every write and removal, in order.
    public private(set) var log: [String] = []
    /// Answers nothing, like a keychain before the iPhone was unlocked once.
    public private(set) var isLocked = false
    /// Lists what it holds, but gives nothing out.
    public private(set) var isUnreadable = false
    /// Never answers.
    public private(set) var hangs = false
    /// How often it was asked for anything.
    public private(set) var calls = 0

    public init() {}

    public func set(isLocked: Bool) { self.isLocked = isLocked }
    public func set(isUnreadable: Bool) { self.isUnreadable = isUnreadable }
    public func set(hangs: Bool) { self.hangs = hangs }
    public func clearLog() { log = [] }
    /// Puts these bytes at `account` instead, damaged ones or those of a later version.
    public func replace(_ account: String, with data: Data) { items[account]?.data = data }
    /// As if the app had never written one: a version before the memory.
    public func forgetEverything() { items = [:] }

    public func list() async -> [String: String]? {
        await hangIfAsked()
        return isLocked ? nil : items.mapValues(\.digest)
    }

    public func read(_ accounts: [String]) async -> [String: Data] {
        await hangIfAsked()
        guard !isLocked, !isUnreadable else { return [:] }
        return Dictionary(uniqueKeysWithValues: accounts.compactMap { account in items[account].map { (account, $0.data) } })
    }

    public func write(_ data: Data, digest: String, account: String) async -> Bool {
        await hangIfAsked()
        guard !isLocked else { return false }
        items[account] = (data, digest)
        log.append("write \(account)")
        return true
    }

    public func remove(_ account: String) async -> Bool {
        await hangIfAsked()
        guard !isLocked else { return false }
        items[account] = nil
        log.append("remove \(account)")
        return true
    }

    private func hangIfAsked() async {
        calls += 1
        while hangs { try? await Task.sleep(for: .milliseconds(5)) }
    }
}
