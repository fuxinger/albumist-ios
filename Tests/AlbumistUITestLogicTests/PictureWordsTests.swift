import Foundation
import Testing
@testable import AlbumistUITestLogic

/// Z592: a text whose every letter is in the picture is not clipped, one cut on its line stays a finding.
@Suite("Words read in the picture of the screen")
struct PictureWordsTests {
    /// The two texts of the night runs 51894303646 and 52043578495, as a reader gives them, the pin's symbol before the place too.
    @Test(arguments: [("Whole Trip", ["Whole Trip"]), ("Kyoto Gyoen", ["Kyoto Gyoen"]), ("Kyoto Gyoen", ["& Kyoto Gyoen"]),
                      ("Kyoto Gyoen", ["Kyoto", "Gyoen"]), ("Ganze Reise", ["GANZE REISE"]), ("Präfektur Kyōto", ["Prafektur Kyoto"])])
    func aTextWithAllItsLettersIsShown(_ label: String, _ lines: [String]) {
        #expect(PictureWords.showsAll(of: label, in: lines))
    }

    @Test(arguments: [("Kyoto Gyoen", ["Kyoto Gy…"]), ("Kyoto Gyoen", ["Kyoto Gyoe..."]), ("Ganze Mediathek", ["Gan…thek"]),
                      ("Whole Trip", ["hole Trip"]), ("Whole Trip", []), ("Kyoto Gyoen", ["Gyoen Kyoto"])])
    func aTextCutOnItsLineIsNot(_ label: String, _ lines: [String]) {
        #expect(!PictureWords.showsAll(of: label, in: lines))
    }

    /// A reader without a dictionary takes the l for an I and the O for a 0; that says nothing about a cut.
    @Test func signsThatLookTheSameCountAsOne() {
        #expect(PictureWords.showsAll(of: "Italien, 10 Orte", in: ["ltaIien, 1O 0rte"]))
        #expect(!PictureWords.showsAll(of: "Italien, 10 Orte", in: ["ltaIien, 1O"]))
    }

    /// A symbol or a sign alone has no letters to look for: never taken as shown.
    @Test(arguments: ["", "…", "·"]) func aLabelWithoutALetterIsNeverShown(_ label: String) {
        #expect(!PictureWords.showsAll(of: label, in: ["…", "anything"]))
    }
}
