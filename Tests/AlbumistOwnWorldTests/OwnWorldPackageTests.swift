import Foundation
import Testing
@testable import AlbumistOwnWorld

/// The file with the landscape (A244): taken whole and right, or not at all; and what its page may read afterwards.
struct OwnWorldPackageTests {
    /// A zip as Python and the shell write them, its files lying in it as they are.
    static func zip(_ files: [(name: String, bytes: Data)], method: UInt16 = 0) -> Data {
        func put(_ value: some FixedWidthInteger, into data: inout Data) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        var whole = Data(), list = Data()
        for (name, bytes) in files {
            let start = UInt32(whole.count), sum = OwnWorldArchive.checksum(bytes), title = Data(name.utf8)
            func head(_ data: inout Data) {
                for value in [UInt16(20), 0, method, 0, 0] { put(value, into: &data) }
                for value in [sum, UInt32(bytes.count), UInt32(bytes.count)] { put(value, into: &data) }
                for value in [UInt16(title.count), 0] { put(value, into: &data) }
            }
            put(UInt32(0x0403_4b50), into: &whole)
            head(&whole)
            whole.append(title + bytes)
            put(UInt32(0x0201_4b50), into: &list)
            put(UInt16(20), into: &list)
            head(&list)
            for value in [UInt16(0), 0, 0] { put(value, into: &list) }
            for value in [UInt32(0), start] { put(value, into: &list) }
            list.append(title)
        }
        let first = UInt32(whole.count)
        whole.append(list)
        put(UInt32(0x0605_4b50), into: &whole)
        for value in [UInt16(0), 0, UInt16(files.count), UInt16(files.count)] { put(value, into: &whole) }
        for value in [UInt32(list.count), first] { put(value, into: &whole) }
        put(UInt16(0), into: &whole)
        return whole
    }

    static let label = Data("""
        {"nummer":2,"ort":"Bora Bora","quellen":["Höhen: Muster"],"fotos":[
         {"datei":"fotos/a.jpg","halt":0,"wer":"Ana Muster","lizenz":"CC0","woher":"https://example.org/a"},
         {"datei":"fotos/fehlt.jpg","halt":1,"wer":"","lizenz":"CC0","woher":""}]}
        """.utf8)
    static let files: [(name: String, bytes: Data)] = [
        ("welt/index.html", Data("<!DOCTYPE html>".utf8)), ("welt/welt.js", Data("1".utf8)), ("welt/a0.webp", Data((0..<5_000).map { UInt8($0 % 251) })),
        ("welt/fotos/a.jpg", Data([1, 2, 3])), ("welt/leer.json", Data()), ("welt/paket.json", label),
    ]

    struct Place {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("welt-\(UUID().uuidString)", isDirectory: true)
        var shelf: OwnWorldShelf { OwnWorldShelf(folder: folder.appendingPathComponent("regal", isDirectory: true)) }

        func load(_ data: Data) throws -> OwnWorldPackage {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent("datei.zip")
            try data.write(to: file)
            return try shelf.load(file)
        }

        func problem(_ data: Data) -> OwnWorldShelf.Problem? {
            do { _ = try load(data) } catch { return error as? OwnWorldShelf.Problem }
            return nil
        }

        func clear() { try? FileManager.default.removeItem(at: folder) }
    }

    @Test func aWholeFileIsTaken() throws {
        let place = Place()
        defer { place.clear() }
        #expect(place.shelf.package() == nil)
        let package = try place.load(Self.zip(Self.files))
        #expect(package.number == 2 && package.place == "Bora Bora" && package.sources == ["Höhen: Muster"])
        #expect(package.photos.map(\.file) == ["fotos/a.jpg"] && package.photos.first?.line == "Foto: Ana Muster, CC0")
        #expect(package.files.count == Self.files.count && package.bytes == Self.files.map(\.bytes.count).reduce(0, +))
        #expect(place.shelf.package() == package)
        let files = place.shelf.files(of: package)
        for (name, bytes) in Self.files { #expect(files.bytes(of: String(name.dropFirst(5))) == bytes) }
        place.shelf.remove()
        #expect(place.shelf.package() == nil && files.bytes(of: "index.html") == nil)
    }

    /// Wherever a download stops, the file is refused, and what was there before stays.
    @Test func halfAFileIsRefused() throws {
        let place = Place(), whole = Self.zip(Self.files)
        defer { place.clear() }
        let before = try place.load(whole)
        for count in [0, 3, 4, 40, 200, whole.count / 2, whole.count - 23, whole.count - 1] {
            let problem = place.problem(whole.prefix(count))
            #expect(problem == .archive(count < 4 ? .noArchive : .cutOff), "\(count): \(String(describing: problem))")
        }
        #expect(place.shelf.package() == before)
    }

    @Test func oneWrongByteIsFound() throws {
        let place = Place()
        defer { place.clear() }
        var broken = Self.zip(Self.files)
        let at = try #require(broken.range(of: Self.files[2].bytes.prefix(40)))
        broken[at.lowerBound + 900] ^= 1
        #expect(place.problem(broken) == .archive(.damaged("welt/a0.webp")))
        #expect(place.shelf.package() == nil)
    }

    @Test func otherFilesAreRefused() {
        let place = Place()
        defer { place.clear() }
        #expect(place.problem(Data("ein Brief, kein Archiv".utf8)) == .archive(.noArchive))
        #expect(place.problem(Self.zip([("welt/welt.js", Data([1]))])) == .noWorld)
        #expect(place.problem(Self.zip(Self.files, method: 8)) == .archive(.otherwisePacked))
        #expect(place.problem(Self.zip([])) == .archive(.noArchive))
        for name in ["../index.html", "welt/../../x", "/index.html", "welt//x", "welt/.versteckt", "a\\b"] {
            #expect(place.problem(Self.zip([("index.html", Data()), (name, Data([1]))])) == .archive(.unsafeName), "\(name)")
        }
        #expect(place.problem(Self.zip([("index.html", Data()), ("index.html", Data([1]))])) == .archive(.otherwisePacked))
    }

    /// The first edition says nothing about itself, and one without the folder around it is right as well.
    @Test func aFileWithoutALabel() throws {
        let place = Place()
        defer { place.clear() }
        let package = try place.load(Self.zip([("index.html", Data([1])), ("welt.js", Data([2]))]))
        #expect(package.number == nil && package.photos.isEmpty && Set(package.files.keys) == ["index.html", "welt.js"])
    }

    /// iOS or a full iPhone took a file away: the landscape counts as not there.
    /// The trip it brings plays in its film, also after a new start of the app; one that cannot be played is left out alone.
    @Test func theLandscapeBringsItsTrip() throws {
        let halte = #"{"name":"A","ort":[10,20],"hoehe":4,"sehenswert":false},{"name":"B","ort":[10.02,20],"hoehe":2.5,"sehenswert":true}"#
        func package(_ trip: String) throws -> (OwnWorldPackage, OwnWorldPackage?) {
            let place = Place()
            defer { place.clear() }
            var files = Self.files.filter { $0.name != "welt/paket.json" }
            files.append((name: "welt/paket.json", bytes: Data(#"{"nummer":3,"ort":"Insel","reise":\#(trip)}"#.utf8)))
            return (try place.load(Self.zip(files)), place.shelf.package())
        }
        let (taken, kept) = try package(#"{"halte":[\#(halte)],"strassen":[[[10,20],[10.01,20.001],[10.02,20]]],"vorbei":[[[10.01,20.001]]]}"#)
        let trip = try #require(taken.trip)
        #expect(kept == taken && trip.places.map(\.name) == ["A", "B"] && trip.places.map(\.isSight) == [false, true])
        #expect(trip.roads?.map(\.count) == [3] && trip.vias.map(\.count) == [1] && trip.stops[1].height == 2.5)
        #expect(try package(#"{"halte":[\#(halte)]}"#).0.trip?.roads == nil)
        #expect(try package(#"{"halte":[\#(halte)]}"#).0.trip?.places.count == 2)
        for wrong in ["null", "7", "{}", #"{"halte":[]}"#, #"{"halte":[\#(halte)],"strassen":[[[10,20,3]]]}"#,
                      #"{"halte":[\#(halte)],"strassen":[[[91,20]]]}"#, #"{"halte":[\#(halte)],"strassen":[[],[]]}"#,
                      #"{"halte":[\#(halte)],"vorbei":[[[10]]]}"#, #"{"halte":[{"name":"A","ort":[10],"hoehe":4,"sehenswert":false},\#(halte)]}"#] {
            let (taken, kept) = try package(wrong)
            #expect(taken.trip == nil && kept == taken && taken.number == 3 && taken.place == "Insel", "\(wrong)")
        }
    }

    @Test func aMissingFileLater() throws {
        let place = Place()
        defer { place.clear() }
        let package = try place.load(Self.zip(Self.files)), script = place.shelf.files(of: package).root.appendingPathComponent("welt.js")
        try Data().write(to: script)
        #expect(place.shelf.package() == nil)
        try FileManager.default.removeItem(at: script)
        #expect(place.shelf.package() == nil)
        _ = try place.load(Self.zip(Self.files))
        #expect(place.shelf.package() == package)
    }

    @Test func thePageReadsItsOwnFilesOnly() throws {
        let place = Place()
        defer { place.clear() }
        let files = place.shelf.files(of: try place.load(Self.zip(Self.files)))
        func answer(_ address: String) throws -> OwnWorldFiles.Answer? { files.answer(to: try #require(URL(string: address))) }
        #expect(try answer(OwnWorldFiles.start)?.type == "text/html; charset=utf-8")
        #expect(try answer("welt://insel/welt.js?v=3")?.type == "text/javascript; charset=utf-8")
        #expect(try answer("welt://insel/a0.webp")?.type == "image/webp")
        #expect(try answer("welt://insel/fotos/a.jpg")?.type == "image/jpeg")
        for address in ["welt://insel/fehlt.webp", "welt://insel/", "welt://insel/../datei.zip", "welt://insel/%2e%2e/datei.zip",
                        "welt://insel/verzeichnis.json", "https://insel/index.html", "file:///etc/hosts"] {
            #expect(try answer(address) == nil, "\(address)")
        }
    }

    /// WebKit refuses a list as soon as one of its patterns holds what it does not know (it knows `. [a-b] (abc) + * ? ^ $`), and then no
    /// page is shown at all.
    @Test func theNetworkIsShutOffInWebKitsWords() throws {
        struct Rule: Decodable {
            var trigger: [String: String]
            var action: [String: String]
        }
        let rules = try JSONDecoder().decode([Rule].self, from: Data(OwnWorldFiles.shutOff.utf8))
        let patterns = try rules.map { try #require($0.trigger["url-filter"]) }
        #expect(!rules.isEmpty && rules.allSatisfy { $0.action == ["type": "block"] && $0.trigger.count == 1 })
        func isTaken(_ pattern: String) -> Bool { !pattern.contains { "|{}\\".contains($0) } }
        #expect(patterns.allSatisfy(isTaken), "\(patterns)")
        // The one the Mac run saw refused; WebKitGTK says "Disjunctions are not supported yet" to it and takes today's.
        #expect(!isTaken("^(https?|wss?|ftp)://"))
        func isShut(_ address: String) throws -> Bool { try patterns.contains { try address.firstMatch(of: Regex($0)) != nil } }
        for address in ["http://a.de/", "https://a.de/b?c=welt:", "ws://a.de", "wss://a.de/x", "ftp://a.de"] { #expect(try isShut(address), "\(address)") }
        for address in [OwnWorldFiles.start, "welt://insel/https.js", "blob:welt://insel/1", "data:image/png;base64,ftp"] {
            #expect(try !isShut(address), "\(address)")
        }
    }

    /// The names of the real landscape's files (its second edition, 28.12.2026; its maps are never in this repository): every one of them
    /// is taken, found and handed to the page as what it is.
    @Test func everyFileOfTheRealLandscapeIsAnswered() throws {
        var types: [String: String] = [:]
        func add(_ type: String, _ names: [String]) { for name in names { types[name] = type } }
        for kind in ["a", "f", "h"] {
            add("image/webp", (0..<7).map { "\(kind)\($0).webp" })
            add("image/webp", (0..<8).flatMap { ["b_\(kind)\($0).webp", "m_\(kind)\($0).webp"] })
        }
        add("image/webp", (0..<8).map { "m_kd\($0).webp" } + ["bo.webp", "kd1.webp", "kd2.webp", "kd3.webp", "kt.webp", "ri.webp", "wk.webp"])
        add("image/png", (0..<8).map { "m_ka\($0).png" } + (0..<4).map { "b_kr\($0).png" })
        add("image/png", ["g3.png", "haus.png", "ka.png", "kr.png", "n2.png", "w2.png", "w3.png"])
        add("text/javascript; charset=utf-8", ["kamera.js", "licht.js", "welt.js"])
        add("application/json; charset=utf-8", ["angaben.json", "paket.json"])
        add("text/html; charset=utf-8", ["index.html"])
        #expect(types.count == 109)

        let place = Place()
        defer { place.clear() }
        let bytes = types.keys.sorted().map { (name: "welt/\($0)", bytes: $0 == "paket.json" ? Self.label : Data("inhalt von \($0)".utf8)) }
        let package = try place.load(Self.zip(bytes)), files = place.shelf.files(of: package)
        #expect(package.files.count == 109 && package.number == 2)
        for (name, type) in types {
            #expect(files.answer(to: try #require(URL(string: "welt://insel/\(name)")))?.type == type, "\(name)")
        }
        #expect(files.answer(to: try #require(URL(string: "welt://insel/a7.webp"))) == nil)
    }
}
