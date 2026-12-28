import Foundation
import Testing
import AlbumistTestSupport

/// The movement test of the window widget (A213, E30-181), read in its source and in the project, as neither is built on Linux. That the gate big
/// refuses a build with it is `test_hidden_switches.py`; that the upload takes this one extension and no other is `test_widget_upload.py`.
struct OwnerWidgetSourceTests {
    static let folder = "App/Albumist/OwnerWidget"
    static let files = AppSource.swiftFiles(under: folder)

    /// The lines of one target of App/project.yml.
    static func target(_ name: String) throws -> [String] {
        let project = try AppSource.read("App/project.yml").components(separatedBy: "\n")
        let start = try #require(project.firstIndex(of: "  \(name):"))
        return Array(project[(start + 1)...].prefix { $0.isEmpty || $0.hasPrefix("   ") })
    }

    @Test func everyFileStandsBehindTheCondition() throws {
        #expect(Self.files.count == 5, "\(Self.files)")
        for file in Self.files {
            let text = try AppSource.read(file).trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(text.hasPrefix("#if ALBUMIST_OWNER\n") && text.hasSuffix("\n#endif"), "\(file)")
        }
    }

    /// The app holds the widgets as a program of their own and none of their code; with the condition both are built.
    @Test func theProjectBuildsItApartFromTheApp() throws {
        let app = try Self.target("Albumist"), widget = try Self.target("AlbumistWidget")
        #expect(app.contains("        excludes: [OwnerWidget]") && app.contains("      - target: AlbumistWidget"))
        for line in ["    type: app-extension", "      - path: Albumist/OwnerWidget", "        PRODUCT_BUNDLE_IDENTIFIER: app.albumist.ios.widget",
                     "          NSExtensionPointIdentifier: com.apple.widgetkit-extension",
                     "        SWIFT_ACTIVE_COMPILATION_CONDITIONS: $(inherited) ALBUMIST_OWNER"] {
            #expect(widget.contains(line), "\(line)")
        }
        // Apple wants the app's own version and number in it.
        for key in ["        CFBundleShortVersionString: ", "        CFBundleVersion: ", "        CURRENT_PROJECT_VERSION: ", "        MARKETING_VERSION: "] {
            #expect(try #require(app.first { $0.hasPrefix(key) }) == widget.first { $0.hasPrefix(key) })
        }
        // No right of its own, so no folder it could share with the app.
        #expect(!widget.contains { $0.contains("entitlements") || $0.contains("ENTITLEMENTS") })
        for file in AppSource.swiftFiles(under: "App/Albumist") where !Self.files.contains(file) {
            let code = AppSource.code(try AppSource.read(file))
            #expect(!code.contains("WidgetTap") && !code.contains("MovementTest"), "\(file)")
        }
    }

    /// A free sample photo and numbers: nothing of the library, no network, nothing the app could read.
    @Test func itKnowsNothingOfTheLibrary() throws {
        for file in Self.files {
            let code = AppSource.code(try AppSource.read(file), keepStrings: true)
            for word in ["import Photos", "PHPhotoLibrary", "PHAsset", "URLSession", "NWConnection", "CFNetwork", "forSecurityApplicationGroupIdentifier",
                         "suiteName", "import Albumist", "Link(", "widgetURL", "UserDefaults"] {
                #expect(!code.contains(word), "\(file): \(word)")
            }
        }
    }

    /// The lessons of the Mac trial (run 52217863028): a button and never a toggle, every movement within Apple's two seconds, every picture there.
    @Test func theLessonsOfTheTrial() throws {
        let code = try Self.files.map { AppSource.code(try AppSource.read($0), keepStrings: true) }.joined(separator: "\n")
        #expect(code.contains("Button(intent:") && !code.contains("Toggle"))
        for match in code.matches(of: /duration: ([0-9.]+)\)(?:\.delay\(([0-9.]+)\))?/) {
            #expect((Double(match.1) ?? 9) + (match.2.flatMap { Double($0) } ?? 0) <= 2, "\(match.0)")
        }
        let pictures = Set(try FileManager.default.contentsOfDirectory(atPath: AppSource.root.appending(path: "\(Self.folder)/Pictures").path))
        let named = ["photo", "photo-dazzled", "panes"] + ["light", "dark"].flatMap { look in
            ["shade", "wall-open", "wall-dazzled", "wall-closed"].map { "\(look)-\($0)" }
        }
        #expect(pictures == Set(named.map { "\($0).webp" }))
        for name in ["photo", "photo-dazzled", "panes"] { #expect(code.contains("WindowPicture(name: \"\(name)\")"), "\(name)") }
        for name in ["shade", "wall-open", "wall-dazzled", "wall-closed"] { #expect(code.contains("WindowPicture(name: \"\\(look)-\(name)\")"), "\(name)") }
    }

    /// Four ways, one tap: without the four of them the recording cannot say which way is left when the shade jumps.
    @Test func theFourWays() throws {
        let bars = AppSource.code(try AppSource.read("\(Self.folder)/BarsTestView.swift"), keepStrings: true)
        for way in ["block.offset(x: isOpen ? way : 0).animation(", ".id(isOpen).transition(.push(", "block.opacity(isOpen ? 0 : 1)",
                    "{ block.offset(x: isOpen ? way : 0) }"] {
            #expect(bars.contains(way), "\(way)")
        }
    }
}
