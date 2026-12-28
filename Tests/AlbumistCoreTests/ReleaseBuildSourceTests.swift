import Foundation
import Testing
import AlbumistTestSupport

/// The app built for the iPhone (Release, for a device and, in the Release smoke test, for the simulator) names nothing
/// that only the test build declares. TestFlight run 49062033169 (daily build of 13.12.2026) stopped red, without an
/// upload: `CityDayFilmView.swift` read `FilmPlayer.proofSpeed`, which `FilmPlayer.swift` declares only under
/// `#if DEBUG` („type 'FilmPlayer' has no member 'proofSpeed'“). Test gap: every test before the merge builds the
/// Debug app (Linux only parses the app, the Mac's unit and UI tests build Debug); only the Release smoke test and the
/// archive of the TestFlight run build Release, after the merge.
///
/// How it reads the app (comments and strings do not count, `AppSource.code`):
/// - A line is in a build when every `#if`, `#elseif` or `#else` around it holds there: `DEBUG` false, the simulator
///   true for the Release smoke test and false for the device, `os(iOS)` true, `canImport` true, `arch(arm64)` true.
///   A condition it does not understand is a finding of its own, so the check never guesses.
/// - A declaration only outside a build: `func`, `var`, `let`, `case` or a type, at the start of a line (a file's own)
///   or indented by 4 spaces (a member of the type or extension the file opens there), in no line of the build. A name
///   that the build declares, labels (`name:`) or binds (`name in`) anywhere counts as the build's own: another type's
///   member, a parameter or a local of the same name.
/// - In the build, such a member of `T` must not be named as `T.name`, nor in `T`'s own code as `name`, `self.name`
///   or `Self.name`; a file's own declaration not as `name`. A member reached through another value (`player.name`)
///   is not seen: the Release smoke test of the TestFlight run stays the real check.
@Suite("The app built for the iPhone names nothing that only the test build declares")
struct ReleaseBuildSourceTests {
    @Test("No line of the app's Release builds names a declaration of the test build only", arguments: Build.allCases)
    func theAppBuildsInRelease(_ build: Build) throws {
        let files = try AppSource.swiftFiles(under: "App/Albumist").map { path in
            let code = AppSource.code(try AppSource.read(path))
            return (path: path, code: code.replacingOccurrences(of: "#if ALBUMIST_OWNER", with: build == .others ? "#if DEBUG" : "#if os(iOS)"))
        }
        #expect(files.count > 100)
        let problems = ShippedBuild.problems(in: files, simulator: build == .simulator)
        #expect(problems.isEmpty, "Release build (\(build)):\n\(problems.joined(separator: "\n"))")
    }

    /// `owner`: Fuchs' own build with the big self-test (`ALBUMIST_OWNER`, App/Albumist/OwnerCheck); `others`: a build for testers and the
    /// App Store, which has nothing of it.
    enum Build: CaseIterable { case simulator, owner, others }

    /// The broken line of 13.12.2026 and its fix, in short (red and green case).
    @Test("The check finds the line that broke the daily build of 13.12.2026, and not its fix")
    func theCheckFindsTheBrokenLine() {
        let player = (path: "Player.swift", code: """
            final class FilmPlayer {
                #if DEBUG
                static var proofSpeed = 1.0
                #endif
            }
            """)
        let broken = (path: "CityDay.swift", code: """
            struct CityDayFilmView {
                var body: Double {
                    let t = started.map { context.date.timeIntervalSince($0) * FilmPlayer.proofSpeed } ?? 0
                    return t
                }
            }
            """)
        let fixed = (path: "CityDay.swift", code: """
            struct CityDayFilmView {
                var body: Double {
                    let t = started.map { context.date.timeIntervalSince($0) * Self.pace } ?? 0
                    return t
                }

                private static var pace: Double {
                    #if DEBUG
                    FilmPlayer.proofSpeed
                    #else
                    1
                    #endif
                }
            }
            """)
        for simulator in [true, false] {
            let found = ShippedBuild.problems(in: [player, broken], simulator: simulator)
            #expect(found.count == 1)
            #expect(found.first?.hasPrefix("CityDay.swift:3: FilmPlayer.proofSpeed") == true, "\(found)")
            #expect(ShippedBuild.problems(in: [player, fixed], simulator: simulator).isEmpty)
        }
    }

    @Test("A member of the test build only, named in its own type's code or as a file's own name")
    func ownTypeAndFileNames() {
        let model = (path: "Model.swift", code: """
            final class Model {
                func start() {
                    noteStart()
                    self.marks += 1
                    let shown = Self.sample
                }
            }

            #if DEBUG
            extension Model {
                func noteStart() {}
                var marks: Int { 0 }
                static let sample = 1
            }

            struct ProofLog {}
            #endif

            func report() {
                let log = ProofLog()
            }
            """)
        let found = ShippedBuild.problems(in: [model], simulator: true)
        #expect(found.map { $0.components(separatedBy: " (").first ?? "" }
                == ["Model.swift:3: noteStart", "Model.swift:4: self.marks", "Model.swift:5: Self.sample", "Model.swift:20: ProofLog"])
    }

    @Test("Names the build declares, labels or binds are its own, and another value's member is not seen")
    func theBuildsOwnNames() {
        let code = (path: "View.swift", code: """
            struct Card {
                #if DEBUG
                var count: Int { 0 }
                static var title = ""
                func mark(_ step: Int) {}
                #endif

                func show(items: [Int], title: String) {
                    let n = items.count
                    items.forEach { mark in print(mark) }
                    print(title, n)
                }
            }

            struct Other {
                var count = 0
            }
            """)
        #expect(ShippedBuild.problems(in: [code], simulator: true).isEmpty)
    }

    @Test("Which lines each Release build compiles")
    func conditions() {
        #expect(ShippedBuild.holds("DEBUG", simulator: true) == false)
        #expect(ShippedBuild.holds("!DEBUG", simulator: false) == true)
        #expect(ShippedBuild.holds("DEBUG && targetEnvironment(simulator)", simulator: true) == false)
        #expect(ShippedBuild.holds("targetEnvironment(simulator)", simulator: true) == true)
        #expect(ShippedBuild.holds("targetEnvironment(simulator)", simulator: false) == false)
        #expect(ShippedBuild.holds("targetEnvironment(simulator) || !os(iOS)", simulator: false) == false)
        #expect(ShippedBuild.holds("canImport(FoundationModels)", simulator: false) == true)
        #expect(ShippedBuild.holds("arch(x86_64)", simulator: true) == false)
        #expect(ShippedBuild.holds("(DEBUG || arch(arm64)) && !targetEnvironment(simulator)", simulator: false) == true)
        #expect(ShippedBuild.holds("swift(>=6.0)", simulator: false) == nil)

        let lines = ShippedBuild.inBuild("""
            a
            #if !DEBUG
            b
            #else
            c
            #endif
            #if DEBUG
            d
            #elseif targetEnvironment(simulator)
            e
            #else
            f
            #endif
            """, simulator: false)
        #expect(lines.inBuild == [true, true, true, true, false, true, true, false, true, false, true, true, true])
        #expect(lines.unknown.isEmpty)
        let unknown = ShippedBuild.inBuild("#if FUTURE\nx\n#endif", simulator: true)
        #expect(unknown.unknown == [1])
    }
}
