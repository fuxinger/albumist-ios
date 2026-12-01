import Foundation
import Testing
import AlbumistTestSupport

/// Senior review 29.11.2026, S-07 (App Store 2.5.1) and K6 (security): the hang diagnosis of UI
/// runs looks up `swift_demangle` with `dlsym`, suspends the main thread and calls a UIKit method
/// by selector. It only runs in UI runs, but it was compiled into the App Store build too. Read as
/// source: every such call sits inside `#if DEBUG`, in every Swift file of the app.
@Suite("Diagnostic calls only in debug builds")
struct ReleaseBuildDiagnosticCallsTests {
    static let calls = ["dlsym(", "dlopen(", "thread_suspend(", "thread_get_state(", "NSSelectorFromString("]

    /// Lines (1-based) of `source` that sit inside an `#if DEBUG` branch (not its `#else`).
    static func debugOnlyLines(_ source: String) -> Set<Int> {
        var stack: [Bool] = [], lines = Set<Int>()
        for (index, raw) in source.components(separatedBy: "\n").enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#if ") {
                stack.append(line == "#if DEBUG")
            } else if line.hasPrefix("#elseif "), !stack.isEmpty {
                stack[stack.count - 1] = line == "#elseif DEBUG"
            } else if line == "#else", !stack.isEmpty {
                stack[stack.count - 1] = false
            } else if line == "#endif", !stack.isEmpty {
                stack.removeLast()
            } else if stack.contains(true) {
                lines.insert(index + 1)
            }
        }
        return lines
    }

    @Test func theAppStoreBuildHasNoDiagnosticCalls() throws {
        let files = AppSource.swiftFiles(under: "App/Albumist")
        #expect(files.count > 50)
        var found = 0
        for path in files {
            let source = try AppSource.read(path)
            let debug = Self.debugOnlyLines(source)
            for (index, line) in source.components(separatedBy: "\n").enumerated() {
                let code = line.components(separatedBy: "//").first ?? line
                for call in Self.calls where code.contains(call) {
                    found += 1
                    #expect(debug.contains(index + 1), "\(path):\(index + 1): \(call) outside #if DEBUG")
                }
            }
        }
        // The hang diagnosis still has them for UI runs (built as Debug).
        #expect(found >= 4)
    }

    @Test func theLineReaderKnowsDebugFromElse() {
        let source = "a\n#if DEBUG\nb\n#if arch(arm64)\nc\n#endif\n#else\nd\n#endif\ne"
        #expect(Self.debugOnlyLines(source) == [3, 5])
    }
}
