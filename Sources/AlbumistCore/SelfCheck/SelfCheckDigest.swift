import Foundation

/// A number for what an analysis works on or made of it, the same in every launch (A157, S6). Swift's `Hasher` starts from
/// another seed in each launch, and an encoded set comes in another order each time, so neither tells whether something is
/// still the same.
///
/// Only ever compared with another digest on this iPhone, never shown or reported.
public struct SelfCheckDigest: Hashable, Sendable {
    public private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325

    public init() {}

    public mutating func add(_ number: UInt64) {
        var rest = number
        for _ in 0..<8 {
            value = (value ^ (rest & 0xff)) &* 0x100_0000_01b3
            rest >>= 8
        }
    }

    public mutating func add(_ number: Int) { add(UInt64(bitPattern: Int64(number))) }
    /// -0 and 0 are the same number.
    public mutating func add(_ number: Double) { add((number == 0 ? 0 : number).bitPattern) }
    public mutating func add(_ flag: Bool) { add(flag ? 1 : 2) }

    /// The text and its length, so „ab“, „c“ is not „a“, „bc“.
    public mutating func add(_ text: String) {
        var text = text
        text.withUTF8 { bytes in
            for byte in bytes { value = (value ^ UInt64(byte)) &* 0x100_0000_01b3 }
            add(bytes.count)
        }
    }

    public mutating func add(_ text: String?) {
        add(text != nil)
        if let text { add(text) }
    }

    public mutating func add(_ number: Double?) {
        add(number != nil)
        if let number { add(number) }
    }

    /// Texts whose order does not matter.
    public mutating func add(unordered texts: some Collection<String>) {
        add(texts.count)
        add(Self.sum(texts) { $0.add($1) })
    }

    /// One digest for things whose order does not matter.
    public static func sum<S: Sequence>(_ things: S, _ add: (inout SelfCheckDigest, S.Element) -> Void) -> UInt64 {
        things.reduce(into: 0) { sum, thing in
            var digest = SelfCheckDigest()
            add(&digest, thing)
            // Stirred once more, or two things that swap a part could add up to the same.
            digest.add(UInt64(0x9e37_79b9_7f4a_7c15))
            sum &+= digest.value
        }
    }

    /// Any value, part by part as Swift itself lists them (`Mirror`), so a new field of a type can not be forgotten here. Too
    /// slow for the photos of a library (`SelfCheckRun` adds those field by field).
    public static func of(_ thing: Any) -> UInt64 {
        var digest = SelfCheckDigest()
        switch thing {
        case let text as String: digest.add(text)
        case let flag as Bool: digest.add(flag)
        case let number as Double: digest.add(number)
        case let date as Date: digest.add(date.timeIntervalSinceReferenceDate)
        default:
            let mirror = Mirror(reflecting: thing)
            switch mirror.displayStyle {
            case .optional where mirror.children.isEmpty: digest.add(false)
            case .set, .dictionary:
                digest.add(mirror.children.count)
                digest.add(sum(mirror.children) { $0.add(of($1.value)) })
            case nil where mirror.children.isEmpty, .enum where mirror.children.isEmpty: digest.add(String(describing: thing))
            default:
                digest.add(mirror.children.count)
                for child in mirror.children {
                    digest.add(child.label)
                    digest.add(of(child.value))
                }
            }
        }
        return digest.value
    }
}
