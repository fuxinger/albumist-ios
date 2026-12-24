import CoreImage
import Foundation
import Testing
import UIKit
import Vision
import AlbumistCore
@testable import Albumist

/// What Vision reads on a picture of the size of the small preview (512 pixels), as the second look asks it (E30-149): only a picture with
/// nothing on it may show again. Drawn pictures, no photo and no access to Photos. When the look happens, what it stores and what a
/// missing preview means is tested on Linux (`SecondLookTests`, `SecondLookHeldUpTests`).
@Suite("The second look reads the small preview")
@MainActor
struct SecondLookReadingTests {
    enum Drawn: String, CaseIterable, Sendable {
        case landscape, page, word, code

        var showsNoText: Bool { self == .landscape }
    }

    /// 512 × 384 pixels: a landscape, a page of writing as a photo of a letter has it, a landscape with one word and one with a code.
    static func picture(_ kind: Drawn, width: CGFloat = 512) throws -> LoadedImage {
        let size = CGSize(width: width, height: width * 0.75), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.scaleBy(x: width / 512, y: width / 512)
            if kind == .page {
                UIColor.white.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 512, height: 384))
                for line in 0..<12 { write("Beispiel Zeile \(line + 1): Muster und Worte", at: CGPoint(x: 36, y: 24 + line * 28), size: 19) }
                return
            }
            let bands: [(Int, UIColor)] = [(0, .systemBlue), (150, .systemTeal), (230, .systemGreen)]
            for (top, colour) in bands {
                colour.setFill()
                context.fill(CGRect(x: 0, y: top, width: 512, height: 384 - top))
            }
            UIColor.systemYellow.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 380, y: 40, width: 66, height: 66))
            if kind == .word { write("BEISPIEL", at: CGPoint(x: 60, y: 280), size: 40) }
            if kind == .code { code("ALBUMIST BEISPIEL 1234567890")?.draw(in: CGRect(x: 60, y: 90, width: 220, height: 220)) }
        }
        return try #require(LoadedImage(image))
    }

    private static func write(_ words: String, at point: CGPoint, size: CGFloat) {
        (words as NSString).draw(at: point, withAttributes: [.font: UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.black])
    }

    private static func code(_ words: String) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(words.utf8), forKey: "inputMessage")
        guard let code = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let image = CIContext().createCGImage(code, from: code.extent) else { return nil }
        return UIImage(cgImage: image)
    }

    @Test(arguments: Drawn.allCases)
    func onlyAPictureWithNothingOnItShowsNoText(_ kind: Drawn) async throws {
        let showsNoText = try await VisionAnalyzer.showsNoText(Self.picture(kind)), readsCodes = try await Self.readsCodes()
        print("A183_READ \(kind.rawValue) shows_no_text=\(showsNoText) vision_reads_codes=\(readsCodes)")
        withKnownIssue("Vision reads no code at all here: the simulator cannot build the model for them") {
            #expect(showsNoText == kind.showsNoText)
        } when: {
            kind == .code && !readsCodes
        }
    }

    /// Whether Vision finds a large code on white, with nothing else on it. The simulator of iOS 27.2 on GitHub's Macs does not (run
    /// 51604900573: "MRCErrorDomain -6001, Unable to compile network" at every search for codes, and no code found). Where it does,
    /// the picture with a code is tested as hard as the others.
    static func readsCodes() async throws -> Bool {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1_000, height: 1_000), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_000, height: 1_000))
            code("ALBUMIST BEISPIEL 1234567890")?.draw(in: CGRect(x: 200, y: 200, width: 600, height: 600))
        }
        let picture = try #require(LoadedImage(image))
        return try await !DetectBarcodesRequest().perform(on: picture.cgImage, orientation: picture.orientation).isEmpty
    }

    /// Too small to read anything on it: no answer, so the photo stays hidden, whatever it shows.
    @Test(arguments: [Drawn.landscape, .page])
    func aTinyPreviewGivesNoAnswer(_ kind: Drawn) async throws {
        let picture = try Self.picture(kind, width: 240)
        await #expect(throws: AnalysisError.self) { try await VisionAnalyzer.showsNoText(picture) }
    }
}
