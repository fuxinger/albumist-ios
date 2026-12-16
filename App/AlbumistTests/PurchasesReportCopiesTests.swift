import Foundation
import Testing
import AlbumistCore
@testable import Albumist

/// The diagnosis report says how each stored copy of the free counts read in the app, before the copies are put together.
///
/// BEFUNDE Z210 and Z212: the settings copy and the keychain copy of the free albums and of the free films, each as it
/// was read. A damaged copy is named also when the other copy repaired the count; a keychain copy that could not be
/// read, or not yet, makes the number "not checkable", never a state assumed for it. The words themselves are tested on
/// Linux (`FreeAlbumCopyStateTests`); here what `Purchases` reads from its stores, that the report waits for the
/// keychain's answer a while (`copiesRead(within:)`), and that reading the report changes no copy.
@Suite("Diagnosis report: the stored copies of the free counts")
@MainActor
struct PurchasesReportCopiesTests {
    static let ledgerKey = "purchases.ledger"
    /// A settings copy no version writes: the older total below 0, counted as 0 (Z197).
    static let damagedSettings =
        #"{"version":2,"byPlan":{},"returned":[],"legacyUsed":0,"legacyCounted":-3,"legacyReturned":{},"albums":{}}"#
    static let limit = Purchases.freeAlbumLimit

    /// One keychain answer the report must tell apart, with its words.
    struct Unread {
        let answer: StoredCopy<FreeAlbumLedger>
        let words: String
        let damaged: Bool
    }

    func defaults(holding json: String? = nil) -> UserDefaults {
        let suite = "albumist.tests.reportCopies.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        if let json { defaults.set(Data(json.utf8), forKey: Self.ledgerKey) }
        return defaults
    }

    /// A keychain copy of the free albums that always answers `answer` and is never written (a copy that cannot be
    /// read is never written over, B10).
    func keychain(answering answer: StoredCopy<FreeAlbumLedger>) -> LedgerKeychain.Copy {
        LedgerKeychain.Copy(queue: DispatchQueue(label: "albumist.tests.reportCopies"), read: { answer }, write: { _ in },
                            merge: { $0.merged(with: $1) })
    }

    /// The report's line once both keychain copies were read. The limit only matters when a test fails: a stand-in
    /// answers at once, and a busy Mac must not turn a slow answer into "not read yet".
    func line(_ purchases: Purchases) async -> String {
        await purchases.copiesRead(within: .seconds(30))
        return purchases.diagnosticLine
    }

    /// Z212: a damaged settings copy is named, as read, also after the merge wrote a valid count back: with an empty
    /// keychain copy and with none at all.
    @Test func aDamagedSettingsCopyIsNamed() async {
        let empty = Purchases(defaults: defaults(holding: Self.damagedSettings), keychain: keychain(answering: .none))
        let none = Purchases(defaults: defaults(holding: Self.damagedSettings))
        for (purchases, keychain) in [(empty, "missing"), (none, "none")] {
            let line = await line(purchases)
            #expect(line.contains("free albums used 0 of \(Self.limit) (stored count damaged), "), "\(keychain)")
            #expect(!line.contains("(not checkable)"), "\(keychain)")
            #expect(line.hasSuffix("stored copies as read: albums settings damaged, keychain \(keychain); films settings missing, keychain none"))
        }
    }

    /// Z212: a damaged keychain copy is named, as read, also when the settings copy repaired the count in the merge.
    @Test func aDamagedKeychainCopyIsNamed() async throws {
        let settings = defaults()
        settings.set(try JSONEncoder().encode(FreeAlbumLedger(startingWithUsed: 3)), forKey: Self.ledgerKey)
        let damaged = FreeAlbumLedger(legacyUsed: -3)
        #expect(damaged.looksDamaged)
        let purchases = Purchases(defaults: settings, keychain: keychain(answering: .readable(damaged)))
        let line = await line(purchases)
        #expect(line.contains("free albums used 3 of \(Self.limit) (stored count damaged), "))
        #expect(!line.contains("(not checkable)"))
        #expect(line.contains("stored copies as read: albums settings ok, keychain damaged;"))
        #expect(purchases.albumsUsed == 3)
    }

    /// Valid counts are never named, also past the free albums (H5 case 6): the same count in both copies.
    @Test func validCountsInBothCopiesAreNeverNamed() async throws {
        for used in [9, 10, 11] {
            let settings = defaults()
            settings.set(try JSONEncoder().encode(FreeAlbumLedger(startingWithUsed: used)), forKey: Self.ledgerKey)
            let purchases = Purchases(defaults: settings, keychain: keychain(answering: .readable(FreeAlbumLedger(startingWithUsed: used))))
            let line = await line(purchases)
            #expect(line.contains("free albums used \(used) of \(Self.limit), stored copies as read: albums settings ok, keychain ok;"))
        }
    }

    /// Z210: a keychain copy not handed out, one of a later version and bytes that are no count are told apart. Each
    /// makes the number "not checkable" (the settings copy decides it); only bytes that are no count are damaged too.
    @Test func aKeychainCopyThatCannotBeReadIsToldApart() async throws {
        let cases = [
            Unread(answer: .inaccessible, words: "not accessible", damaged: false),
            Unread(answer: .laterVersion, words: "later version", damaged: false),
            Unread(answer: .unreadable, words: "unreadable", damaged: true),
        ]
        for unread in cases {
            let settings = defaults()
            settings.set(try JSONEncoder().encode(FreeAlbumLedger(startingWithUsed: 3)), forKey: Self.ledgerKey)
            let purchases = Purchases(defaults: settings, keychain: keychain(answering: unread.answer))
            let line = await line(purchases)
            let words = unread.damaged ? " (stored count damaged) (not checkable)" : " (not checkable)"
            #expect(line.contains("free albums used 3 of \(Self.limit)\(words), "), "\(unread.words)")
            #expect(line.contains("stored copies as read: albums settings ok, keychain \(unread.words);"), "\(unread.words)")
        }
    }

    /// Z210: the report waits for the keychain's answer a while and says "not read yet" for one that has not come by
    /// then; once it is there, the line says how it read and the number holds the keychain's count.
    @Test func theReportSaysWhenTheKeychainHasNotAnsweredYet() async {
        let keychain = PurchasesKeychainTests.Keychain(holding: FreeAlbumLedger(startingWithUsed: 2), slow: true)
        let purchases = Purchases(defaults: defaults(), keychain: keychain.copy)
        await purchases.copiesRead(within: .milliseconds(200))
        let early = purchases.diagnosticLine
        keychain.answer.signal()
        #expect(early.contains("free albums used 0 of \(Self.limit) (not checkable), "))
        #expect(early.contains("stored copies as read: albums settings missing, keychain not read yet;"))
        let late = await line(purchases)
        #expect(late.contains("free albums used 2 of \(Self.limit), "))
        #expect(late.contains("stored copies as read: albums settings missing, keychain ok;"))
        await keychain.drained()
    }

    /// The free films' copies are named the same way, with the same words after their number: a keychain copy not
    /// handed out makes it "not checkable", bytes in the settings that are no count make it damaged and not checkable.
    @Test func theFilmsCopiesAreNamedToo() async {
        let films = FilmKeychain.Copy(queue: DispatchQueue(label: "albumist.tests.reportCopies.films"), read: { .inaccessible },
                                      write: { _ in }, merge: { $0.merged(with: $1) })
        let locked = await line(Purchases(defaults: defaults(), filmKeychain: films, deviceMark: { "here" }))
        #expect(locked.contains("free films used here 0 of \(FreeFilmLedger.limit) (not checkable) (slots 0, device mark read), "))
        #expect(locked.hasSuffix("; films settings missing, keychain not accessible"))

        let settings = defaults()
        settings.set(Data("[]".utf8), forKey: "purchases.films")
        let garbled = await line(Purchases(defaults: settings))
        #expect(garbled.contains("free films used here 0 of \(FreeFilmLedger.limit) (stored count damaged) (not checkable) (slots 0, "))
        #expect(garbled.hasSuffix("; films settings unreadable, keychain none"))
    }

    /// The settings copy of versions before the count was one value (three keys) is read as a copy too: fine, or
    /// damaged when its total is below 0.
    @Test func theOlderSettingsKeysAreReadAsACopy() async {
        for (used, state) in [(3, "ok"), (-3, "damaged")] {
            let settings = defaults()
            settings.set(used, forKey: "purchases.albumsUsed")
            let line = await line(Purchases(defaults: settings))
            #expect(line.contains("stored copies as read: albums settings \(state), keychain none;"), "\(used)")
        }
    }

    /// A damaged settings copy repaired by a valid keychain copy (H5 case 4): the keychain's count decides, the damage is
    /// named all the same, and reading the report again writes no copy.
    @Test func readingTheReportChangesNoCopy() async {
        let settings = defaults(holding: Self.damagedSettings)
        let keychain = PurchasesKeychainTests.Keychain(holding: FreeAlbumLedger(startingWithUsed: 4))
        let purchases = Purchases(defaults: settings, keychain: keychain.copy)
        let first = await line(purchases)
        await keychain.drained()
        let stored = settings.data(forKey: Self.ledgerKey)
        let writes = keychain.writes.count
        let second = await line(purchases)
        await keychain.drained()
        #expect(first.contains("free albums used 4 of \(Self.limit) (stored count damaged), "))
        #expect(first.contains("albums settings damaged, keychain ok;"))
        #expect(second == first)
        #expect(settings.data(forKey: Self.ledgerKey) == stored)
        #expect(keychain.writes.count == writes)
        #expect(purchases.albumsUsed == 4)
    }
}
