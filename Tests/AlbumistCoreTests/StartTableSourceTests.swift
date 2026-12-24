import Foundation
import Testing
import AlbumistTestSupport

/// The start page's tiles „Auf dem Tisch“ (A197, E30-145), as far as Linux can see them: a picture whose name is not in the catalog is an empty
/// tile, which no build reports.
@Suite("The tiles' table in the app")
struct StartTableSourceTests {
    static let catalog = AppSource.root.appending(path: "App/Albumist/Resources/Assets.xcassets/Table")

    /// The files of an image set, which name each other.
    private func files(_ name: String) throws -> [String] {
        let folder = Self.catalog.appending(path: name + ".imageset"), data = try Data(contentsOf: folder.appending(path: "Contents.json"))
        let set = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any]), images = try #require(set["images"] as? [[String: Any]])
        let named = images.compactMap { $0["filename"] as? String }
        for file in named { #expect(FileManager.default.fileExists(atPath: folder.appending(path: file).path), "\(name): \(file)") }
        return named
    }

    /// Every name `StartTableDrawing` puts together, in both languages and shapes: the pictures light and dark, a mask for each print.
    @Test func everyPictureIsInTheCatalog() throws {
        var known: Set<String> = ["TableGlobeLight"]
        for wide in ["", "Wide"] {
            for picture in ["TableGlobe", "TablePassDe", "TablePassEn", "TablePassEmptyDe", "TablePassEmptyEn", "TablePassGone"] {
                #expect(try files(picture + wide).count == 2, "\(picture + wide): light and dark")
                known.insert(picture + wide)
            }
            for (name, prints) in [("TableGlobe", wide.isEmpty ? 1 : 2), ("TablePass", wide.isEmpty ? 2 : 3), ("TablePassGone", wide.isEmpty ? 2 : 3)] {
                for number in 1...prints {
                    #expect(try files("\(name)\(wide)Print\(number)").count == 1)
                    known.insert("\(name)\(wide)Print\(number)")
                }
            }
            #expect(try files("TablePass\(wide)Stamp").count == 1)
            known.insert("TablePass\(wide)Stamp")
        }
        #expect(try files("TableGlobeLight").count == 1)
        let sets = try FileManager.default.contentsOfDirectory(atPath: Self.catalog.path).filter { $0.hasSuffix(".imageset") }
        #expect(Set(sets.map { String($0.dropLast(".imageset".count)) }) == known, "a picture nobody shows, or one that is missing")
        let view = try AppSource.read("App/Albumist/Views/Start/Tile/StartTable.swift")
        let names = ["\"TableGlobe\"", "\"TablePass\" + language", "\"TablePassEmpty\" + language", "\"TablePassGone\"", "(wide ? \"Wide\" : \"\")",
                     "? \"De\" : \"En\""]
        for name in names {
            #expect(view.contains(name), "\(name)")
        }
    }

    /// The table takes its place in the download: 2.2 MB on 24.12.2026.
    @Test func thePicturesStaySmall() throws {
        let files = try #require(FileManager.default.enumerator(at: Self.catalog, includingPropertiesForKeys: [.fileSizeKey]))
        var bytes = 0
        for case let file as URL in files { bytes += try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 }
        #expect((1_000_000...2_500_000).contains(bytes), "\(bytes)")
    }

    /// The photos on the table are those of the trips' cards: without the ones taken out, documents and suggestions put aside (Z350), and the
    /// kept globe names a trip, never a photo.
    @Test func onlyPhotosTheCardsShow() throws {
        let tile = AppSource.code(try AppSource.read("App/Albumist/Views/Start/StartWorldTile.swift"))
        #expect(tile.contains("model.proposalCoverIDs(for: trip)") && tile.contains("model.decisions[$0.id] != .reject"))
        #expect(!tile.contains(".cover") && !tile.contains("coverID(for:"))
        let store = AppSource.code(try AppSource.read("App/Albumist/Views/Start/Tile/TileGlobeStore.swift"))
        #expect(!store.contains("AssetID") && store.contains("completeFileProtectionUntilFirstUserAuthentication") && store.contains("URL.cachesDirectory"))
        let reset = try #require(AppSource.body(of: "func resetAnalysis() async -> Bool", in: try AppSource.read("App/Albumist/Model/AppModel.swift")))
        #expect(reset.contains("TileGlobeStore.shared.forget()"))
    }

    /// Only a still picture on the start page: the globe that turns, with its 170 MB, lives in its own screen, and what the tile draws with is
    /// smaller and let go of at once.
    @Test func theTileKeepsNoEarthInMemory() throws {
        for path in AppSource.swiftFiles(under: "App/Albumist/Views/Start") {
            let code = AppSource.code(try AppSource.read(path))
            for heavy in ["EarthRenderer", "EarthSurface", "EarthImages", "MTKView"] { #expect(!code.contains(heavy), "\(path): \(heavy)") }
        }
        let still = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthStill.swift"))
        #expect(still.contains("EarthImages.load(box, width: width)") && still.contains("private static let width = 2_048"))
        #expect(!still.contains("static var"))
    }

    /// The shader reads the numbers in the order Swift writes them.
    @Test func theShaderReadsWhatIsWritten() throws {
        let renderer = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthRenderer.swift"))
        let shader = try AppSource.read("App/Albumist/Map/Earth/EarthShader.swift")
        let written = try #require(AppSource.body(of: "struct Uniforms", in: renderer))
        let read = try #require(shader.components(separatedBy: "struct EarthUniforms {").last?.components(separatedBy: "};").first)
        let fields = written.matches(of: #/\b([a-z]\w*)(?=\s*[:,=])/#).map { String($0.1) }
        let wanted = read.matches(of: #/float\d?\s+(\w+);/#).map { String($0.1) }
        #expect(fields == wanted && wanted.count == 13, "\(fields) \(wanted)")
    }
}
