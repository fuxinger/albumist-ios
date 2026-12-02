import Foundation
import Testing
import AlbumistTestSupport

/// Every file of the app and of its unit tests imports each package module whose types it names
/// (second check of A101, round 2, S1): `ScreenImageTests+Sheets.swift` named `SortedCountCard`
/// of AlbumistEngine but imported only AlbumistCore, so the Mac build would have stopped with
/// "cannot find 'SortedCountCard' in scope". Linux only parses the app (`swiftc -parse` resolves
/// no name), so no test here saw it. Test gap: nothing compared the names a file uses with its
/// imports.
///
/// A name belongs to a module when that module alone declares it at the start of a line as
/// `public` or `open`, and the app declares no type of that name. A name after a dot is a member
/// (`SortedCountCard.Ring`); comments and strings do not count (`AppSource.code`). Members that
/// extensions add stay visible without the import (the app builds without
/// `MemberImportVisibility`), so only type names matter. The UI tests run outside the app and
/// import no package module.
@Suite("Every app file imports the package modules whose types it names")
struct AppImportsSourceTests {
    static let modules = ["AlbumistCore", "AlbumistStore", "AlbumistEngine", "AlbumistMap", "AlbumistWorldMap",
                          "AlbumistTestSupport"]
    static let folders = ["App/Albumist", "App/AlbumistTests"]

    /// Group `group` of every match of `pattern` in `text` (`^` at the start of each line).
    static func matches(_ pattern: String, in text: String, group: Int = 1) throws -> [String] {
        let regex = try NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
        let whole = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: whole).compactMap { match in
            Range(match.range(at: group), in: text).map { String(text[$0]) }
        }
    }

    /// The type names `source` declares at the start of a line as `public` or `open`
    /// (attributes before them on the same line are fine).
    static func publicTypes(in source: String) throws -> Set<String> {
        let pattern = #"^(?:@\w+(?:\([^)\n]*\))?[ \t]+)*((?:(?:public|open|final|indirect|nonisolated)[ \t]+)*)"#
            + #"(?:struct|enum|class|protocol|actor|typealias)[ \t]+([A-Za-z_]\w*)"#
        let regex = try NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
        var names: Set<String> = []
        for match in regex.matches(in: source, range: NSRange(source.startIndex..., in: source)) {
            guard let modifiers = Range(match.range(at: 1), in: source), let name = Range(match.range(at: 2), in: source)
            else { continue }
            let words = source[modifiers].split(whereSeparator: { $0 == " " || $0 == "\t" })
            if words.contains("public") || words.contains("open") { names.insert(String(source[name])) }
        }
        return names
    }

    /// Every type name `code` declares, nested or not (comments and strings blanked).
    static func declaredTypes(in code: String) throws -> Set<String> {
        Set(try matches(#"(?:^|[^\w.])(?:struct|enum|class|protocol|actor|typealias|associatedtype)[ \t]+([A-Za-z_]\w*)"#,
                        in: code))
    }

    /// The modules `code` imports (`import M`, `@testable import M`, `import struct M.Type`).
    static func imports(in code: String) throws -> Set<String> {
        Set(try matches(#"^[ \t]*(?:@\w+[ \t]+)*import[ \t]+(?:(?:struct|class|enum|protocol|typealias|func|var|let|actor)[ \t]+)?(\w+)"#,
                        in: code))
    }

    /// The names in `code` that start with a capital letter and do not follow a dot: the
    /// types it names, and words that only look like them.
    static func typeNames(in code: String) -> Set<String> {
        func isWord(_ scalar: Unicode.Scalar) -> Bool {
            scalar == "_" || ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
        }
        let scalars = Array(code.unicodeScalars)
        var names: Set<String> = []
        var index = 0
        while index < scalars.count {
            guard isWord(scalars[index]) else {
                index += 1
                continue
            }
            var end = index + 1
            while end < scalars.count, isWord(scalars[end]) { end += 1 }
            let afterDot = index > 0 && scalars[index - 1] == "."
            if !afterDot, ("A"..."Z").contains(scalars[index]) {
                var name = String.UnicodeScalarView()
                name.append(contentsOf: scalars[index..<end])
                names.insert(String(name))
            }
            index = end
        }
        return names
    }

    /// Each name that exactly one module declares (`publicTypes`) and the app does not, with
    /// that module.
    static func owners() throws -> [String: String] {
        var declaredBy: [String: Set<String>] = [:]
        for module in modules {
            for path in AppSource.swiftFiles(under: "Sources/\(module)") {
                for name in try publicTypes(in: try AppSource.read(path)) { declaredBy[name, default: []].insert(module) }
            }
        }
        var ownTypes: Set<String> = []
        for folder in folders {
            for path in AppSource.swiftFiles(under: folder) {
                ownTypes.formUnion(try declaredTypes(in: AppSource.code(try AppSource.read(path))))
            }
        }
        var owners: [String: String] = [:]
        for (name, modules) in declaredBy where modules.count == 1 && !ownTypes.contains(name) {
            owners[name] = modules.first
        }
        return owners
    }

    /// `owners()`, worked out once for all tests here (empty when a file cannot be read, which
    /// `everyFileImportsTheModulesItNames` reports).
    static let knownOwners: [String: String] = (try? owners()) ?? [:]

    /// The modules `source` names a type of (`owners`) without importing them, each with
    /// those names.
    static func missingImports(in source: String, owners: [String: String]) throws -> [String: Set<String>] {
        let code = AppSource.code(source)
        let imported = try imports(in: code)
        var missing: [String: Set<String>] = [:]
        for name in typeNames(in: code) {
            guard let module = owners[name], !imported.contains(module) else { continue }
            missing[module, default: []].insert(name)
        }
        return missing
    }

    @Test func everyFileImportsTheModulesItNames() throws {
        let owners = Self.knownOwners
        // The rule knows the type that slipped through, and enough of the others.
        #expect(owners["SortedCountCard"] == "AlbumistEngine")
        #expect(owners.count > 200, "only \(owners.count) type names of the package modules were found")
        var problems: [String] = []
        for folder in Self.folders {
            for path in AppSource.swiftFiles(under: folder) {
                let missing = try Self.missingImports(in: try AppSource.read(path), owners: owners)
                for (module, names) in missing.sorted(by: { $0.key < $1.key }) {
                    problems.append("\(path): import \(module) is missing (\(names.sorted().prefix(3).joined(separator: ", ")))")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
    }

    /// The case of S1: without its import of the engine, the file is found.
    @Test func theSheetImagesWithoutTheEngineAreFound() throws {
        let source = try AppSource.read("App/AlbumistTests/ScreenImageTests+Sheets.swift")
        #expect(source.contains("import AlbumistEngine\n"))
        let without = source.replacingOccurrences(of: "import AlbumistEngine\n", with: "")
        let missing = try Self.missingImports(in: without, owners: Self.knownOwners)
        #expect(missing["AlbumistEngine"]?.contains("SortedCountCard") == true)
    }

    /// What counts: a type name in code, not in a comment or a string, nor a member after a dot;
    /// `@testable import` is an import.
    @Test func onlyATypeNameInCodeNeedsTheImport() throws {
        let owners = ["SortedCountCard": "AlbumistEngine", "ProposalDecision": "AlbumistCore"]
        let file = """
            import SwiftUI
            import AlbumistCore
            // SortedCountCard in a comment
            let label = "SortedCountCard in a string"
            let decision = ProposalDecision.undecided
            let ring = SortedCountCard.Ring.self
            """
        #expect(try Self.missingImports(in: file, owners: owners) == ["AlbumistEngine": ["SortedCountCard"]])
        #expect(try Self.missingImports(in: "@testable import AlbumistEngine\n" + file, owners: owners).isEmpty)
        let quiet = "import AlbumistCore\n// SortedCountCard\nlet text = \"SortedCountCard\"\nlet card = model.SortedCountCard\n"
        #expect(try Self.missingImports(in: quiet, owners: owners).isEmpty)
        #expect(try Self.publicTypes(in: "@MainActor public final class Shown {}\nstruct Hidden {}\n    public struct Nested {}\n")
                == ["Shown"])
    }
}
