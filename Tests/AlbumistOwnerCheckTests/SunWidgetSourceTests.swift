import Foundation
import Testing
import AlbumistSunWidget
import AlbumistTestSupport

/// The sun widget and what prepares it (A254, E30-203), read in their source and in the project, as neither is built on Linux. That the gate big
/// refuses a build with it is `test_hidden_switches.py`; that the upload takes this one extension and no other is `test_widget_upload.py`.
struct SunWidgetSourceTests {
    static let folder = "App/Albumist/SunWidget"
    static let files = AppSource.swiftFiles(under: folder)
    static let widget = AppSource.swiftFiles(under: "\(folder)/Widget")

    /// The lines of one target of App/project.yml.
    private static func target(_ name: String) throws -> [String] {
        let project = try AppSource.read("App/project.yml").components(separatedBy: "\n")
        let start = try #require(project.firstIndex(of: "  \(name):"))
        return Array(project[(start + 1)...].prefix { $0.isEmpty || $0.hasPrefix("   ") })
    }

    private static func code(_ files: [String]) throws -> String {
        try files.map { AppSource.code(try AppSource.read($0), keepStrings: true) }.joined(separator: "\n")
    }

    @Test func everyFileStandsBehindTheCondition() throws {
        #expect((Self.files.count, Self.widget.count) == (6, 4), "\(Self.files)")
        for file in Self.files {
            let text = try AppSource.read(file).trimmingCharacters(in: .whitespacesAndNewlines)
            #expect(text.hasPrefix("#if ALBUMIST_OWNER\n") && text.hasSuffix("\n#endif"), "\(file)")
        }
    }

    /// The app holds the widget as a program of its own and none of its code; both link the one module they share.
    @Test func theProjectBuildsItApartFromTheApp() throws {
        let app = try Self.target("Albumist"), widget = try Self.target("AlbumistWidget")
        #expect(app.contains("        excludes: [SunWidget/Widget, SunWidget/SOURCE.md]") && app.contains("      - target: AlbumistWidget"))
        for line in ["    type: app-extension", "      - path: Albumist/SunWidget/Widget", "        PRODUCT_BUNDLE_IDENTIFIER: app.albumist.ios.widget",
                     "          NSExtensionPointIdentifier: com.apple.widgetkit-extension",
                     "        SWIFT_ACTIVE_COMPILATION_CONDITIONS: $(inherited) ALBUMIST_OWNER"] {
            #expect(widget.contains(line), "\(line)")
        }
        #expect(app.contains("        product: AlbumistSunWidget"))
        // Small: nothing but the shared module, no database, no map, no analysis.
        #expect(widget.filter { $0.hasPrefix("        product: ") } == ["        product: AlbumistSunWidget"])
        // Apple wants the app's own version and number in it, and iOS its text for the calendar in both.
        for key in ["        CFBundleShortVersionString: ", "        CFBundleVersion: ", "        CURRENT_PROJECT_VERSION: ", "        MARKETING_VERSION: ",
                    "        NSCalendarsFullAccessUsageDescription: "] {
            #expect(try #require(app.first { $0.hasPrefix(key) }) == widget.first { $0.hasPrefix(key) })
        }
        #expect(try AppSource.read("App/Albumist/Resources/InfoPlist.xcstrings").contains("\"NSCalendarsFullAccessUsageDescription\" : {"))
    }

    /// The folder both share needs the same right in both programs: together or not at all, as an upload with one of them alone would stop.
    @Test func bothOrNeitherHaveTheRightToTheFolder() throws {
        let own = try AppSource.read("App/Signing/Albumist.entitlements").contains("<string>\(SunWidgetFolder.group)</string>")
        let its = (try? AppSource.read("App/Signing/AlbumistWidget.entitlements"))?.contains("<string>\(SunWidgetFolder.group)</string>") ?? false
        let isNamed = try Self.target("AlbumistWidget").contains("        CODE_SIGN_ENTITLEMENTS: Signing/AlbumistWidget.entitlements")
        #expect(own == its && its == isNamed)
    }

    /// The promise: photos and appointments stay on the iPhone. The widget knows no photo library, neither program sends or logs anything of it.
    @Test func nothingLeavesTheIPhone() throws {
        for file in Self.files {
            let code = try Self.code([file])
            for word in ["URLSession", "NWConnection", "CFNetwork", "WKWebView", "import CloudKit", "NSUbiquitous", "isNetworkAccessAllowed = true", "print(",
                         "Logger(", "os_log", "UIPasteboard"] {
                #expect(!code.contains(word), "\(file): \(word)")
            }
        }
        for file in Self.widget {
            let code = try Self.code([file])
            for word in ["import Photos", "PHPhotoLibrary", "PHAsset", "UserDefaults", "import AlbumistCore", "import AlbumistMap", "import AlbumistEngine",
                         "requestFullAccess", "EKEventEditViewController", ".save(", "remove(event"] {
                #expect(!code.contains(word), "\(file): \(word)")
            }
        }
        // A photo stays off the Mac's desktop, and an appointment off a locked screen.
        let widget = try Self.code(Self.widget)
        #expect(widget.contains(".disfavoredLocations([.iPhoneWidgetsOnMac], for: [.systemMedium, .systemLarge])"))
        #expect(widget.contains(".privacySensitive(lines.isPrivate)"))
        // Nor is it read out there (BEFUNDE Z783).
        #expect(widget.contains("hidesAppointment: redaction.contains(.privacy)") && widget.components(separatedBy: ".spoken(").count == 2)
    }

    /// The calendar is asked for by the switch in the settings and nowhere else, and never written to.
    @Test func onlyTheSwitchAsksForTheCalendar() throws {
        var asking: [String] = []
        for file in AppSource.swiftFiles(under: "App/Albumist") where try Self.code([file]).contains("requestFullAccessToEvents") { asking.append(file) }
        #expect(asking == ["\(Self.folder)/SunWidgetMaker.swift"])
        #expect(try Self.code(asking).components(separatedBy: "showAppointments(isOn)").count == 2)
    }

    /// The lessons of the Mac trial (run 52217863028): a button and never a toggle, every movement within Apple's two seconds, every picture in
    /// its own colours.
    @Test func theLessonsOfTheTrial() throws {
        let code = try Self.code(Self.widget)
        #expect(code.contains("Button(intent:") && !code.contains("Toggle"))
        let moves = code.matches(of: /duration: ([0-9.]+)\)(?:\.delay\(([0-9.]+)\))?/)
        #expect(moves.count > 5)
        for match in moves { #expect((Double(match.1) ?? 9) + (match.2.flatMap { Double($0) } ?? 0) <= 2, "\(match.0)") }
        #expect(code.components(separatedBy: "Image(uiImage:").count == 2 && code.contains(".widgetAccentedRenderingMode(.fullColor)"))
    }

    /// The four free landscapes and the moon lie in the app under the names the drawing asks for.
    @Test func thePicturesAreThere() throws {
        let code = try Self.code(["\(Self.folder)/SunWidgetDrawing.swift"])
        let names = code.matches(of: /"(sun-[a-z]+)"/).map { "\($0.1).webp" }
        let pictures = try FileManager.default.contentsOfDirectory(atPath: AppSource.root.appending(path: "\(Self.folder)/Pictures").path)
        #expect(names.count == 5 && Set(pictures) == Set(names))
        let source = try AppSource.read("\(Self.folder)/SOURCE.md")
        for picture in pictures { #expect(source.contains("`\(picture)`"), "\(picture)") }
    }

    /// What goes, goes on every opening and before anything else, also while an analysis runs (BEFUNDE Z780), and whatever touches the folder
    /// waits for its turn (Z779). How the folder is changed is tested in `SunWidgetRoundTests`.
    @Test func itTidiesFirstAndTakesTurns() throws {
        let code = try Self.code(["\(Self.folder)/SunWidgetMaker.swift"])
        let tidy = try #require(code.range(of: "await maker.tidy(model)")), waits = try #require(code.range(of: "guard !wanted.isAnalyzing else"))
        let sleeps = try #require(code.range(of: "Task.sleep(")), keeps = try #require(code.range(of: "await maker.keep(model)"))
        #expect(tidy.upperBound <= waits.lowerBound && waits.upperBound <= sleeps.lowerBound && sleeps.upperBound <= keeps.lowerBound)
        for part in ["folder.clear()", ".tidy(showsAppointments: isOn)", "Self.work(order"] {
            for text in code.components(separatedBy: part).dropLast() {
                #expect(text.components(separatedBy: "\n    }\n").last?.contains("await turns.run(mayStop:") == true, "\(part)")
            }
        }
        #expect(!code.contains("folder.put(") && !code.contains("folder.write("))
        #expect(code.contains("if phase == .background { maker.isLeft() }"), "Z782")
    }

    /// Hooked in once each: the keeper at the window, the switch in the settings, the lines in the report, the wiping with a new analysis.
    @Test func theAppKeepsAndForgetsIt() throws {
        let maker = "await SunWidgetMaker.shared"
        for (file, line) in [("App/AlbumistApp.swift", ".modifier(SunWidgetKeeper())"), ("Views/SettingsView.swift", "SunWidgetSection()"),
                             ("Model/AppModel.swift", "\(maker).lines()"), ("Model/AppModel.swift", "\(maker).forget()")] {
            #expect(try Self.code(["App/Albumist/\(file)"]).components(separatedBy: line).count == 2, "\(line)")
        }
    }
}
