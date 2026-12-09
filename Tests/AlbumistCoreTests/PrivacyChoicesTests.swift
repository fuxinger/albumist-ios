import Testing
@testable import AlbumistCore

/// A more private choice of the user's stays when the copy of the decisions comes back over it
/// (second review of PRIV-14, S4; `PrivacySettings.keepingStricterChoices`, used by the restore in
/// AlbumistStore, `SafetyBackupRestoreFailureTests.aMorePrivateChoiceMadeMeanwhileStays`).
@Suite("Privacy choices made while the copy was not in")
struct PrivacyChoicesTests {
    /// Every switch of the settings is in the list, once, so a new one is never forgotten; besides
    /// the switches there are only the albums left out.
    @Test func everySwitchIsListed() {
        let standard = PrivacySettings()
        let fields = Mirror(reflecting: standard).children
        let switches = Set(fields.filter { $0.value is Bool }.compactMap(\.label))
        var listed = Set<String>()
        for path in PrivacySettings.switches {
            var changed = standard
            changed[keyPath: path].toggle()
            let differing = zip(fields, Mirror(reflecting: changed).children).filter { "\($0.0.value)" != "\($0.1.value)" }
            #expect(differing.count == 1)
            listed.formUnion(differing.compactMap { $0.0.label })
        }
        #expect(listed == switches)
        #expect(PrivacySettings.switches.count == switches.count)
        #expect(fields.count == switches.count + 1)
    }

    /// A switch turned off meanwhile that is on by default stays off; otherwise the copy's choice
    /// comes back, also one less private than the standard (a standard value stored meanwhile is no
    /// choice). Albums left out add up.
    @Test func aMorePrivateChoiceStaysAndAStandardValueChangesNothing() {
        let standard = PrivacySettings()
        for path in PrivacySettings.switches {
            for copyOn in [false, true] {
                for meanwhileOn in [false, true] {
                    var copy = standard
                    copy[keyPath: path] = copyOn
                    var meanwhile = standard
                    meanwhile[keyPath: path] = meanwhileOn
                    let turnedOff = standard[keyPath: path] && !meanwhileOn
                    let kept = copy.keepingStricterChoices(of: meanwhile)
                    #expect(kept[keyPath: path] == (turnedOff ? false : copyOn))
                }
            }
        }
        var copy = standard
        copy.excludedAlbumIDs = ["album-a"]
        copy.allowNetworkForAnalysis = true
        var meanwhile = standard
        meanwhile.excludedAlbumIDs = ["album-b"]
        #expect(copy.keepingStricterChoices(of: meanwhile).excludedAlbumIDs == ["album-a", "album-b"])
        #expect(copy.keepingStricterChoices(of: standard) == copy)
    }
}
