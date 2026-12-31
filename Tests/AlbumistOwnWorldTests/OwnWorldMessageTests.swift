import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistOwnWorld

/// What the page and the app say to each other, and what the report says of it (A244).
struct OwnWorldMessageTests {
    /// As WebKit hands them over: what `JSONSerialization` makes of the page's own words.
    static func said(_ text: String) throws -> Any { try JSONSerialization.jsonObject(with: Data(text.utf8)) }

    private static func beat(_ text: String) throws -> OwnWorldMessage.Beat? {
        guard case .beat(let beat)? = OwnWorldMessage(try said(text)) else { return nil }
        return beat
    }

    @Test func thePagesWords() throws {
        #expect(OwnWorldMessage(try Self.said(#"{"art":"bereit","gut":true,"ms":812.5,"stufe":1,"skala":1}"#)) == .ready(isRight: true, rate: nil))
        // From edition 8 on: the pictures a second it means to draw.
        #expect(OwnWorldMessage(try Self.said(#"{"art":"bereit","gut":true,"bilder":30}"#)) == .ready(isRight: true, rate: 30))
        #expect(OwnWorldMessage(try Self.said(#"{"art":"bereit","gut":false}"#)) == .ready(isRight: false, rate: nil))
        #expect(OwnWorldMessage(try Self.said(#"{"art":"bereit"}"#)) == .ready(isRight: false, rate: nil))
        #expect(OwnWorldMessage(try Self.said(#"{"art":"fahrt","halte":[],"licht":[1]}"#)) == .flight)
        #expect(OwnWorldMessage(try Self.said(#"{"art":"fehler","text":"a0.webp"}"#)) == .failed("a0.webp"))
        let words = #"{"art":"takt","t":3.5,"uhr":1000,"vorlauf":25,"bilder":59.6,"ms":16.7,"ms95":21,"stufe":2,"skala":0.6667,"karten":{}}"#
        let beat = OwnWorldMessage(try Self.said(words))
        #expect(beat == .beat(.init(time: 3.5, clock: 1_000, lead: 25, pictures: 59.6, milliseconds: 16.7, slowest: 21, step: 2, scale: 0.6667)))
        // From edition 4 on also the pictures that came late, and the latest of them with what ran before it.
        let found = try #require(try Self.beat(#"{"art":"takt","t":4,"ruckler":3,"schlimm":[3.2,61,"film","2 karte, 1 palmen",9,12],"helfer":true}"#))
        #expect(found.hitches == 3 && found.worst == .init(time: 3.2, milliseconds: 61, cause: "2 karte, 1 palmen"))
        let none = try #require(try Self.beat(#"{"art":"takt","t":4,"ruckler":0,"schlimm":null}"#))
        #expect(none.hitches == 0 && none.worst == nil)
        for wrong in ["{}", "[]", #"{"art":"anderes"}"#, #"{"art":"takt"}"#, #"{"art":5}"#] {
            #expect(OwnWorldMessage(try Self.said(wrong)) == nil, "\(wrong)")
        }
        #expect(OwnWorldMessage("bereit") == nil)
    }

    @Test func thePagesAnswers() throws {
        #expect(OwnWorldMessage.heights(try Self.said("[[1,2,3.5],[1,2,-4]]")) == [3.5, -4])
        #expect(OwnWorldMessage.heights(try Self.said("[[1,2],[1,2,3]]")) == nil && OwnWorldMessage.heights(nil) == nil)
        #expect(OwnWorldMessage.heights(try Self.said("[[1,2,null]]")) == nil)
        #expect(OwnWorldMessage.ways(try Self.said(#"{"art":"fahrt","kamera":[[1,2,3,4,5,6,52]]}"#)) == [[1, 2, 3, 4, 5, 6, 52]])
        #expect(OwnWorldMessage.ways(try Self.said(#"{"art":"fahrt"}"#)) == nil)
        let picture = try #require(OwnWorldMessage.Picture(try Self.said(#"["data:image/jpeg;base64,AA==",16.6,1800.2]"#)))
        #expect(picture.told == "data:image/jpeg;base64,AA==" && picture.waited == 17 && picture.made == 1_800)
        for wrong in [#"["",16.6]"#, #"[1,2,3]"#, #"["",null,3]"#, "{}"] { #expect(OwnWorldMessage.Picture(try Self.said(wrong)) == nil, "\(wrong)") }
        #expect(OwnWorldMessage.Picture(nil) == nil && OwnWorldMessage.Picture("data:") == nil)
    }

    /// Z835: a number no `Int` holds ended the app, at every opening of the diagnostics again.
    @Test(arguments: ["1e20", "-1e20", "1e300", "9223372036854775808", "-5"])
    func numbersThatCannotBe(_ number: String) throws {
        let words = ["speicher", "bilder", "ms", "stufe", "ruckler"].map { "\"\($0)\":\(number)" }.joined(separator: ",")
        let beat = try #require(try Self.beat(#"{"art":"takt","t":4,\#(words)}"#))
        #expect(try #require(beat.graphics) >= 0 && beat.graphics ?? .infinity <= 99_999)
        var measured = OwnWorldMeasurement(look: .own)
        measured.take(beat, off: nil)
        #expect(measured.lines.contains { $0.contains(number.hasPrefix("-") ? "graphics about 0 MB" : "graphics about 99999 MB") }, "\(measured.lines)")
        let picture = try #require(OwnWorldMessage.Picture(try Self.said(#"["data:",\#(number),\#(number)]"#)))
        #expect((0...3_600_000).contains(picture.waited) && (0...3_600_000).contains(picture.made))
    }

    @Test func theFlightGoesInAsData() throws {
        let track = OwnWorldTrack(OwnWorldTrackTests.flight(), fans: [])
        let text = try #require(OwnWorldWord.flight(track, look: .wide, below: 14, height: 874, lead: 17))
        let read = try #require(try Self.said(text) as? [String: Any])
        #expect((read["werte"] as? [Any])?.count == track.values.count && read["blick"] as? String == "weit")
        #expect(OwnWorldMessage.number(read["takt"]) == 60 && OwnWorldMessage.number(read["ab"]) == track.start && OwnWorldMessage.number(read["unten"]) == 14)
        #expect(OwnWorldWord.flight(track, look: .own, below: 14, height: 874, lead: 17)?.contains(#""blick":"heute""#) == true)
        // About half a megabyte: what WebKit takes in one go without a pause.
        #expect(text.utf8.count < 700_000, "\(text.utf8.count)")
    }

    /// Everything the page has to know for line and markers in one question of at most 4,000 places.
    @Test func theHeightsAreAskedInOneGo() {
        let count = FilmWorldGround.places(OwnWorldTrackTests.flight()).count
        #expect((500...4_000).contains(count), "\(count)")
    }

    /// Crash of 28.12., 19:23: which page of the launch it was, and what it took of the app's addresses and did not give back.
    @Test func theReportOfTheAddresses() throws {
        func space(_ script: UInt64) -> AddressSpace {
            AddressSpace([.init(start: 0, size: 512 << 20, tag: 2), .init(start: 1 << 30, size: script << 20, tag: 63)], in: 0..<8 << 30)
        }
        var late = OwnWorldMeasurement(look: .own)
        late.addresses = .init(opened: 2, before: space(0), film: space(2_048), after: space(1_024))
        #expect(late.lines.suffix(3) == [
            "own world: page 2 of this launch, addresses before: free 7680 MB, largest piece 7168, 2 regions; most: malloc 512, JavaScript 0",
            "own world: addresses at the film's end: free -2048 MB, largest piece -2048; JavaScript +2048",
            "own world: addresses after: free -1024 MB, largest piece -1024; JavaScript +1024; "
                + "now free 6656 MB, largest piece 6144, 2 regions; most: JavaScript 1024, malloc 512"
        ], "\(late.lines.suffix(3))")
        #expect(try JSONDecoder().decode(OwnWorldMeasurement.self, from: JSONEncoder().encode(late)) == late)
    }

    /// A page needs a large piece in one, not much in sum; the first one of a launch far more than the later ones.
    @Test(arguments: [(1, 6_000, true), (1, 1_024, true), (1, 1_023, false), (2, 1_023, true), (3, 256, true), (2, 255, false), (1, 0, false)])
    func aPageNeedsRoom(opened: Int, largest: Int, isEnough: Bool) {
        // Every second piece is taken, so four times as much is free in sum.
        let piece = UInt64(largest) << 20, taken = (0..<4).map { AddressSpace.Region(start: UInt64($0) * (piece + 4_096) + piece, size: 4_096, tag: 1) }
        let space = AddressSpace(taken, in: 0..<4 * (piece + 4_096))
        #expect(space.largest == largest && space.free == 4 * largest)
        #expect(OwnWorldMeasurement.Addresses(opened: opened, before: space).hasRoom == isEnough)
        #expect(OwnWorldMeasurement.Addresses(opened: opened, before: nil).hasRoom, "the system does not say")
    }

    @Test func theReport() throws {
        var measurement = OwnWorldMeasurement(look: .own)
        #expect(measurement.lines.count == 3 && measurement.lines.allSatisfy { $0.hasPrefix("own world: ") })
        #expect(measurement.lines[0].contains("look own, edition ?"))
        measurement.number = 2
        (measurement.ready, measurement.flight, measurement.from) = (900, 2_400, 0)
        for index in 0..<700 {
            let beat = OwnWorldMessage.Beat(time: Double(index), clock: 0, lead: 25, pictures: index == 5 ? 31 : 60, milliseconds: 16.7, slowest: 21,
                                            step: index % 3, scale: 1)
            measurement.take(beat, off: 0.004)
        }
        (measurement.problem, measurement.word, measurement.until, measurement.ends) = (.ended, "zu viel\nSpeicher ü", 31.25, 1)
        measurement.memory = .init(before: 210, both: 540, most: 560, after: 300)
        measurement.heat = [0, 1]
        let lines = measurement.lines
        #expect(measurement.beats.count == OwnWorldMeasurement.mostBeats)
        #expect(lines[0].hasSuffix("page ready after 900 ms, flight after 2400 ms, shown from 0.0 s until 31.2 s"), "\(lines[0])")
        #expect(lines[1] == "own world: Apple's map instead, iOS ended the page: zu vielSpeicher ")
        #expect(lines[2].contains("pictures a second 60.0 (least 31.0)") && lines[2].contains("sharpness step 0 to 2"))
        #expect(lines[3].contains("off by 4.0 ms (most 4.0)"))
        #expect(lines[3].hasSuffix("strayed pictures 0"))
        (measurement.hasLastPicture, measurement.picture) = (true, 240)
        #expect(measurement.lines[3].hasSuffix(", last picture ours, the page gave it after 240 ms"))
        (measurement.hasLastPicture, measurement.picture) = (false, 3_900)
        #expect(measurement.lines[3].hasSuffix(", last picture Apple's, the page gave it after 3900 ms"))
        measurement.pictureSteps = [16, 3_400, 400, 84]
        #expect(measurement.lines[3].hasSuffix(", the page gave it after 3900 ms (waited 16, made 3400, sent 400, read 84)"))
        #expect(try JSONDecoder().decode(OwnWorldMeasurement.self, from: JSONEncoder().encode(measurement)) == measurement)
        measurement.pictureSteps = nil
        (measurement.hasOwnPage, measurement.rate) = (true, 60)
        #expect(measurement.lines[3].hasSuffix(", the page gave it after 3900 ms, the album's page ours"))
        #expect(measurement.lines[0].hasSuffix(", made for 60 pictures a second"), "\(measurement.lines[0])")
        measurement.hasOwnPage = false
        #expect(measurement.lines[3].hasSuffix(", the page gave it after 3900 ms, the album's page Apple's"))
        #expect(lines[4].contains("210 MB before, 540 with both maps, 560 most, 300 after; page ended 1 times; heat 0 to 1"))
        #expect(lines.allSatisfy { $0.unicodeScalars.allSatisfy(\.isASCII) })
        let again = try JSONDecoder().decode(OwnWorldMeasurement.self, from: JSONEncoder().encode(measurement))
        #expect(again == measurement)
        #expect(!lines.contains { $0.contains("hitches") }, "a page that does not count them says nothing about them")
        var late = OwnWorldMeasurement(look: .own)
        for (index, worst) in [48.0, 61.4, nil].enumerated() {
            var beat = OwnWorldMessage.Beat(time: Double(index), pictures: 60, milliseconds: 16.7, slowest: 21, step: 0, scale: 1)
            (beat.hitches, beat.worst) = (worst == nil ? 0 : 2, worst.map { .init(time: Double(index) + 0.5, milliseconds: $0, cause: "2 Karte ü") })
            late.take(beat, off: nil)
        }
        #expect(late.lines.contains("own world: 4 hitches, the longest 61 ms at 1.5 s: 2 Karte "), "\(late.lines)")
        #expect(try JSONDecoder().decode(OwnWorldMeasurement.self, from: JSONEncoder().encode(late)) == late)
        // Refused by WebKit, the lock keeps the page out of the film, and the report says so (Mac run 52279453923).
        var locked = OwnWorldMeasurement(look: .own)
        (locked.problem, locked.word) = (.network, "Invalid or unsupported regular expression.")
        #expect(locked.lines.contains("own world: Apple's map instead, the network could not be shut off: Invalid or unsupported regular expression."))
    }
}
