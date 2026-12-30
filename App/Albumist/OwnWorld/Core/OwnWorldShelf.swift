#if ALBUMIST_OWNER
import Foundation

/// A landscape as it lies on the iPhone: what its page needs to know about it (`welt/paket.json` in the file it came from).
struct OwnWorldPackage: Codable, Hashable, Sendable {
    /// Which edition it is; nil: the file does not say.
    var number: Int?
    var place: String?
    /// Whom the landscape and the photos come from.
    var sources: [String] = []
    var photos: [OwnWorldPhoto] = []
    /// The trip its film shows, with the roads as the landscape has them; nil: it brings none (`OwnWorldTrip.sample`).
    var trip: OwnWorldTrip?
    /// The landscape from exactly above, for the album's page (from edition 8 on).
    var above: OwnWorldAbove?
    /// Its files with their sizes: all of them have to be there, or none of it is used.
    var files: [String: Int]

    /// Its page can show the wide view (`OwnWorldLook.wide`): from the second edition on.
    var hasWideView: Bool { (number ?? 0) >= 2 }

    var bytes: Int { files.values.reduce(0, +) }

    /// What the file says of itself.
    struct Label: Decodable {
        var nummer: Int?
        var ort: String?
        var quellen: [String]?
        var fotos: [OwnWorldPhoto]?
    }

    /// Read apart: one the film cannot play loses nothing else the file says.
    struct TripLabel: Decodable {
        var reise: OwnWorldTrip?
    }

    struct AboveLabel: Decodable {
        var oben: OwnWorldAbove?
    }

    static let label = "paket.json"
    static let page = "index.html"
}

/// A photo for a stop of the sample film.
struct OwnWorldPhoto: Codable, Hashable, Sendable {
    var file: String
    var stop: Int
    var by: String
    var licence: String
    var from: String

    enum CodingKeys: String, CodingKey { case file = "datei", stop = "halt", by = "wer", licence = "lizenz", from = "woher" }

    /// „Foto: Ana Muster, CC0“.
    var line: String { "Foto: " + [by, licence].filter { !$0.isEmpty }.joined(separator: ", ") }
}

/// Where the landscape lies: one folder of the app's own, filled from one file and emptied with one button. Nothing in it is ever changed;
/// a new edition takes the place of the old one only once every file of it is there and right.
struct OwnWorldShelf: Sendable {
    enum Problem: Error, Hashable, Sendable {
        case archive(OwnWorldArchive.Problem)
        /// A right zip, but no landscape in it.
        case noWorld
        /// The iPhone could not read the file or write it down (no room).
        case notStored
    }

    let folder: URL

    private var place: URL { folder.appendingPathComponent("welt", isDirectory: true) }
    private var fresh: URL { folder.appendingPathComponent("neu", isDirectory: true) }
    private static let index = "verzeichnis.json"
    /// The network of `OwnWorldLandings`, ready for this iPhone, and what it found out.
    var network: URL { folder.appendingPathComponent("netz.mlmodelc", isDirectory: true) }
    private var found: URL { folder.appendingPathComponent("landungen.json") }
    /// What the exact endings need of the photos.
    var reveals: OwnWorldReveals { OwnWorldReveals(folder: folder.appendingPathComponent("genau", isDirectory: true)) }

    /// Takes the landscape out of `file`: first every checksum, then every file, then it replaces the one before.
    func load(_ file: URL) throws(Problem) -> OwnWorldPackage {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { throw .notStored }
        do {
            return try load(data)
        } catch {
            try? FileManager.default.removeItem(at: fresh)
            throw error
        }
    }

    private func load(_ data: Data) throws(Problem) -> OwnWorldPackage {
        let archive: OwnWorldArchive, named: [(name: String, entry: OwnWorldArchive.Entry)]
        var label: OwnWorldPackage.Label?, trip: OwnWorldTrip?, above: OwnWorldAbove?
        do throws(OwnWorldArchive.Problem) {
            archive = try OwnWorldArchive(data)
            named = Self.named(archive.entries)
            for (name, entry) in named {
                let bytes = try archive.contents(of: entry)
                guard name == OwnWorldPackage.label else { continue }
                label = try? JSONDecoder().decode(OwnWorldPackage.Label.self, from: bytes)
                trip = (try? JSONDecoder().decode(OwnWorldPackage.TripLabel.self, from: bytes))?.reise
                above = (try? JSONDecoder().decode(OwnWorldPackage.AboveLabel.self, from: bytes))?.oben
            }
        } catch {
            throw .archive(error)
        }
        let files = Dictionary(named.map { ($0.name, $0.entry.size) }, uniquingKeysWith: { first, _ in first })
        guard files[OwnWorldPackage.page] != nil else { throw .noWorld }
        // A photo the file names but does not hold is left out: that stop has one less.
        let photos = (label?.fotos ?? []).filter { files[$0.file] != nil && $0.stop >= 0 }
        if trip?.isRight == false { trip = nil }
        // A picture of another place would lie in the album.
        if let found = above, files[found.file] == nil || !found.isRight || !found.shows((trip ?? .sample).stops.map(\.coordinate)) { above = nil }
        let package = OwnWorldPackage(number: label?.nummer, place: label?.ort, sources: label?.quellen ?? [], photos: photos, trip: trip, above: above,
                                      files: files)
        do {
            let manager = FileManager.default
            try? manager.removeItem(at: fresh)
            try manager.createDirectory(at: fresh, withIntermediateDirectories: true)
            for (name, entry) in named {
                let target = fresh.appendingPathComponent(name)
                try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try archive.contents(of: entry).write(to: target)
            }
            try JSONEncoder().encode(package).write(to: fresh.appendingPathComponent(Self.index))
            if manager.fileExists(atPath: place.path) { try manager.removeItem(at: place) }
            try manager.moveItem(at: fresh, to: place)
        } catch {
            throw .notStored
        }
        return package
    }

    /// The names below the one folder everything lies in („welt/index.html“ is „index.html“).
    private static func named(_ entries: [OwnWorldArchive.Entry]) -> [(name: String, entry: OwnWorldArchive.Entry)] {
        let first = entries[0].name.split(separator: "/").first.map { $0 + "/" } ?? ""
        let isIn = !first.isEmpty && entries.allSatisfy { $0.name.hasPrefix(first) }
        return entries.map { (isIn ? String($0.name.dropFirst(first.count)) : $0.name, $0) }
    }

    /// The landscape that is there, if every file of it still is.
    func package() -> OwnWorldPackage? {
        guard let data = try? Data(contentsOf: place.appendingPathComponent(Self.index)),
              let package = try? JSONDecoder().decode(OwnWorldPackage.self, from: data), package.files[OwnWorldPackage.page] != nil else { return nil }
        let isWhole = package.files.allSatisfy { name, size in
            OwnWorldArchive.isSafe(name) && (try? FileManager.default.attributesOfItem(atPath: place.appendingPathComponent(name).path))
                .flatMap { ($0[.size] as? NSNumber)?.intValue } == size
        }
        return isWhole ? package : nil
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// What is known of the photos of the landscape that lies here; nil once the rules are others.
    func landings() -> LandingResults? {
        guard let data = try? Data(contentsOf: found), let known = try? JSONDecoder().decode(LandingResults.self, from: data) else { return nil }
        return known.rules == LandingResults.rules ? known : nil
    }

    func keep(_ landings: LandingResults) {
        guard let data = try? JSONEncoder().encode(landings) else { return }
        try? data.write(to: found, options: .atomic)
    }

    /// Another landscape has come: neither its network nor its photos are the old ones.
    func forgetLandings() {
        for place in [network, found, reveals.folder] { try? FileManager.default.removeItem(at: place) }
    }

    /// Its files for the page.
    func files(of package: OwnWorldPackage) -> OwnWorldFiles { OwnWorldFiles(root: place, names: Set(package.files.keys)) }
}

/// What the page of a landscape may read: its own files, nothing else on the iPhone.
struct OwnWorldFiles: Hashable, Sendable {
    /// The page's address: only the app itself answers it, so nothing of it needs the network.
    static let scheme = "welt"
    static let start = "welt://insel/index.html#film"

    /// WebKit's rules that shut the page off from the network. Their patterns know no "|": one rule for each kind of address (Mac run
    /// 52279453923, 28.12.2026: the one pattern with "|" was refused, and Apple's map played every film).
    static let shutOff: String = {
        let rules = ["^https?:", "^wss?:", "^ftp:"].map { #"{"trigger":{"url-filter":"\#($0)"},"action":{"type":"block"}}"# }
        return "[" + rules.joined(separator: ",") + "]"
    }()

    let root: URL
    let names: Set<String>

    init(root: URL, names: Set<String>) {
        self.root = root
        self.names = names
    }

    /// Every file below `root` (the invented island of the tests).
    init(all root: URL) {
        let inside = FileManager.default.enumerator(atPath: root.path)?.compactMap { $0 as? String } ?? []
        self.init(root: root, names: Set(inside))
    }

    /// Its page draws the line itself (`OwnWorldThread`).
    var drawsLine: Bool { names.contains(OwnWorldThread.file) }

    /// Its page ends softly in the photos (`OwnWorldPhotos`).
    var takesPhotos: Bool { names.contains(OwnWorldPhotos.file) }

    struct Answer: Hashable, Sendable {
        var file: URL
        var type: String
    }

    func answer(to address: URL) -> Answer? {
        guard address.scheme == Self.scheme else { return nil }
        let name = String(address.path.drop { $0 == "/" })
        guard names.contains(name), OwnWorldArchive.isSafe(name) else { return nil }
        return Answer(file: root.appendingPathComponent(name), type: Self.type(of: name))
    }

    /// A page with a wrong kind of its script does not start at all.
    static func type(of name: String) -> String {
        switch name.split(separator: ".").last?.lowercased() {
        case "html": "text/html; charset=utf-8"
        case "js", "mjs": "text/javascript; charset=utf-8"
        case "json": "application/json; charset=utf-8"
        case "css": "text/css; charset=utf-8"
        case "webp": "image/webp"
        case "png": "image/png"
        case "jpg", "jpeg": "image/jpeg"
        case "wasm": "application/wasm"
        default: "application/octet-stream"
        }
    }

    func bytes(of name: String) -> Data? {
        guard names.contains(name), OwnWorldArchive.isSafe(name) else { return nil }
        return try? Data(contentsOf: root.appendingPathComponent(name))
    }
}
#endif
