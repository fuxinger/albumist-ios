import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// BEFUNDE Z210 and Z212: the diagnostic report says how each stored copy of the free-album count read (the app's
/// settings and the keychain), before `merged` puts them together (reference A128-H5-Z204-Z198/r1, Z198 cases 1, 4, 5
/// and 6). A damaged value in either copy is named, also when the other copy repaired it; a copy that could not be read
/// makes the number "not checkable", never a number assumed for it. Nothing the app counts, decides or writes changes.
@Suite("Free albums: the stored copies in the report")
struct FreeAlbumCopyStateTests {
    static let limit = 10

    /// A copy as the app reads it (`FreeAlbumLedger.read`).
    static func read(_ json: String) -> StoredCopy<FreeAlbumLedger> {
        FreeAlbumLedger.read(Data(json.utf8))
    }

    /// The report's words for `ledger` with these two copies.
    static func text(_ ledger: FreeAlbumLedger, settings: StoredCopyState, keychain: StoredCopyState) -> String {
        ledger.diagnosticText(limit: limit, copies: StoredCopies(settings: settings, keychain: keychain))
    }

    /// Copies the app never writes, one damaged part each: the older total, a count per plan, a give-back of the older
    /// total (each below 0), and the key `legacyUsed`, which counting never reads next to `legacyCounted` and which the
    /// app always writes as what is left of the older total (Z212): another number, none, or no whole number.
    static let damaged = [
        #"{"version":2,"byPlan":{},"returned":[],"legacyUsed":0,"legacyCounted":-3,"legacyReturned":{},"albums":{}}"#,
        #"{"version":2,"byPlan":{"p":-2},"returned":[],"legacyUsed":0,"legacyCounted":0,"legacyReturned":{},"albums":{}}"#,
        #"{"version":2,"byPlan":{},"returned":[],"legacyUsed":3,"legacyCounted":3,"legacyReturned":{"x":-1},"albums":{}}"#,
        #"{"version":2,"byPlan":{},"returned":[],"legacyUsed":-5,"legacyCounted":2,"legacyReturned":{},"albums":{}}"#,
        #"{"version":2,"byPlan":{},"returned":[],"legacyUsed":7,"legacyCounted":2,"legacyReturned":{},"albums":{}}"#,
        #"{"version":2,"byPlan":{},"returned":[],"legacyCounted":2,"legacyReturned":{},"albums":{}}"#,
        #"{"version":2,"byPlan":{},"returned":[],"legacyUsed":"2","legacyCounted":2,"legacyReturned":{},"albums":{}}"#,
    ]

    /// Case 1: each damaged part is named, in the settings copy and in the keychain copy, and the copy still counts as
    /// before (Z197: a part below 0 counts as 0).
    @Test(arguments: damaged)
    func eachDamagedPartIsNamedInEitherCopy(json: String) throws {
        let copy = Self.read(json)
        let value = try #require(copy.value, "readable, counted as before")
        #expect(FreeAlbumLedger.settingsState(of: copy, carried: nil) == .damaged)
        #expect(copy.state { $0.looksDamaged } == .damaged)
        let valid = FreeAlbumLedger(startingWithUsed: 1)
        let merged = value.merged(with: valid)
        for (settings, keychain) in [(StoredCopyState.damaged, StoredCopyState.fine), (.fine, .damaged)] {
            #expect(Self.text(merged, settings: settings, keychain: keychain)
                == "free albums used \(merged.used) of \(Self.limit) (stored count damaged)")
        }
    }

    /// Case 4: one damaged copy, put together with a valid one that decides the number. The damage is named all the same
    /// (the merged value no longer shows it), and the merge gives what it gives without the report. Two valid copies
    /// that differ are no damage.
    @Test func aCopyRepairedByTheOtherIsStillNamed() throws {
        let settings = try #require(Self.read(Self.damaged[0]).value)
        let keychain = FreeAlbumLedger(startingWithUsed: 5)
        let merged = settings.merged(with: keychain)
        #expect(!merged.looksDamaged)
        #expect(merged == FreeAlbumLedger(legacyUsed: -3).merged(with: keychain))
        #expect(merged.used == 5)
        #expect(Self.text(merged, settings: .damaged, keychain: .fine) == "free albums used 5 of 10 (stored count damaged)")
        let older = try #require(Self.read(Self.damaged[3]).value)
        #expect(!older.merged(with: keychain).looksDamaged)
        #expect(Self.text(older.merged(with: keychain), settings: .fine, keychain: .damaged).contains("(stored count damaged)"))

        let three = FreeAlbumLedger.read(try JSONEncoder().encode(FreeAlbumLedger(startingWithUsed: 3)))
        #expect(three.state { $0.looksDamaged } == .fine)
        let both = try #require(three.value).merged(with: keychain)
        #expect(Self.text(both, settings: .fine, keychain: .fine) == "free albums used 5 of 10")
    }

    /// Case 5: a copy that is not there, one the keychain did not hand out, bytes that are no count, and a copy of a later
    /// version are told apart. None of the last three counts as nothing used or is ever written over (B10): the other
    /// copy decides, and the number is "not checkable". Only bytes that are no count are also damaged.
    @Test func copiesThatCannotBeReadAreToldApart() {
        let missing = FreeAlbumLedger.read(nil)
        let notAccessible = StoredCopy<FreeAlbumLedger>.inaccessible
        let noCount = Self.read("[]")
        let cut = Self.read(#"{"version":2,"byPlan":{"#)
        let later = Self.read(#"{"version":3,"byPlan":{},"returned":[],"legacyUsed":0}"#)
        #expect(missing.state { $0.looksDamaged } == .missing)
        #expect(notAccessible.state { $0.looksDamaged } == .notAccessible)
        #expect(noCount.state { $0.looksDamaged } == .unreadable)
        #expect(cut.state { $0.looksDamaged } == .unreadable)
        #expect(later.state { $0.looksDamaged } == .laterVersion)
        for copy in [notAccessible, noCount, cut, later] {
            #expect(copy.value == nil)
            #expect(!copy.mayBeWritten)
        }
        #expect(missing.mayBeWritten)

        let counted = FreeAlbumLedger(startingWithUsed: 4)
        let expected: [(StoredCopyState, String)] = [
            (.missing, ""), (.noCopy, ""), (.notAccessible, " (not checkable)"), (.laterVersion, " (not checkable)"),
            (.notReadYet, " (not checkable)"), (.unreadable, " (stored count damaged) (not checkable)"),
        ]
        for (state, words) in expected {
            #expect(Self.text(counted, settings: .fine, keychain: state) == "free albums used 4 of 10" + words, "\(state)")
            #expect(Self.text(counted, settings: state, keychain: .fine) == "free albums used 4 of 10" + words, "\(state)")
        }
        #expect(StoredCopies(settings: .unreadable, keychain: .notAccessible).description == "settings unreadable, keychain not accessible")
    }

    /// The free films' count gets the same words from its copies (second check of Z212, M3): a copy that could not be
    /// read, or not yet, makes its number "not checkable" too, never a number assumed for it; bytes that are no count
    /// are damaged as well.
    @Test func theFilmsCountGetsTheSameWords() {
        #expect(StoredCopies(settings: .missing, keychain: .noCopy).words().isEmpty)
        #expect(StoredCopies(settings: .fine, keychain: .fine).words().isEmpty)
        for state in [StoredCopyState.notAccessible, .laterVersion, .notReadYet] {
            #expect(StoredCopies(settings: .missing, keychain: state).words() == " (not checkable)", "\(state)")
        }
        #expect(StoredCopies(settings: .unreadable, keychain: .fine).words() == " (stored count damaged) (not checkable)")
        #expect(StoredCopies(settings: .fine, keychain: .fine).words(countLooksDamaged: true) == " (stored count damaged)")
        #expect(FreeFilmLedger.read(Data("[]".utf8)).state() == .unreadable)
        #expect(FreeFilmLedger.read(Data(#"{"version":99,"slots":[]}"#.utf8)).state() == .laterVersion)
    }

    /// Z210 (2): the diagnosis report waits a while for the keychain copies before it writes the purchase line, so a
    /// report made right after launch says how they read (read as source: the app builds only on a Mac).
    @Test func theReportWaitsForTheKeychainCopies() throws {
        let model = try AppSource.read("App/Albumist/Model/AppModel.swift")
        let report = AppSource.code(try #require(AppSource.body(of: "func diagnosticReport(device: String, system: String) async -> String",
                                                                 in: model)))
        let wait = try #require(report.range(of: "await Purchases.shared.copiesRead(within: .seconds(5))"))
        let line = try #require(report.range(of: "lines.append(Purchases.shared.diagnosticLine)"))
        #expect(wait.upperBound <= line.lowerBound)
    }

    /// The settings copy of versions before the count was one value: the three keys carried over, damaged or not, and
    /// no copy when none of them is there.
    @Test func theOlderSettingsKeysAreACopyToo() {
        #expect(FreeAlbumLedger.settingsState(of: .none, carried: nil) == .missing)
        #expect(FreeAlbumLedger.settingsState(of: .none, carried: FreeAlbumLedger(legacyUsed: 3)) == .fine)
        #expect(FreeAlbumLedger.settingsState(of: .none, carried: FreeAlbumLedger(legacyUsed: -3)) == .damaged)
        #expect(FreeAlbumLedger.settingsState(of: .laterVersion, carried: nil) == .laterVersion)
    }

    /// Case 6: valid counts are never named, also past the ten free albums after the purchase (9, 10, 11), whether set
    /// at once, counted per plan and per album, or read back as the app writes them.
    @Test(arguments: [9, 10, 11])
    func validCountsAreNeverNamed(used: Int) throws {
        var counted = FreeAlbumLedger(legacyUsed: 2, byPlan: ["old": 1], legacyReturned: ["x": 1])
        counted.record(plan: AlbumistID("p1"), use: FreeAlbumUse(new: used - 2))
        for ledger in [FreeAlbumLedger(startingWithUsed: used), counted] {
            #expect(ledger.used == used)
            let copy = FreeAlbumLedger.read(try JSONEncoder().encode(ledger))
            #expect(copy.state { $0.looksDamaged } == .fine)
            let value = try #require(copy.value)
            #expect(Self.text(value, settings: .fine, keychain: .fine) == "free albums used \(used) of 10")
        }
    }

    /// The mark a damaged copy carries changes no number: equal and with the same hash as the same counts read without
    /// it, the same used, left, merge and decision; `merged` and the stored form leave it behind, so the copy the app
    /// writes again is its own.
    @Test func whatTheReportSeesChangesNoNumber() throws {
        let json = #"{"version":2,"byPlan":{"p":2},"returned":[],"legacyUsed":-5,"legacyCounted":2,"legacyReturned":{},"albums":{"rom":["p1"]}}"#
        let read = try #require(Self.read(json).value)
        let same = FreeAlbumLedger(legacyUsed: 2, byPlan: ["p": 2], albums: ["rom": ["p1"]])
        #expect(read.looksDamaged && !same.looksDamaged)
        #expect(read == same)
        #expect(Set([read, same]).count == 1)
        #expect(read.used == same.used && read.remaining(limit: Self.limit) == same.remaining(limit: Self.limit))
        #expect(read.decide(FreeAlbumUse(new: 7), limit: Self.limit, purchase: .locked)
            == same.decide(FreeAlbumUse(new: 7), limit: Self.limit, purchase: .locked))
        #expect(read.merged(with: same) == same.merged(with: same))
        #expect(!read.merged(with: FreeAlbumLedger()).looksDamaged)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let written = try encoder.encode(read)
        #expect(try written == encoder.encode(same))
        let again = try #require(FreeAlbumLedger.read(written).value)
        #expect(!again.looksDamaged)
    }
}
