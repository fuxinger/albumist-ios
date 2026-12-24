import Foundation
import Testing
@testable import AlbumistCore

/// The part of a photo the start page's stage shows (A204): people in a landscape photo stay in it, no face under the words.
@Suite("The stage's crop")
struct TravelStageCropTests {
    typealias Face = TravelStageCrop.Face
    /// The stage's photo, `TravelBookCover.shape`.
    static let shape = 400 / 499.5

    private static func crop(_ aspect: Double, _ faces: [Face] = [], usual: (x: Double, y: Double) = (0.5, 0.5)) -> TravelStageCrop {
        TravelStageCrop(aspect: aspect, shape: shape, usual: usual, faces: faces)
    }

    @Test func withoutPeopleTheUsualPartIsShown() {
        let wide = Self.crop(4 / 3)
        #expect(wide.x == 0.5 && abs(wide.width - Self.shape * 3 / 4) < 1e-12 && wide.height == 1 && wide.top == 0)
        #expect(abs(wide.left - (1 - wide.width) / 2) < 1e-12)
        let upright = Self.crop(3 / 4, usual: (0.5, 1.0 / 3))
        #expect(upright.width == 1 && upright.left == 0 && upright.height < 1 && upright.y == 1.0 / 3)
        #expect(upright.top >= 0 && upright.top + upright.height <= 1)
    }

    /// Two at the right edge: they are in the middle as far as the photo reaches.
    @Test func thePeopleStayInALandscapePhoto() {
        let pair = [Face(x: 0.8, y: 0.3, width: 0.06, height: 0.1), Face(x: 0.9, y: 0.32, width: 0.06, height: 0.1)]
        let crop = Self.crop(4 / 3, pair)
        #expect(abs(crop.x - 0.88) < 1e-12)
        #expect(abs(crop.left + crop.width - 1) < 1e-12, "past the photo's edge: \(crop)")
        for face in pair { #expect(face.x >= crop.left && face.x + face.width <= crop.left + crop.width) }
        // An upright photo keeps its middle: nothing is cut at its sides.
        #expect(Self.crop(3 / 4, pair).x == 0.5)
    }

    /// A group wider than the stage: the largest faces, never the gap between two far apart.
    @Test func aWideGroupKeepsTheOnesInFront() {
        let front = Face(x: 0.1, y: 0.3, width: 0.12, height: 0.2), beside = Face(x: 0.3, y: 0.3, width: 0.1, height: 0.16)
        let far = Face(x: 0.9, y: 0.3, width: 0.05, height: 0.08)
        for order in [[front, beside, far], [far, beside, front], [beside, far, front]] {
            let crop = Self.crop(4 / 3, order)
            #expect(abs(crop.x - 0.25) < 1e-12, "\(crop)")
            for face in [front, beside] { #expect(face.x >= crop.left - 1e-12 && face.x + face.width <= crop.left + crop.width + 1e-12) }
        }
    }

    @Test func aFaceUnderTheWordsIsFound() {
        let high = Face(x: 0.45, y: 0.2, width: 0.1, height: 0.15), low = Face(x: 0.45, y: 0.7, width: 0.1, height: 0.15)
        let crop = Self.crop(4 / 3, [high])
        #expect(!crop.hidesFace([high], under: 0.55))
        #expect(crop.hidesFace([high, low], under: 0.55))
        // Cut away at the side, or below the shown part: nobody there.
        #expect(!Self.crop(4 / 3).hidesFace([Face(x: 0.95, y: 0.7, width: 0.04, height: 0.1)], under: 0.55))
        #expect(!Self.crop(0.5, usual: (0.5, 0.2)).hidesFace([Face(x: 0.4, y: 0.9, width: 0.1, height: 0.08)], under: 0.55))
        #expect(!crop.hidesFace([Face(x: 0.5, y: 0.8, width: 0, height: 0)], under: 0.55))
    }

    /// Whatever the photo and the faces: the shown part lies in the photo and has the stage's shape.
    @Test func thePartAlwaysLiesInThePhoto() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<2_000 {
            let aspect = Double.random(in: 0.2...5, using: &random)
            let faces = (0..<Int.random(in: 0...4, using: &random)).map { _ in
                Face(x: .random(in: -0.1...1, using: &random), y: .random(in: -0.1...1, using: &random),
                     width: .random(in: 0...0.5, using: &random), height: .random(in: 0...0.5, using: &random))
            }
            let crop = Self.crop(aspect, faces, usual: (0.5, 0.4))
            #expect(crop.left >= 0 && crop.top >= 0 && crop.left + crop.width <= 1 + 1e-9 && crop.top + crop.height <= 1 + 1e-9, "\(aspect) \(faces)")
            #expect(abs(crop.width * aspect / crop.height - Self.shape) < 1e-9, "\(aspect)")
        }
        #expect(Self.crop(.nan).width == 1 && Self.crop(0).height == 1)
    }
}
