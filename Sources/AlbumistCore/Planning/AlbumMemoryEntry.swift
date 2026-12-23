import Foundation

// Albumist's memory of its own albums outside the app (A173, E30-108; Fuchs 22.12.2026: „Es muss einfach 100% funktionieren
// ohne Fragen“). The database goes away when Albumist is deleted; the albums stay in Photos. Without this memory the app
// installed again did not know them: no history, no undo. The app keeps the memory in the iPhone's keychain, which outlives
// the app (`AlbumMemoryStoring`; shown on iOS 27.2 by mac-proof.yml, mode keychain). It holds ids of Photos, dates and marks
// of photos, never a name and never a place.

/// Marks of the photos Albumist put into one album: 48 bits of a hash per photo, salted with the album's id. They answer
/// "is this photo one of them", and nothing else can be read from them: the same photo has another mark in another album.
/// A photo of the user's is taken for one of them by chance in one of 10^12 cases (300 marks).
public struct PhotoMarks: Hashable, Sendable, Codable {
    /// Six bytes per photo, sorted, each once: the same photos always give the same bytes.
    private let bytes: Data
    static let width = 6

    public init(_ photos: some Collection<AssetID>, in album: CollectionID) {
        let salt = Self.salt(album)
        var marks = photos.map { Self.mark($0, salt) }
        marks.sort()
        var bytes = Data(capacity: marks.count * Self.width)
        var last: UInt64?
        for mark in marks where mark != last {
            for shift in stride(from: 40, through: 0, by: -8) { bytes.append(UInt8(truncatingIfNeeded: mark >> UInt64(shift))) }
            last = mark
        }
        self.bytes = bytes
    }

    public var count: Int { bytes.count / Self.width }
    public var isEmpty: Bool { bytes.isEmpty }

    /// Which of `photos` (what the album holds now) have one of these marks.
    public func matching(_ photos: Set<AssetID>, in album: CollectionID) -> Set<AssetID> {
        guard !isEmpty else { return [] }
        var marks = Set<UInt64>(minimumCapacity: count)
        var mark: UInt64 = 0
        for (index, byte) in bytes.enumerated() {
            mark = mark << 8 | UInt64(byte)
            if index % Self.width == Self.width - 1 {
                marks.insert(mark)
                mark = 0
            }
        }
        let salt = Self.salt(album)
        return photos.filter { marks.contains(Self.mark($0, salt)) }
    }

    private static func salt(_ album: CollectionID) -> UInt64 { StableHash.fnv1a64(album.rawValue) }

    /// Never change this: marks written by an earlier version would no longer match.
    private static func mark(_ photo: AssetID, _ salt: UInt64) -> UInt64 {
        var hash = StableHash.fnv1a64(photo.rawValue, seed: salt)
        // The last step of MurmurHash3: every bit of the id reaches the 48 bits kept.
        hash ^= hash >> 33
        hash &*= 0xff51_afd7_ed55_8ccd
        hash ^= hash >> 33
        hash &*= 0xc4ce_b9fe_1a85_ec53
        hash ^= hash >> 33
        return hash & 0xffff_ffff_ffff
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        bytes = try container.decode(Data.self)
        guard bytes.count.isMultiple(of: Self.width) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "photo marks cut off")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(bytes)
    }
}

/// What the memory holds about one album or folder of one change. Each is stored on its own, so a damaged one never takes
/// another along, and a run writes only the album it is at.
public struct AlbumMemoryEntry: Hashable, Sendable {
    /// How the change came to the album or folder.
    public enum Origin: String, Sendable, Codable {
        /// The change made it.
        case made = "m"
        /// Found by its name after an interruption: maybe the user's, never deleted (`ExecutionRecord.adoptedKeys`).
        case found = "f"
        /// Asked for without an answer, next to the album the change settled on (`ExecutionRecord.mayStillLand`).
        case late = "l"
        /// The same, of a change that was taken back or dropped before it landed (audit N-02): Albumist's only while nothing is
        /// in it, as no photo of Albumist's ever went there.
        case leftOver = "o"
        /// It was there before: the change only put photos in.
        case extended = "e"
    }

    /// The change (`ChangePlan.id`), or nil for an album of Albumist's that no change in the history stands for (one an undo
    /// of "Album entfernen" brought back).
    public var change: AlbumistID?
    public var createdAt: Date
    public var confirmedAt: Date?
    /// The change this one retries (`ChangePlan.retries`).
    public var retries: AlbumistID?
    public var collection: CollectionID
    public var isFolder: Bool
    public var origin: Origin
    /// Albumist made the album, in this change or an earlier one: an undo may delete it once it holds nothing of the user's.
    public var isOwn: Bool
    /// The change was taken back or dropped. Only its folder is remembered: it goes with the last album in it (E30-23).
    public var isClosed: Bool
    /// The retried change made or filled the album: it counts with that one (`ChangePlan.albumsFromRetriedPlan`).
    public var countsElsewhere: Bool
    /// Its place among the change's albums.
    public var order: Int
    /// The suggestions behind it. Ids only: random ones or hashes.
    public var sources: [AlbumistID]
    /// The photos the change put in that are still Albumist's.
    public var added: PhotoMarks
    /// Further photos of Albumist's the change wants there (`ChangePlan.wanted`, review P2-09); nil when it has no wishes.
    public var wanted: PhotoMarks?

    /// The name it is stored under: one per change and album.
    public var account: String { Self.account(change, collection) }

    public static func account(_ change: AlbumistID?, _ collection: CollectionID) -> String {
        "\(change?.rawValue ?? "-")|\(collection.rawValue)"
    }

    /// The change and the album or folder an account names.
    public static func parts(of account: String) -> (change: AlbumistID?, collection: CollectionID)? {
        guard let bar = account.firstIndex(of: "|") else { return nil }
        let change = String(account[..<bar])
        return (change == "-" ? nil : AlbumistID(change), CollectionID(String(account[account.index(after: bar)...])))
    }
}

extension AlbumMemoryEntry: Codable {
    /// Grows only when an older app could read an entry wrongly; it then leaves the entry alone (`init(from:)` throws).
    static let version = 1

    enum CodingKeys: String, CodingKey {
        case version = "v", change = "p", createdAt = "t", confirmedAt = "c", retries = "r", collection = "a", isFolder = "f", origin = "o"
        case isOwn = "w", isClosed = "z", countsElsewhere = "e", order = "n", sources = "s", added = "h", wanted = "q"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard try c.decode(Int.self, forKey: .version) <= Self.version else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "written by a later version")
        }
        change = try c.decodeIfPresent(AlbumistID.self, forKey: .change)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        confirmedAt = try c.decodeIfPresent(Date.self, forKey: .confirmedAt)
        retries = try c.decodeIfPresent(AlbumistID.self, forKey: .retries)
        collection = try c.decode(CollectionID.self, forKey: .collection)
        isFolder = try c.decodeIfPresent(Bool.self, forKey: .isFolder) ?? false
        origin = try c.decode(Origin.self, forKey: .origin)
        isOwn = try c.decodeIfPresent(Bool.self, forKey: .isOwn) ?? false
        isClosed = try c.decodeIfPresent(Bool.self, forKey: .isClosed) ?? false
        countsElsewhere = try c.decodeIfPresent(Bool.self, forKey: .countsElsewhere) ?? false
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        sources = try c.decodeIfPresent([AlbumistID].self, forKey: .sources) ?? []
        added = try c.decodeIfPresent(PhotoMarks.self, forKey: .added) ?? PhotoMarks([], in: collection)
        wanted = try c.decodeIfPresent(PhotoMarks.self, forKey: .wanted)
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .version)
        try c.encodeIfPresent(change, forKey: .change)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(confirmedAt, forKey: .confirmedAt)
        try c.encodeIfPresent(retries, forKey: .retries)
        try c.encode(collection, forKey: .collection)
        // Only what is said: most entries are albums a change made.
        if isFolder { try c.encode(true, forKey: .isFolder) }
        try c.encode(origin, forKey: .origin)
        if isOwn { try c.encode(true, forKey: .isOwn) }
        if isClosed { try c.encode(true, forKey: .isClosed) }
        if countsElsewhere { try c.encode(true, forKey: .countsElsewhere) }
        if order != 0 { try c.encode(order, forKey: .order) }
        if !sources.isEmpty { try c.encode(sources, forKey: .sources) }
        if !added.isEmpty { try c.encode(added, forKey: .added) }
        try c.encodeIfPresent(wanted, forKey: .wanted)
    }

    /// The bytes to store: the same entry always gives the same ones, so an unchanged entry is never written again.
    public func stored() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    /// Nil for bytes this version cannot read, damaged or from a later one: they stay where they are.
    public static func read(_ data: Data) -> AlbumMemoryEntry? { try? JSONDecoder().decode(Self.self, from: data) }

    /// A short fingerprint of the bytes, stored beside them: what changed is found without reading every entry.
    public static func digest(_ data: Data) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in data { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return String(hash, radix: 16)
    }
}

/// Where the memory lives: the keychain in the app (`AlbumMemoryKeychain`), a dictionary in tests. A nil or false answer
/// means "not now" (locked before the first unlock, refused): nothing is concluded from it.
public protocol AlbumMemoryStoring: Sendable {
    /// The account and the digest of every entry there; nil when it cannot be asked.
    func list() async -> [String: String]?
    /// The bytes of these entries; one that cannot be read is missing.
    func read(_ accounts: [String]) async -> [String: Data]
    /// Replaces an entry or adds it.
    func write(_ data: Data, digest: String, account: String) async -> Bool
    func remove(_ account: String) async -> Bool
}
