import Foundation
import Testing
import AlbumistTestSupport

/// The big self-test is only in Fuchs' own builds (promised to him on 27.12.2026, E30-162, E30-164), read in the app's source, as the app
/// is not built on Linux: every line of it stands behind `ALBUMIST_OWNER`, nothing of it changes the library or Albumist's database, and
/// it sends nothing. That the gate big refuses a build with it is `test_hidden_switches.py`.
struct OwnerCheckSourceTests {
    static let files = AppSource.swiftFiles(under: "App/Albumist/OwnerCheck")

    static func code(_ path: String) throws -> String { AppSource.code(try AppSource.read(path), keepStrings: true) }

    @Test func everyFileStandsBehindTheCondition() throws {
        #expect(Self.files.count >= 9, "\(Self.files)")
        for file in Self.files {
            let text = try AppSource.read(file).trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(text.hasPrefix("#if ALBUMIST_OWNER\n") && text.hasSuffix("\n#endif"), "\(file)")
        }
    }

    /// The rest of the app names it in one place, behind the same condition.
    @Test func theAppNamesItOnce() throws {
        var named: [String] = []
        for file in AppSource.swiftFiles(under: "App/Albumist") where !Self.files.contains(file) {
            let lines = try Self.code(file).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains("OwnerCheck") || line.contains("OwnerReport") || line.contains("OwnerEnvelope") {
                named.append("\(file): \(line.trimmingCharacters(in: .whitespaces))")
                #expect(index > 0 && lines[index - 1].contains("#if ALBUMIST_OWNER") && lines[index + 1].contains("#endif"), "\(file):\(index + 1)")
            }
        }
        #expect(named == ["App/Albumist/Views/SettingsView.swift: OwnerCheckSection()"], "\(named)")
    }

    /// It only looks: no call that changes Photos, and none that writes into Albumist's database. It has no network code.
    @Test func itOnlyLooks() throws {
        let never = ["PHPhotoLibrary", "PHAssetChangeRequest", "PHAssetCollectionChangeRequest", "performChanges", "InMemoryPhotoLibrary",
                     "OrganizationPlanner", ".setValue(", ".saveResult(", ".addOverride(", ".removeOverride(", ".changeOverrides(", ".ignoreAssets(",
                     ".setHome", ".saveManagedAlbum", "URLSession", "NWConnection", "CFNetwork"]
        for file in Self.files {
            let code = try Self.code(file)
            for word in never { #expect(!code.contains(word), "\(file): \(word)") }
        }
    }

    /// Neither a UI run nor the unit tests' host shows it.
    @Test func noTestSeesIt() throws {
        let store = try Self.code("App/Albumist/OwnerCheck/OwnerCheckStore.swift"), view = try Self.code("App/Albumist/OwnerCheck/OwnerCheckView.swift")
        #expect(store.contains("static var isOffered: Bool { !(UITestSupport.isRunning || Purchases.hostsUnitTests) }"))
        #expect(view.contains("if OwnerCheckStore.isOffered {"))
    }
}
