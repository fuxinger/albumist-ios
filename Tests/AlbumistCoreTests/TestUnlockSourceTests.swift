import Foundation
import Testing
import AlbumistTestSupport

/// The test unlock in Fuchs' own builds (Fuchs 17.12.2026, E30-86: tap „Test-Freischaltung bauen“, then „Brauchs sofort“
/// and „Ist halt meine App“), read in the app's source (the app is not built on Linux): on from the start, kept on this
/// iPhone, never read or kept by a UI run or the unit tests' host; it opens the gates of `Purchases` only (`purchaseState`
/// and the older `allows(albums:)`), never sets the purchase itself, and the UI runs' purchases have none. That the gate
/// big refuses every build with it is `test_hidden_switches.py` (`.github/hidden-switches.json`); what the gates do with it
/// is `PurchasesTestUnlockTests` on the Mac.
@Suite("Test unlock: only the gates, only in Fuchs' builds")
struct TestUnlockSourceTests {
    static func code(_ path: String, keepStrings: Bool = true) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: keepStrings)
    }

    static func squeezed(_ text: String) -> String { text.filter { !$0.isWhitespace } }

    /// The switch: on unless Fuchs switched it off on this iPhone; a UI run and the unit tests' host neither read nor keep
    /// it, so it is off there and no test sees it.
    @Test func theSwitchIsOnInFuchsBuildsAndOffInEveryTest() throws {
        let store = try Self.code("App/Albumist/Model/TestUnlockStore.swift")
        #expect(store.contains("static let key = \"purchases.testUnlock\""))
        let made = Self.squeezed(try #require(AppSource.body(of: "private init()", in: store)))
        // The value goes through a local: the Mac refuses to read an observed property before `shown` is set.
        #expect(made == "{letvalue:BoolifUITestSupport.isRunning||Purchases.hostsUnitTests{value=falsekeeps=false}else{"
                + "value=UserDefaults.standard.object(forKey:Self.key)as?Bool??truekeeps=true}unlocked=valueshown=value}", "\(made)")
        let isOn = Self.squeezed(try #require(AppSource.body(of: "var isOn: Bool", in: store)))
        #expect(isOn == "{get{unlocked}set{guardnewValue!=unlockedelse{return}unlocked=newValueifnewValue{shown=true}"
                + "guardkeepselse{return}"
                + "UserDefaults.standard.set(newValue,forKey:Self.key)}}", "\(isOn)")
        // Only the switch is kept.
        #expect(store.components(separatedBy: "forKey:").count == 3)
    }

    /// The gates: the app's purchases ask the switch, the UI runs' purchases (locked runs) do not; it opens only what the
    /// purchase opens, and `isUnlocked` (what StoreKit said) is never set from it.
    @Test func itOpensOnlyTheGates() throws {
        let purchases = try Self.code("App/Albumist/Platform/Purchases.swift")
        let shared = Self.squeezed(try #require(AppSource.body(of: "static let shared: Purchases =", in: purchases)))
        #expect(shared.contains("letpurchases=Purchases(defaults:defaults)"))
        #expect(shared.contains("letpurchases=Purchases(keychain:.device,filmKeychain:.films,deviceMark:{DeviceMark.loadOrMake()},"
                                + "testUnlock:{TestUnlockStore.shared.isOn})"))
        #expect(shared.components(separatedBy: "testUnlock:").count == 2)
        let state = Self.squeezed(try #require(AppSource.body(of: "var purchaseState: PurchaseState", in: purchases)))
        #expect(state == "{ifSelf.unlockedForUITests||testUnlocked{return.unlocked}"
                + "returnPurchaseState(isUnlocked:isUnlocked,hasRead:hasReadEntitlements)}", "\(state)")
        #expect(Self.squeezed(purchases).contains("vartestUnlocked:Bool{testUnlock?()??false}"))
        let older = Self.squeezed(try #require(AppSource.body(of: "func allows(albums: Int) -> Bool", in: purchases)))
        #expect(older.contains("unlocked:isUnlocked||Self.unlockedForUITests||testUnlocked,"))
        // Every other gate asks `purchaseState` (`decide`, the films); nothing writes the purchase from the switch.
        for line in purchases.split(separator: "\n") where line.contains("isUnlocked =") {
            #expect(!line.contains("testUnlock"), "\(line)")
        }
        for file in AppSource.swiftFiles(under: "App/Albumist") {
            let source = try Self.code(file)
            guard !file.hasSuffix("/Purchases.swift"), !file.hasSuffix("/TestUnlockStore.swift"),
                  !file.hasSuffix("/TestUnlockSection.swift") else { continue }
            #expect(!source.contains("TestUnlockStore"), "\(file)")
        }
    }

    /// Where Fuchs finds it: the settings' section „Kauf (Test)“ below „Reisefilm (Test)“ (`FilmSwitchSection` places it),
    /// shown from the moment the switch is on until the app ends (Fable 17.12.2026, K1) or after the version row opened the
    /// hidden sections; no other text speaks of it.
    @Test func itShowsOnlyInItsSection() throws {
        let settings = Self.squeezed(try Self.code("App/Albumist/Views/SettingsView.swift"))
        #expect(settings.contains("FilmSwitchSection()"))
        let hidden = Self.squeezed(try #require(AppSource.body(of: ["struct FilmSwitchSection", "var body: some View"],
                                                               in: try Self.code("App/Albumist/Views/FilmSwitchSection.swift"))))
        #expect(hidden.hasSuffix("}}TestUnlockSection()}"), "\(hidden)")
        let section = try Self.code("App/Albumist/Views/TestUnlockSection.swift")
        let body = Self.squeezed(try #require(AppSource.body(of: "var body: some View", in: section)))
        #expect(body.hasPrefix("{@Bindablevarstore=storeiffilm.revealed||store.shown{Section{"
                               + "Toggle(\"Vollversion(Test)\",isOn:$store.isOn)"), "\(body)")
        for file in AppSource.swiftFiles(under: "App/Albumist") where !file.hasSuffix("/TestUnlockSection.swift") {
            let source = try Self.code(file)
            for word in ["\"Vollversion (Test)\"", "\"Kauf (Test)\""] {
                #expect(!source.contains(word), "\(file): \(word)")
            }
        }
    }
}
