#if ALBUMIST_OWNER
import Foundation
#if canImport(Compression)
import Compression
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Other people's photo libraries, freely licensed (A243, E30-185; Fuchs 28.12.2026: „Die kann man auch nicht einfach durch mein iPhone laufen
/// lassen und die App macht den Test?“), as a file that Fuchs opens himself in the big self-test: when and where each photo was taken, and where
/// in one archive on the internet its picture lies. It is made in the project's private folder and holds everything this repository must not:
/// the address of the archive and what belongs to these people.
///
/// The iPhone asks Vision about each picture what the analysis asks (`OwnerStrangersAsk`), then works out each library in memory as if it were its
/// own (`OwnerStrangersWork`). Nothing of it comes into Photos, into Albumist's database or onto a page, and no picture is ever stored.
struct OwnerStrangers: Decodable, Sendable {
    static let schema = "albumist-strangers/1"

    var schema: String
    var id: String
    /// From then on everything of it is removed.
    var until: Date
    /// „Now“ for the app while it works these libraries out, so that the result does not depend on the day.
    var clock: Date
    var source: URL
    /// Whether the pictures lie in the archive as raw DEFLATE.
    var packed: Bool
    var libraries: [Library]

    struct Library: Decodable, Sendable {
        var id: String
        var library: OwnerReport.Library
        /// By the photo's name in `library`.
        var pictures: [String: Picture]
    }

    /// Where one picture lies in the archive.
    struct Picture: Decodable, Equatable, Sendable {
        var from: Int
        var bytes: Int
        /// Unpacked.
        var size: Int
        /// Of the unpacked picture, eight hexadecimal digits.
        var crc32: String

        /// No archive has a million gigabytes.
        fileprivate var isSound: Bool {
            (0...1 << 50).contains(from) && (1...OwnerStrangers.largest).contains(bytes) && (1...OwnerStrangers.largest).contains(size)
        }
    }

    /// Why a file is not taken.
    enum Refusal: Error, Equatable { case unreadable, over, notSafe, faulty }

    /// A picture of 500 points is far smaller; a wrong number here never fills the memory.
    static let largest = 4_000_000
    /// Of the list itself: the one of 5,677 photos has two megabytes.
    static let largestList = 40_000_000
    /// The years 1 to 9999: with every day in them the app can reckon.
    private static let days = Date.distantPast...Date(timeIntervalSince1970: 253_402_300_799)

    /// The file he picked, never more of it in the memory than a list may have.
    static func file(_ place: URL) -> Data? {
        guard let file = try? FileHandle(forReadingFrom: place) else { return nil }
        defer { try? file.close() }
        return try? file.read(upToCount: largestList + 1)
    }

    init(_ data: Data, now: Date = Date()) throws(Refusal) {
        guard data.count <= Self.largestList else { throw .faulty }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        guard let read = try? decoder.decode(Self.self, from: data), read.schema == Self.schema else { throw .unreadable }
        guard now < read.until else { throw .over }
        guard read.source.scheme == "https", read.source.host() != nil, read.source.user() == nil else { throw .notSafe }
        guard read.isSound else { throw .faulty }
        self = read
    }

    /// Every number that is reckoned with is one that can be: a list that says otherwise would end the app, and each night again.
    private var isSound: Bool {
        guard !libraries.isEmpty, Set(libraries.map(\.id)).count == libraries.count, Self.days.contains(clock) else { return false }
        let instants = ISO8601DateFormatter()
        return libraries.allSatisfy { library in
            let photos = Set(library.library.assets.map(\.id))
            return library.library.schema == "a137-library/1" && !photos.isEmpty && photos.count == library.library.assets.count
                && library.pictures.keys.allSatisfy(photos.contains) && library.pictures.values.allSatisfy(\.isSound)
                && library.library.assets.allSatisfy { photo in
                    photo.location?.isOnEarth ?? true && photo.capturedAt.flatMap(instants.date(from:)).map(Self.days.contains) ?? true
                        // The database would take two such names for one.
                        && !photo.id.contains("\0")
                }
                && library.library.settings.scopeYear.map((1...9_999).contains) ?? true
        }
    }

    var photos: Int { libraries.reduce(0) { $0 + $1.pictures.count } }
    var bytes: Int { libraries.reduce(0) { $0 + $1.pictures.values.reduce(0) { $0 + $1.bytes } } }

    // MARK: Loading it in pieces

    /// A photo of one of the libraries.
    struct Photo: Codable, Hashable, Sendable {
        var library: String
        var id: String
    }

    /// Pictures that lie one behind the other, loaded with one request.
    struct Piece: Equatable, Sendable {
        var pictures: [(photo: Photo, picture: Picture)]
        var from: Int
        var end: Int

        static func == (a: Self, b: Self) -> Bool { a.from == b.from && a.end == b.end && a.pictures.map(\.photo) == b.pictures.map(\.photo) }
    }

    /// What is left to load, in the order it lies in the archive. A photo that has its answer is never loaded again, not even as part of a piece
    /// (Fragen 28.12.2026). `gap`: so far apart two pictures may lie in one piece.
    func pieces(without answered: Set<Photo>, most: Int = 50, bytes: Int = 9_000_000, gap: Int = 16_384) -> [Piece] {
        let all = libraries.flatMap { library in library.pictures.map { (photo: Photo(library: library.id, id: $0.key), picture: $0.value) } }
            .sorted { ($0.picture.from, $0.photo.library, $0.photo.id) < ($1.picture.from, $1.photo.library, $1.photo.id) }
        var pieces: [Piece] = [], isOpen = false
        for one in all {
            guard !answered.contains(one.photo) else { isOpen = false; continue }
            let end = one.picture.from + one.picture.bytes
            if isOpen, let last = pieces.last, last.pictures.count < most, one.picture.from - last.end <= gap, max(end, last.end) - last.from <= bytes {
                pieces[pieces.count - 1].pictures.append(one)
                pieces[pieces.count - 1].end = max(end, last.end)
            } else {
                pieces.append(Piece(pictures: [one], from: one.picture.from, end: end))
                isOpen = true
            }
        }
        return pieces
    }

    /// Asks for exactly this piece, and says of itself only what kind of program it is: no name, no version, no language, no cookie. Only on Wi-Fi.
    func request(for piece: Piece) -> URLRequest {
        var request = URLRequest(url: source, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 60)
        request.allHTTPHeaderFields = ["Range": "bytes=\(piece.from)-\(piece.end - 1)", "User-Agent": "photo-check/1.0", "Accept": "*/*",
                                       "Accept-Language": "en", "Accept-Encoding": "identity"]
        request.httpShouldHandleCookies = false
        request.allowsCellularAccess = false
        return request
    }

    /// The picture as it was put into the archive, or nil: it is not what the list says.
    func picture(_ picture: Picture, in piece: Piece, _ loaded: Data) -> Data? {
        let start = picture.from - piece.from
        guard start >= 0, start + picture.bytes <= loaded.count else { return nil }
        let lies = loaded.dropFirst(start).prefix(picture.bytes)
        guard let found = packed ? Self.unpacked(Data(lies), to: picture.size) : Data(lies), found.count == picture.size,
              UInt32(picture.crc32, radix: 16) == ZipArchive.checksum(found) else { return nil }
        return found
    }

    /// Raw DEFLATE, which Apple calls `zlib` (`OwnerEnvelope.Packing`). No more than one byte too many is ever unpacked: what is larger than the
    /// list says never fills the memory.
    private static func unpacked(_ data: Data, to size: Int) -> Data? {
        #if canImport(Compression)
        var found = Data(count: size + 1)
        let count = found.withUnsafeMutableBytes { out in
            data.withUnsafeBytes { packed in
                guard let out = out.bindMemory(to: UInt8.self).baseAddress, let from = packed.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(out, size + 1, from, packed.count, nil, COMPRESSION_ZLIB)
            }
        }
        return found.prefix(count)
        #else
        nil
        #endif
    }
}

private extension OwnerReport.Place {
    var isOnEarth: Bool { (-90...90).contains(lat) && (-180...180).contains(lon) && accuracy?.isFinite ?? true }
}
#endif
