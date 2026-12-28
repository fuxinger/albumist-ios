import Foundation
import Testing
@testable import AlbumistCore

/// Room for addresses, reckoned from the regions the system tells (`AddressSpace`).
struct AddressSpaceTests {
    private static let megabyte: UInt64 = 1_048_576

    private static func region(_ start: UInt64, _ size: UInt64, _ tag: Int = 1) -> AddressSpace.Region {
        .init(start: start * megabyte, size: size * megabyte, tag: tag)
    }

    private static func space(_ regions: [AddressSpace.Region], _ room: Range<UInt64> = 0..<1_000) -> AddressSpace {
        AddressSpace(regions, in: room.lowerBound * megabyte..<room.upperBound * megabyte)
    }

    @Test("Free is what lies between the regions, before the first and after the last")
    func gaps() {
        let space = Self.space([Self.region(100, 50), Self.region(150, 50), Self.region(400, 100)], 40..<1_000)
        #expect(space.free == 60 + 200 + 500)
        #expect(space.largest == 500)
        #expect(space.regions == 3)
    }

    @Test("Nothing taken and everything taken")
    func limits() {
        #expect(Self.space([]).free == 1_000)
        #expect(Self.space([]).largest == 1_000)
        #expect(Self.space([Self.region(0, 1_000)]).free == 0)
        #expect(Self.space([Self.region(0, 1_000)]).largest == 0)
    }

    @Test("Regions beyond the app's own room, or one that reaches past the last address, give no wrong number")
    func beyond() {
        #expect(Self.space([Self.region(900, 500), Self.region(2_000, 10)]).free == 900)
        let last = AddressSpace([.init(start: 10 * Self.megabyte, size: .max, tag: 0)], in: 0..<20 * Self.megabyte)
        #expect(last.free == 10)
    }

    /// The crash of 28.12.: much was free in sum, and still no piece for a large array.
    @Test("Many small gaps: much free, no large piece")
    func broken() {
        let space = Self.space((0..<100).map { Self.region(UInt64($0) * 10, 5) })
        #expect(space.free == 500)
        #expect(space.largest == 5)
    }

    @Test("The report's lines name the owners, malloc's many numbers as one")
    func lines() {
        let before = Self.space([Self.region(0, 10, 1), Self.region(20, 30, 7), Self.region(100, 20, 63)])
        #expect(before.line == "free 940 MB, largest piece 880, 3 regions; most: malloc 40, JavaScript 20")
        #expect(before.megabytes(of: 2) == 40)
        let after = Self.space([Self.region(0, 10, 1), Self.region(20, 26, 7), Self.region(100, 220, 63), Self.region(400, 9, 214)])
        #expect(after.change(since: before) == "free -205 MB, largest piece -289; JavaScript +200, tag 214 +9")
        #expect(before.change(since: after) == "free +205 MB, largest piece +289; JavaScript -200, tag 214 -9")
        #expect(after.change(since: after) == "free 0 MB, largest piece 0")
    }

    @Test("Many regions smaller than a megabyte still add up")
    func small() {
        let quarter = Self.megabyte / 4
        let space = AddressSpace((0..<40).map { .init(start: UInt64($0) * quarter, size: quarter, tag: 30) }, in: 0..<20 * Self.megabyte)
        #expect(space.megabytes(of: 30) == 10)
        #expect(space.free == 10)
    }

    @Test("It is kept with a film's measurement and read again")
    func kept() throws {
        let space = Self.space([Self.region(10, 20, 53), Self.region(50, 1, 100)])
        #expect(try JSONDecoder().decode(AddressSpace.self, from: JSONEncoder().encode(space)) == space)
    }
}
