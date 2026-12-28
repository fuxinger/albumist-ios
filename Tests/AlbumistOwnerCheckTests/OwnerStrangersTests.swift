import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// The list of the strangers' libraries, the pieces it is loaded in and what is kept of it (A243).
struct OwnerStrangersTests {
    let world: OwnerStrangersWorld
    init() throws { world = try OwnerStrangersWorld() }

    static let folder = URL(fileURLWithPath: NSTemporaryDirectory())

    @Test func theListIsRead() throws {
        let strangers = try world.strangers()
        #expect(strangers.libraries.map(\.id) == ["m01", "m02"] && strangers.photos == strangers.libraries.reduce(-2) { $0 + $1.library.assets.count })
        #expect(strangers.clock == Fixture.date("2026-01-05 12:00") && strangers.bytes > 0)
        let rome = strangers.libraries[0].library.assets.filter { $0.location?.city == "Rom" }
        #expect(rome.count == 12 && rome.allSatisfy { $0.location?.country == "IT" && $0.capturedAt != nil })
    }

    private func refusal(now: Date = OwnerStrangersWorld.before, _ change: (inout [String: Any]) -> Void) throws -> OwnerStrangers.Refusal? {
        let list = try OwnerStrangersWorld(changing: change).list
        do throws(OwnerStrangers.Refusal) { _ = try OwnerStrangers(list, now: now) } catch { return error }
        return nil
    }

    @Test func aListThatIsNotSoundIsNotTaken() throws {
        #expect(try refusal { _ in } == nil)
        #expect(try refusal { $0["schema"] = "albumist-strangers/2" } == .unreadable)
        #expect(try refusal { $0["libraries"] = "none" } == .unreadable)
        #expect(try refusal(now: OwnerStrangersWorld.until) { _ in } == .over)
        for source in ["http://example.org/a.zip", "file:///etc/passwd", "https://me@example.org/a.zip"] {
            #expect(try refusal { $0["source"] = source } == .notSafe, "\(source)")
        }
        #expect(try refusal { $0["libraries"] = [Any]() } == .faulty)
        #expect(try refusal { list in
            let first = (list["libraries"] as? [Any] ?? []).prefix(1)
            list["libraries"] = [Any](first + first)
        } == .faulty)
        for picture in [["from": -1, "bytes": 9, "size": 9, "crc32": "0"], ["from": 0, "bytes": 0, "size": 9, "crc32": "0"],
                        ["from": 0, "bytes": 9, "size": 900_000_000, "crc32": "0"]] as [[String: Any]] {
            #expect(try refusal { list in
                var libraries = list["libraries"] as? [[String: Any]] ?? []
                libraries[0]["pictures"] = ["asset-000001": picture]
                list["libraries"] = libraries
            } == .faulty, "\(picture)")
        }
        #expect(try refusal { list in
            var libraries = list["libraries"] as? [[String: Any]] ?? []
            libraries[0]["pictures"] = ["nobody": ["from": 0, "bytes": 9, "size": 9, "crc32": "0"]]
            list["libraries"] = libraries
        } == .faulty)
        #expect(throws: OwnerStrangers.Refusal.unreadable) { _ = try OwnerStrangers(Data("PK".utf8)) }
    }

    /// A number that nobody can reckon with ends no app: a place that is none, a picture beyond every archive, a year that never comes.
    @Test func aNumberThatCannotBeIsNotTaken() throws {
        func library(_ change: @escaping (inout [String: Any]) -> Void) throws -> OwnerStrangers.Refusal? {
            try refusal { list in
                var libraries = list["libraries"] as? [[String: Any]] ?? []
                change(&libraries[0])
                list["libraries"] = libraries
            }
        }
        for from in [Int.max, Int.max - 9, 1 << 51] {
            #expect(try library { $0["pictures"] = ["asset-000001": ["from": from, "bytes": 9, "size": 9, "crc32": "0"]] } == .faulty, "\(from)")
        }
        func photo(_ change: @escaping (inout [String: Any]) -> Void) throws -> OwnerStrangers.Refusal? {
            try library { library in
                var inside = library["library"] as? [String: Any] ?? [:], photos = inside["assets"] as? [[String: Any]] ?? []
                change(&photos[7])
                inside["assets"] = photos
                library["library"] = inside
            }
        }
        for (lat, lon) in [(1e300, 9.0), (91, 9), (-90.5, 9), (9, 1e17), (9, -181)] {
            #expect(try photo { $0["location"] = ["lat": lat, "lon": lon] } == .faulty, "\(lat) \(lon)")
        }
        for (day, refusal) in [("10000-01-01T00:00:00Z", OwnerStrangers.Refusal.faulty), ("32768-06-01T00:00:00Z", .faulty), ("99999-06-01T00:00:00Z", .faulty),
                               ("9999-12-31T23:59:59Z", nil), ("0001-01-01T00:00:00Z", nil), ("1970-01-01T00:00:00Z", nil)] {
            #expect(try photo { $0["captured_at"] = day } == refusal, "\(day)")
        }
        #expect(try refusal { $0["clock"] = "32768-06-01T00:00:00Z" } == .faulty)
        #expect(try library { library in
            var inside = library["library"] as? [String: Any] ?? [:], settings = inside["settings"] as? [String: Any] ?? [:]
            settings["scope_year"] = Int.max
            inside["settings"] = settings
            library["library"] = inside
        } == .faulty)
        #expect(throws: OwnerStrangers.Refusal.faulty) { _ = try OwnerStrangers(Data(count: OwnerStrangers.largestList + 1)) }
    }

    /// Whatever file he picks, no more of it than a list may have comes into the memory.
    @Test func aHugeFileIsNotReadWhole() throws {
        let place = FileManager.default.temporaryDirectory.appendingPathComponent("OwnerStrangers-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: place) }
        #expect(OwnerStrangers.file(place) == nil)
        #expect(FileManager.default.createFile(atPath: place.path, contents: Data("{}".utf8)) && OwnerStrangers.file(place) == Data("{}".utf8))
        // Nine gigabytes on paper, nothing on the disk.
        let file = try FileHandle(forWritingTo: place)
        try file.truncate(atOffset: 9_000_000_000)
        try file.close()
        let read = try #require(OwnerStrangers.file(place))
        #expect(read.count == OwnerStrangers.largestList + 1)
        #expect(throws: OwnerStrangers.Refusal.faulty) { _ = try OwnerStrangers(read) }
    }

    @Test func thePiecesHoldEveryPictureOnceInTheOrderOfTheArchive() throws {
        let strangers = try world.strangers(), pieces = strangers.pieces(without: [], most: 50)
        let photos = pieces.flatMap(\.pictures)
        #expect(photos.count == strangers.photos && Set(photos.map(\.photo)).count == strangers.photos)
        #expect(photos.map(\.picture.from) == photos.map(\.picture.from).sorted())
        #expect(pieces.dropLast().allSatisfy { $0.pictures.count == 50 })
        for piece in pieces {
            #expect(piece.from == piece.pictures.first?.picture.from && piece.end == piece.pictures.last.map { $0.picture.from + $0.picture.bytes })
        }
        // Small enough in bytes too, and never across a far gap.
        #expect(strangers.pieces(without: [], bytes: 200).allSatisfy { $0.end - $0.from <= 200 })
        #expect(strangers.pieces(without: [], gap: 3).allSatisfy { $0.pictures.count == 1 })
    }

    /// Fragen 28.12.2026: it goes on where it was, „ohne die Fotos noch einmal zu laden, die schon beantwortet sind“.
    @Test func whatHasItsAnswerIsNeverLoadedAgain() throws {
        let strangers = try world.strangers(), all = strangers.pieces(without: []).flatMap(\.pictures)
        for seed in 1...50 {
            var random = SelfCheckRandom(state: UInt64(seed))
            let done = all.filter { _ in Int.random(in: 0..<4, using: &random) != 0 }
            let pieces = strangers.pieces(without: Set(done.map(\.photo)))
            #expect(pieces.reduce(0) { $0 + $1.pictures.count } == all.count - done.count)
            for piece in pieces {
                #expect(!done.contains { $0.picture.from < piece.end && $0.picture.from + $0.picture.bytes > piece.from }, "seed \(seed)")
            }
        }
        #expect(strangers.pieces(without: Set(all.map(\.photo))).isEmpty)
    }

    @Test func theRequestSaysNothingOfTheIphone() throws {
        let strangers = try world.strangers(), piece = try #require(strangers.pieces(without: []).first), request = strangers.request(for: piece)
        #expect(request.value(forHTTPHeaderField: "Range") == "bytes=\(piece.from)-\(piece.end - 1)")
        #expect(!request.allowsCellularAccess && !request.httpShouldHandleCookies && request.httpBody == nil && request.httpMethod == "GET")
        #expect(Set(request.allHTTPHeaderFields?.keys.map(\.self) ?? []) == ["Range", "User-Agent", "Accept", "Accept-Language", "Accept-Encoding"])
        #expect(request.value(forHTTPHeaderField: "User-Agent")?.lowercased().contains("albumist") == false)
    }

    @Test func aPictureIsTakenOnlyAsTheListHasIt() throws {
        let strangers = try world.strangers(), piece = try #require(strangers.pieces(without: []).first)
        var loaded = world.archive.subdata(in: piece.from..<piece.end)
        for (photo, picture) in piece.pictures { #expect(strangers.picture(picture, in: piece, loaded) == OwnerStrangersWorld.picture(photo.id)) }
        let (_, second) = piece.pictures[1], at = second.from - piece.from
        #expect(strangers.picture(second, in: piece, loaded.prefix(at + 3)) == nil, "cut off")
        loaded[at + 2] ^= 1
        #expect(strangers.picture(second, in: piece, loaded) == nil, "one bit")
        #expect(strangers.picture(piece.pictures[0].picture, in: piece, loaded) != nil)
    }

    // MARK: On the iPhone

    private func kept(_ seal: OwnerStrangersSeal = OwnerStrangersWorld.seal()) -> OwnerStrangersKept {
        .init(folder: Self.folder.appendingPathComponent(UUID().uuidString), seal: seal)
    }

    /// The app keeps no text as it stands on a picture; here it waits sealed until the libraries are worked out, and then the key goes with it.
    @Test func noWordOfAPictureLiesOpen() throws {
        let forgotten = Locked(0), kept = kept(OwnerStrangersWorld.seal(forget: { forgotten.withLock { $0 += 1 } }))
        defer { try? kept.remove() }
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        let answers = try world.answers(), photo = OwnerStrangers.Photo(library: "m01", id: "asset-000010")
        for answer in answers.values { try kept.keep(answer) }
        #expect(kept.answers() == answers && kept.answers()[photo]?.text?.words == OwnerStrangersWorld.words)
        let lines = try Data(contentsOf: kept.folder.appendingPathComponent("answers.jsonl")).split(separator: UInt8(ascii: "\n"))
        for data in lines.map({ Data($0) }) + lines.compactMap({ Data(base64Encoded: Data($0)) }) {
            for word in ["4711", "DE89", "GEHEIM_0815", "asset-", "beach"] { #expect(data.range(of: Data(word.utf8)) == nil, "\(word)") }
        }
        // With another key they are none, and the photos are asked again.
        #expect(OwnerStrangersKept(folder: kept.folder, seal: OwnerStrangersWorld.seal(key: 7)).answers().isEmpty)
        let before = forgotten.withLock { $0 }
        kept.removeAllButTheResult()
        #expect(kept.answers().isEmpty && forgotten.withLock { $0 } == before + 1)
        try kept.remove()
        #expect(forgotten.withLock { $0 } == before + 2)
    }

    /// Vision said of a photo that its beauty is no number (`AlbumistStore` knows that too): it ends neither the check nor the result.
    @Test func whatIsNoNumberIsLeftOut() throws {
        var answer = try #require(world.answers().values.first { $0.text == nil })
        answer.beauty = .nan
        answer.labels.append(.init(name: "sun", confidence: .infinity, isPrecise: false))
        #expect(answer.finite.beauty == nil && answer.finite.labels == Array(answer.labels.dropLast()) && answer.finite.photo == answer.photo)
        let kept = kept()
        defer { try? kept.remove() }
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        try kept.keep(answer.finite)
        #expect(kept.answers().count == 1)
    }

    @Test func anInterruptedCheckFindsItsAnswersAgain() throws {
        let kept = kept(), strangers = try world.strangers()
        defer { try? kept.remove() }
        #expect(!kept.has(world.list))
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        #expect(kept.isThere && kept.answers().isEmpty && kept.strangers(now: OwnerStrangersWorld.before)?.photos == strangers.photos)
        let answers = try world.answers().values.sorted { ($0.photo.library, $0.photo.id) < ($1.photo.library, $1.photo.id) }
        for answer in answers.prefix(5) { try kept.keep(answer) }
        #expect(Set(kept.answers().keys) == Set(answers.prefix(5).map(\.photo)) && kept.answers()[answers[2].photo] == answers[2])
        // The app ended in the middle of a line.
        let file = kept.folder.appendingPathComponent("answers.jsonl"), whole = try Data(contentsOf: file)
        try whole.dropLast(7).write(to: file)
        #expect(kept.answers().count == 4)
        try kept.keep(answers[5])
        #expect(Set(kept.answers().keys) == Set((Array(answers.prefix(4)) + [answers[5]]).map(\.photo)), "the cut line takes no other with it")
        // Opened once more, it goes on; another list begins anew.
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        #expect(kept.answers().count == 5 && kept.has(world.list))
        try kept.take(OwnerStrangersWorld { $0["id"] = "another" }.list, now: OwnerStrangersWorld.before)
        #expect(kept.answers().isEmpty && !kept.has(world.list) && kept.isThere)
    }

    @Test func aListThatIsRefusedLeavesTheOneThereAlone() throws {
        let kept = kept(), answer = try #require(world.answers().values.first)
        defer { try? kept.remove() }
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        try kept.keep(answer)
        #expect(throws: OwnerStrangers.Refusal.unreadable) { try kept.take(Data("nothing".utf8), now: OwnerStrangersWorld.before) }
        #expect(kept.answers().count == 1)
    }

    @Test func onceItsTimeIsOverNothingIsLeft() throws {
        let kept = kept()
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        try kept.keep([OwnerStrangersStretch(place: .front, began: OwnerStrangersWorld.before, photos: 7),
                       OwnerStrangersStretch(place: .night, began: OwnerStrangersWorld.before, end: "whole")])
        #expect(kept.stretches().map(\.photos) == [7, 0])
        kept.removeIfOver(now: OwnerStrangersWorld.before)
        #expect(kept.isThere)
        kept.removeIfOver(now: OwnerStrangersWorld.until)
        #expect(!FileManager.default.fileExists(atPath: kept.folder.path))
        #expect(!kept.isThere && kept.answers().isEmpty && kept.stretches().isEmpty)
        // Its time also ends it when it is read.
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        #expect(kept.strangers(now: OwnerStrangersWorld.until) == nil && !FileManager.default.fileExists(atPath: kept.folder.path))
        try kept.remove()
        // Cut off before the label was written: nothing says how long it may stay.
        try FileManager.default.createDirectory(at: kept.folder, withIntermediateDirectories: true)
        try world.list.write(to: kept.folder.appendingPathComponent("list.json"))
        kept.removeIfOver(now: OwnerStrangersWorld.before)
        #expect(!FileManager.default.fileExists(atPath: kept.folder.path))
    }

    /// Handed on, only the sealed result stays; its time ends too, the same list does not begin again, and another one takes its place.
    @Test func onlyTheResultStaysUntilHePutsItAway() throws {
        let kept = kept(), sealed = Data((OwnerEnvelope.mark + "sealed").utf8)
        defer { try? kept.remove() }
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        try kept.keep(#require(world.answers().values.first))
        try kept.keep([OwnerStrangersStretch(place: .front, began: OwnerStrangersWorld.before)])
        try kept.result.write(sealed)
        kept.removeAllButTheResult()
        #expect(try FileManager.default.contentsOfDirectory(atPath: kept.folder.path).sorted() == ["label.json", "result"])
        try kept.take(world.list, now: OwnerStrangersWorld.before)
        #expect(!kept.isThere && kept.result.isThere, "the same list, whose result is here")
        kept.removeIfOver(now: OwnerStrangersWorld.before)
        #expect(try kept.result.read() == sealed)
        try kept.take(OwnerStrangersWorld { $0["id"] = "another" }.list, now: OwnerStrangersWorld.before)
        #expect(kept.isThere && !kept.result.isThere)
        try kept.result.write(sealed)
        kept.removeIfOver(now: OwnerStrangersWorld.until)
        #expect(!kept.result.isThere)
    }
}
