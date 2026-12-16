import Foundation
import Testing
import AlbumistTestSupport

/// Befund Z199: "Albumist löscht oder verändert nie Originalfotos. Es legt nur Alben und Ordner an
/// und entfernt nur diese." The App does not build on Linux, so its code is read (`AppSource`,
/// comments and strings left out): every request that changes Photos stands only where it may.
/// A photo is made only by "Mit Beispielfotos ausprobieren" (`SamplePhotos.save`) and by the
/// simulator's demo library (`DemoLibrary`, simulator builds only), deleted only by "Beispielfotos
/// wieder entfernen" (`SamplePhotos.delete`, only what `SampleLibrary.checkedDeletion` lets go,
/// `SampleLibraryTests`) and never edited; albums and folders change only in `PhotoKitLibrary`
/// and when the sample photos go. In the tests one more place makes photos: the Mac proof with real
/// free files (`RealFilesProofTests.put`, A140, Fuchs' Ja to A140-ECHTE-TESTDATEN/r1) puts
/// freely licensed files into the simulator's Photos, only in `mac-proof.yml` (`FilmProofGate`),
/// never in CI, a build or on an iPhone. A request anywhere else turns this test red, and so does
/// one more in a place where it may stand: the counts of today are part of the rule.
@Suite("Photos change only where they may (Z199)")
struct PhotoChangeSourceTests {
    /// One kind of change: the names that make it, the declarations they may stand in per file
    /// (an empty path is the whole file) and how often they stand in the App today (nil: not counted).
    struct Rule: Sendable {
        let what: String
        let names: [String]
        let places: [String: [[String]]]
        let count: Int?
    }

    static let samplePhotos = "App/Albumist/Platform/SamplePhotos.swift"
    static let demoLibrary = "App/Albumist/Platform/DemoLibrary.swift"
    static let photoKitLibrary = "App/Albumist/Platform/PhotoKitLibrary.swift"
    static let sampleDelete = ["nonisolated static func delete(assets:"]
    static let demoSaves = [["nonisolated static func save(_ items:"], ["nonisolated static func save(video url:"]]
    static let realFilesProof = "App/AlbumistTests/RealFiles/RealFilesProofTests.swift"
    static let realFilesPut = [["static func put(_ local: URL, file: RealFile"]]

    static let rules: [Rule] = [
        Rule(what: "a new photo", names: ["PHAssetCreationRequest"],
             places: [samplePhotos: [["nonisolated static func save(_ items:"]], demoLibrary: demoSaves,
                      realFilesProof: realFilesPut], count: 4),
        Rule(what: "a photo changed or deleted", names: ["PHAssetChangeRequest", "deleteAssets"],
             places: [samplePhotos: [sampleDelete]], count: 2),
        Rule(what: "a photo edited, saved or put in a project",
             names: ["PHContentEditingOutput", "contentEditingOutput", "revertAssetContentToOriginal", "PHProjectChangeRequest",
                     "UIImageWriteToSavedPhotosAlbum", "UISaveVideoAtPathToSavedPhotosAlbum"],
             places: [:], count: 0),
        Rule(what: "a change sent to Photos", names: ["performChanges", "performChangesAndWait"],
             places: [photoKitLibrary: [["static func change("]], demoLibrary: demoSaves, realFilesProof: realFilesPut],
             count: 4),
        Rule(what: "an album or folder changed", names: ["PHAssetCollectionChangeRequest", "PHCollectionListChangeRequest"],
             places: [photoKitLibrary: [[]], samplePhotos: [sampleDelete]], count: nil),
    ]

    /// What one rule finds in one file.
    struct Finding {
        /// "path:line: name (what)" for every name outside the declarations it may stand in.
        var strays: [String] = []
        var found = 0
        /// Declarations the rule names in this file that are not there (moved or renamed?).
        var missing: [String] = []
    }

    /// Where `name` stands in `code` as a whole name (not part of a longer one), in Unicode scalars.
    static func places(of name: String, in code: String) -> [Int] {
        code.ranges(of: name).compactMap { range in
            let before = code[..<range.lowerBound].unicodeScalars.last
            let after = code[range.upperBound...].unicodeScalars.first
            guard !isNamePart(before), !isNamePart(after) else { return nil }
            return code.unicodeScalars.distance(from: code.unicodeScalars.startIndex, to: range.lowerBound)
        }
    }

    static func isNamePart(_ scalar: Unicode.Scalar?) -> Bool {
        guard let scalar else { return false }
        return scalar == "_" || CharacterSet.alphanumerics.contains(scalar)
    }

    /// The names of `rule` in `source` (the file at `path`): how many, and those outside the declarations they may stand in.
    static func check(_ rule: Rule, path: String, source: String) -> Finding {
        var finding = Finding()
        // Most files hold none of the names and no place of the rule: nothing to read.
        guard rule.places[path] != nil || rule.names.contains(where: { source.contains($0) }) else { return finding }
        let code = AppSource.code(source)
        var allowed: [Range<Int>] = []
        for declaration in rule.places[path] ?? [] {
            if declaration.isEmpty {
                allowed.append(0..<code.unicodeScalars.count)
            } else if let range = AppSource.bodyRange(of: declaration, in: source) {
                allowed.append(range)
            } else {
                finding.missing.append(declaration.joined(separator: " › "))
            }
        }
        for name in rule.names {
            for offset in places(of: name, in: code) {
                finding.found += 1
                guard !allowed.contains(where: { $0.contains(offset) }) else { continue }
                let line = source.unicodeScalars.prefix(offset).filter { $0 == "\n" }.count + 1
                finding.strays.append("\(path):\(line): \(name) (\(rule.what))")
            }
        }
        return finding
    }

    /// Every Swift file of the App and the packages, the App's tests included: Photos has no other door.
    @Test func everyChangeOfPhotosStandsWhereItMay() throws {
        let files = AppSource.swiftFiles(under: "App") + AppSource.swiftFiles(under: "Sources")
        #expect(files.count > 300, "the App and the packages hold \(files.count) Swift files: the wrong root?")
        var found = Dictionary(uniqueKeysWithValues: Self.rules.map { ($0.what, 0) })
        var strays: [String] = []
        for path in files {
            let source = try AppSource.read(path)
            for rule in Self.rules {
                let finding = Self.check(rule, path: path, source: source)
                found[rule.what, default: 0] += finding.found
                strays += finding.strays
                #expect(finding.missing.isEmpty, "\(path): no \(finding.missing) any more (moved or renamed?): update the rule")
            }
        }
        #expect(strays.isEmpty, "a change of Photos outside the places it may stand: \(strays)")
        for rule in Self.rules {
            guard let count = rule.count else { continue }
            #expect(found[rule.what] == count, """
                \(rule.what): \(found[rule.what] ?? 0) times in the App, \(count) expected. A new one needs Fuchs' word and \
                its reason here first ("Schutz der Fotos" in CLAUDE.md): Albumist changes no photo of the user's.
                """)
        }
        for (path, _) in Self.rules.flatMap(\.places) {
            #expect(files.contains(path), "\(path) is gone: update the rules")
        }
    }

    /// The only deletion of photos takes exactly what the checked rule lets go: the sample photos
    /// Albumist added itself and still finds as such (`SampleLibrary.checkedDeletion`).
    @Test func theOnlyDeletionTakesTheCheckedSamplePhotosOnly() throws {
        let source = try AppSource.read(Self.samplePhotos)
        let body = AppSource.code(try #require(AppSource.body(of: Self.sampleDelete, in: source)))
        let lines = body.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        #expect(lines.contains("let checked = SampleLibrary.checkedDeletion(photos: photos, albums: albums, folders: folders)"))
        #expect(lines.contains("let goingPhotos = checked.assets.sorted().compactMap { byAsset[$0] }"))
        #expect(lines.contains("if !goingPhotos.isEmpty { PHAssetChangeRequest.deleteAssets(goingPhotos as NSArray) }"))
    }

    /// The demo library makes photos only in simulator builds: the whole file is inside
    /// `#if targetEnvironment(simulator)`, with no other branch.
    @Test func theDemoPhotosAreMadeInTheSimulatorOnly() throws {
        let code = AppSource.code(try AppSource.read(Self.demoLibrary))
        let lines = code.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        #expect(lines.first == "#if targetEnvironment(simulator)")
        #expect(lines.last == "#endif")
        #expect(lines.filter { $0.hasPrefix("#if") }.count == lines.filter { $0.hasPrefix("#endif") }.count)
        #expect(!lines.contains { $0.hasPrefix("#else") || $0.hasPrefix("#elseif") })
    }

    /// The check itself, on made-up code: a deletion of photos in a new place is found; the same
    /// words in a comment, in a string, inside a longer name or where they may stand are not.
    @Test func aChangeOfPhotosInANewPlaceIsFound() throws {
        let rule = try #require(Self.rules.first { $0.names.contains("deleteAssets") })
        let stray = """
            final class Tidy {
                func emptyBin(_ old: [PHAsset]) {
                    // PHAssetChangeRequest.deleteAssets(old) is in this comment only.
                    let words = "PHAssetChangeRequest.deleteAssets"
                    let helper = MyPHAssetChangeRequestHelper()
                    PHAssetChangeRequest.deleteAssets(old as NSArray)
                }
            }
            """
        let found = Self.check(rule, path: "App/Albumist/Model/Tidy.swift", source: stray)
        #expect(found.strays == ["App/Albumist/Model/Tidy.swift:6: PHAssetChangeRequest (a photo changed or deleted)",
                                 "App/Albumist/Model/Tidy.swift:6: deleteAssets (a photo changed or deleted)"])
        #expect(found.found == 2)
        let allowed = """
            enum SamplePhotos {
                nonisolated static func delete(assets: [String], collections: [String]) async throws -> Set<String> {
                    PHAssetChangeRequest.deleteAssets(going as NSArray)
                }
                func other() { PHAssetChangeRequest.deleteAssets(more as NSArray) }
            }
            """
        let sample = Self.check(rule, path: Self.samplePhotos, source: allowed)
        #expect(sample.found == 4 && sample.strays.count == 2 && sample.strays.allSatisfy { $0.contains(":5: ") })
        let moved = Self.check(rule, path: Self.samplePhotos, source: "enum SamplePhotos { func removeAll() { PHAssetChangeRequest.x() } }")
        #expect(moved.missing == ["nonisolated static func delete(assets:"])
        let folders = try #require(Self.rules.first { $0.names.contains("PHCollectionListChangeRequest") })
        let library = Self.check(folders, path: Self.photoKitLibrary, source: "func anything() { PHCollectionListChangeRequest(for: list) }")
        #expect(library.strays.isEmpty && library.found == 1)
    }
}
