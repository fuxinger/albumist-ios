#if ALBUMIST_OWNER
import Foundation
import Testing
import UIKit
import AlbumistCore
@testable import Albumist

/// What the big self-test reads on a photo shown as a cover or in a film (A228), on drawn pictures: a landscape is nothing to look at, a
/// letter is a paper, a bank statement a secret one. The rules themselves are tested on Linux (`OwnerPicturesTests`).
@Suite("Owner pictures") @MainActor
struct OwnerPictureReaderTests {
    /// A made-up statement, with the bank code of the examples in every description of an IBAN. As much writing as a real one has: the
    /// simulator knows no paper by its outline (it says 25 hundredths of every page), so here only the text shows that it is one.
    private static func statement() throws -> LoadedImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let words = ["Musterbank", "Kontoauszug Nr. 4", "Beispiel und Muster", "IBAN DE89 3704 0044 0532 0130 00", "Datum   Betrag", "01.02.   12,50 EUR",
                     "03.02.   48,00 EUR", "04.02.   23,90 EUR", "07.02.   64,10 EUR", "09.02.   8,75 EUR", "11.02.   31,20 EUR",
                     "Neuer Kontostand   1.234,56 EUR"]
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1_500, height: 2_000), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_500, height: 2_000))
            for (index, line) in words.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 120, y: 110 + index * 150),
                                        withAttributes: [.font: UIFont.systemFont(ofSize: 76), .foregroundColor: UIColor.black])
            }
        }
        return try #require(LoadedImage(image))
    }

    /// What Vision makes of the papers drawn for the check, on this iOS: the same lines stand in the report from Fuchs' iPhone (Z692).
    @Test func theMadeUpPapersAreRead() async throws {
        let checks = await OwnerPaper.checks(reading: { try await OwnerPictureReader.text(on: $0) }, stoppingWhen: { false })
        for line in checks.last?.how ?? [] { print("OWNERPAPERS_READ \(line)") }
        #expect(checks.map(\.code) == [OwnerPaper.unknown, OwnerPaper.lost] && checks.first?.count == 0, "\(checks.first?.how ?? [])")
        #expect(checks.last?.how?.count == OwnerPaper.all.count)
    }

    @Test func itReadsWhatIsThere() async throws {
        let landscape = try await OwnerPictureReader.read(SecondLookReadingTests.picture(.landscape, width: 2_000))
        let letter = try await OwnerPictureReader.read(SecondLookReadingTests.picture(.page, width: 2_000))
        let started = ContinuousClock.now
        let statement = try await OwnerPictureReader.read(Self.statement())
        print("OWNERPICTURES_READ \(started.duration(to: .now)) landscape \(landscape) letter \(letter) statement \(statement)")
        #expect(landscape.lines == 0 && !landscape.isSecret && !landscape.isPaper && landscape.faces == 0 && landscape.pixels == 2_000)
        #expect(letter.lines >= 8 && letter.isPaper && !letter.isSecret)
        #expect(statement.isSecret && statement.isPaper && statement.lines >= 6)
        func faults(_ look: OwnerPicture.Look) -> [OwnerPicture.Rule] { OwnerPicture(photo: "a", build: "1", look: look, seconds: 1).faults(.photo) }
        #expect(faults(statement).contains(.secret) && faults(letter).contains(.paper) && !faults(landscape).contains(.paper))
    }
}
#endif
