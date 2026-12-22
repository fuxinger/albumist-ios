import Foundation
import Testing
@testable import AlbumistCore

/// What stands in the memory outside the app (A173): readable for every later version, and nothing about the user in it.
@Suite("A173: entries of the memory outside the app")
struct AlbumMemoryEntryTests {
    private let album = CollectionID("4C1F0A52-0000-0000-0000-000000000001/L0/040")
    private func photos(_ range: Range<Int>) -> Set<AssetID> { Set(range.map { AssetID("photo-\($0)") }) }

    private var entry: AlbumMemoryEntry {
        AlbumMemoryEntry(change: AlbumistID("change-1"), createdAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
                         confirmedAt: Date(timeIntervalSinceReferenceDate: 800_000_005), collection: album, isFolder: false, origin: .made,
                         isOwn: true, isClosed: false, countsElsewhere: false, order: 2, sources: [AlbumistID("0123456789abcdef")],
                         added: PhotoMarks(photos(0..<2), in: album), wanted: nil)
    }

    /// These bytes are in the keychain of every iPhone that has this version: if this test turns red, albums made by it are
    /// not Albumist's any more after a new installation. Read the old form as well then; never just change the bytes here.
    @Test func theStoredFormStaysReadable() throws {
        // The marks are worked out by hand in another language (FNV-1a and the last step of MurmurHash3), not by this code.
        let bytes = Data((#"{"a":"4C1F0A52-0000-0000-0000-000000000001/L0/040","c":800000005,"h":"XjebN68ua8A1rnUk","n":2,"o":"m","#
            + #""p":"change-1","s":["0123456789abcdef"],"t":800000000,"v":1,"w":true}"#).utf8)
        #expect(String(decoding: try entry.stored(), as: UTF8.self) == String(decoding: bytes, as: UTF8.self))
        let read = try #require(AlbumMemoryEntry.read(bytes))
        #expect(read == entry)
        #expect(read.added.matching(photos(0..<100), in: album) == photos(0..<2))
    }

    @Test func aMarkSaysOnlyWhetherAPhotoOfThisAlbumIsMeant() {
        let marks = PhotoMarks(photos(0..<3_000), in: album)
        #expect(marks.count == 3_000)
        #expect(marks.matching(photos(0..<50_000), in: album) == photos(0..<3_000))
        // Another album: the same photos have other marks.
        #expect(marks.matching(photos(0..<50_000), in: CollectionID("other")).isEmpty)
        #expect(PhotoMarks(photos(0..<3), in: album) != PhotoMarks(photos(0..<3), in: CollectionID("other")))
        #expect(PhotoMarks(Array(photos(0..<40)), in: album) == PhotoMarks(Array(photos(0..<40)).reversed(), in: album))
        #expect(PhotoMarks([], in: album).matching(photos(0..<10), in: album).isEmpty)
    }

    @Test(arguments: [#"damaged"#, "", #"{"v":2,"a":"x","t":0,"o":"m"}"#, #"{"v":1,"a":"x","t":0,"o":"new kind"}"#, #"{"v":1,"a":"x","o":"m"}"#,
                      #"{"v":1,"a":"x","t":0,"o":"m","h":"QUJD"}"#])
    func whatThisVersionCannotReadIsNoEntry(_ stored: String) {
        #expect(AlbumMemoryEntry.read(Data(stored.utf8)) == nil)
    }

    @Test func theAccountNamesTheChangeAndTheAlbum() {
        #expect(AlbumMemoryEntry.parts(of: entry.account)?.change == AlbumistID("change-1"))
        #expect(AlbumMemoryEntry.parts(of: entry.account)?.collection == album)
        #expect(AlbumMemoryEntry.parts(of: AlbumMemoryEntry.account(nil, album))?.change == nil)
        #expect(AlbumMemoryEntry.parts(of: AlbumMemoryEntry.account(nil, album))?.collection == album)
        #expect(AlbumMemoryEntry.parts(of: "nothing") == nil)
    }
}
