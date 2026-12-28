import Foundation

/// How much room an app still has for addresses, and who took the rest. An iPhone gives an app far fewer addresses than it has memory to
/// count them for: about 7.4 GB, also where iOS still has gigabytes of memory left. Once no piece is large enough any more, the next
/// large array ends the app (crash of 28.12., 19:23: 10 MB refused while iOS had more than 2,400 MB left). `FilmMemory` counts the memory
/// itself; addresses that are only kept, never written, count there as nothing.
///
/// Numbers and fixed words only, for the diagnosis report. The app reads the regions (`AddressSpace.now`), the reckoning is here.
public struct AddressSpace: Codable, Hashable, Sendable {
    /// One entry of the app's map of addresses: from where, how long, and whose (the system's `VM_MEMORY_` number).
    public struct Region: Sendable {
        public var start: UInt64
        public var size: UInt64
        public var tag: Int

        public init(start: UInt64, size: UInt64, tag: Int) {
            (self.start, self.size, self.tag) = (start, size, tag)
        }
    }

    /// Megabytes, as everything here.
    public private(set) var free: Int
    /// The largest piece in one: what a single array or picture can get at most.
    public private(set) var largest: Int
    public private(set) var regions: Int
    /// By the system's number. Bytes, so that many small regions add up right.
    private var owners: [Int: UInt64]

    /// `regions` in the order of their addresses, as the system tells them; `room`: the first and the last address an app can have.
    public init(_ regions: [Region], in room: Range<UInt64>) {
        var free: UInt64 = 0, largest: UInt64 = 0, next = room.lowerBound
        var owners: [Int: UInt64] = [:]
        func gap(until start: UInt64) {
            guard start > next else { return }
            free += start - next
            largest = max(largest, start - next)
        }
        for region in regions {
            gap(until: min(region.start, room.upperBound))
            let (end, isBeyond) = region.start.addingReportingOverflow(region.size)
            next = max(next, isBeyond ? .max : end)
            owners[Self.owner(region.tag), default: 0] += region.size
        }
        gap(until: room.upperBound)
        (self.free, self.largest, self.regions, self.owners) = (Self.megabytes(free), Self.megabytes(largest), regions.count, owners)
    }

    public func megabytes(of tag: Int) -> Int { Self.megabytes(owners[Self.owner(tag)] ?? 0) }

    /// The system's own malloc has a number for each size it hands out, JavaScript's code two, dyld and Swift as well: one owner each.
    private static func owner(_ tag: Int) -> Int {
        switch tag {
        case 1...9, 11...13: 1
        case 64, 65: 64
        case 60, 61: 60
        case 82, 83: 82
        default: tag
        }
    }

    /// "free 5120 MB, largest piece 4096, 2100 regions; most: JavaScript 2048, malloc 610".
    public var line: String {
        let most = owners.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(6)
        return "free \(free) MB, largest piece \(largest), \(regions) regions; most: "
            + most.map { "\(Self.name($0.key)) \(Self.megabytes($0.value))" }.joined(separator: ", ")
    }

    /// Who took more or gave back since `earlier`, the largest change first: "free -2300 MB, largest piece -2048; JavaScript +2048, stacks -16".
    public func change(since earlier: AddressSpace) -> String {
        let changes = Set(owners.keys).union(earlier.owners.keys).map { tag in (tag: tag, by: megabytes(of: tag) - earlier.megabytes(of: tag)) }
        let most = changes.filter { abs($0.by) >= Self.least }.sorted { (abs($0.by), $1.tag) > (abs($1.by), $0.tag) }.prefix(6)
        return "free \(Self.signed(free - earlier.free)) MB, largest piece \(Self.signed(largest - earlier.largest))"
            + (most.isEmpty ? "" : "; " + most.map { "\(Self.name($0.tag)) \(Self.signed($0.by))" }.joined(separator: ", "))
    }

    /// Smaller changes happen all the time.
    static let least = 8

    private static func megabytes(_ bytes: UInt64) -> Int { Int(bytes / 1_048_576) }

    private static func signed(_ number: Int) -> String { number > 0 ? "+\(number)" : "\(number)" }

    /// The system's numbers as `mach/vm_statistics.h` has them, the ones an app like this meets; any other keeps its number.
    private static let names = [
        0: "without a name", 1: "malloc", 30: "stacks", 33: "libraries", 53: "WebKit malloc", 60: "dyld", 62: "SQLite", 63: "JavaScript",
        64: "JavaScript code", 68: "Core Image", 70: "Image IO", 82: "Swift", 88: "IOSurface", 100: "graphics"
    ]

    private static func name(_ tag: Int) -> String { names[tag] ?? "tag \(tag)" }
}
