import Foundation
import Testing
import AlbumistTestSupport

/// The core tests of the merge gate run on Linux since A176 (Fuchs 22.12.2026; ui.yml, job core-linux). Code of the core
/// package that only Apple's systems compile (`#if canImport(Darwin)` and the like) is not in that build, so it needs a
/// test of the app on the Mac (`AppleOnlyCoreTests`), which every full run before a merge runs. This keeps the list of
/// such code complete: a new branch is red here until it is listed with the test that covers it.
///
/// The Mac runs the core tests themselves at night (nightly.yml) and before every upload (ci.yml).
@Suite("Code of the core package for one platform only")
struct PlatformBranchTests {
    /// File: how many conditions on the platform it has, and what tests the side Linux does not compile.
    static let known: [String: Int] = [
        // The standard library's Mutex on Apple's systems, a lock of its own on Linux: every app test uses it.
        "Sources/AlbumistCore/Concurrency/Locked.swift": 1,
        // Only `import CoreGraphics`, for CGRect and CGSize (Foundation has them on Linux).
        "Sources/AlbumistCore/Planning/UndoNote.swift": 1,
        "Sources/AlbumistTestSupport/ScreenChecks.swift": 1,
        // The system's SQLite instead of the package's: AppleOnlyCoreTests and every app test with a store.
        "Sources/AlbumistStore/SQLiteDatabase.swift": 1,
        // The safety copy is compressed and unpacked: AppleOnlyCoreTests.
        "Sources/AlbumistStore/SafetyBackup.swift": 2,
        // The folder the app shares with its sun widget: encrypted, in no backup. And iOS's name for a widget's size: AppleOnlyCoreTests.
        "Sources/AlbumistSunWidget/SunWidgetFolder.swift": 3,
        "Sources/AlbumistSunWidget/SunWidgetSize.swift": 2,
    ]

    /// Thread Sanitizer cannot see the standard library's `Mutex` on Linux and calls what two threads do under it a race (night runs 51699489425
    /// and 53067141550): a red night for nothing. `Locked` is the same lock on Apple's systems and one it knows here.
    @Test func noTestUsesTheLockThreadSanitizerCannotSee() throws {
        let files = AppSource.swiftFiles(under: "Tests") + AppSource.swiftFiles(under: "Sources")
        #expect(files.count > 300, "only \(files.count) files read")
        for file in files where !file.hasSuffix("/Concurrency/Locked.swift") {
            #expect(!AppSource.code(try AppSource.read(file)).contains(/\bMutex\s*[<(]/), "\(file)")
        }
    }

    /// The conditions of `code` that depend on the platform; one on DEBUG or the compiler does not.
    static func branches(in code: String) -> Int {
        code.split(separator: "\n").filter { line in
            let words = line.drop { $0 == " " || $0 == "\t" }
            guard words.hasPrefix("#if") || words.hasPrefix("#elseif") else { return false }
            return ["os(", "canImport(", "targetEnvironment(", "arch("].contains { words.contains($0) }
        }.count
    }

    @Test func everyBranchIsKnownAndTestedOnTheMac() throws {
        var found: [String: Int] = [:]
        for path in try AppSource.swiftFiles(under: "Sources") {
            let count = Self.branches(in: AppSource.code(try AppSource.read(path)))
            if count > 0 { found[path] = count }
        }
        #expect(found == Self.known, "a new branch needs a test in App/AlbumistTests/AppleOnlyCoreTests.swift, then a line here")
        let covered = try AppSource.read("App/AlbumistTests/AppleOnlyCoreTests.swift")
        for part in ["SafetyBackupWriter(url:", "SafetyBackup.read(from:", "SafetyBackup.restoreAtLaunch(from:", "AlbumistStore(url:", "SunWidgetFolder(",
                     "SunWidgetSize(.systemSmall)"] {
            #expect(covered.contains(part), "\(part)")
        }
    }

    /// Locks that hold a closure without a type around it: `withLock` hands it over as `inout`, so each look puts it into two more
    /// shells, and one call later runs out of the 512 KB a thread has on Apple's systems (25.12.2026, the tests' `Hook` tells more).
    /// Linux gives 8 MB and shows nothing. An array of closures and a type that holds one stay as they are.
    static func bareClosures(in code: String) -> [String] {
        code.matches(of: #/\b(?:Locked|Mutex|OSAllocatedUnfairLock)<([^\[\n][^\n]*?->[^\n]*)/#).map { String($0.output.1) }
    }

    @Test func noLockHoldsABareClosure() throws {
        for folder in ["Sources", "App", "Tests"] {
            for path in try AppSource.swiftFiles(under: folder) where !path.hasSuffix("PlatformBranchTests.swift") {
                #expect(Self.bareClosures(in: AppSource.code(try AppSource.read(path))) == [], "\(path): in a type of its own, in tests `Hook`")
            }
        }
        #expect(Self.bareClosures(in: "let a = Locked<@Sendable (Int) -> Void>({ _ in })").count == 1)
        #expect(Self.bareClosures(in: "let a = Mutex<(left: Int, then: () -> Void)?>(nil)").count == 1)
        #expect(Self.bareClosures(in: "let a = Locked<[@Sendable () -> Void]>([]), b = Locked<Int>(0)").isEmpty)
    }

    @Test func aBranchIsSeenAndOtherConditionsAreNot() {
        #expect(Self.branches(in: "#if canImport(Darwin)\nimport Darwin\n#elseif os(Linux)\n#else\n#endif\n") == 2)
        #expect(Self.branches(in: "    #if !os(Linux) && DEBUG\n    #endif\n") == 1)
        #expect(Self.branches(in: "#if DEBUG\n#elseif compiler(>=6)\n#endif\nlet a = \"x\"\n") == 0)
    }
}
