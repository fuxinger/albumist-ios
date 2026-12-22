import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// The passport's stamps as they are drawn (E30-109): every form says arrival, country, month and year, and nothing of it
/// stands outside the stamp, however long the country's name is.
@Suite("How a stamp is drawn")
struct StampDrawingTests {
    static let texts = StampDrawing.Texts(arrival: "EINREISE", country: "VEREINIGTE ARABISCHE EMIRATE", month: "SEPT", year: "2019",
                                          number: "148", numberTitle: "LAND", numberNote: "NR.")

    @Test(arguments: PassportStamp.Form.allCases)
    func everyFormSaysCountryMonthAndYear(form: PassportStamp.Form) {
        let stamp = PassportStamp(form: form, ink: .petrol, tilt: 5)
        let drawing = stamp.drawing(Self.texts, seed: "AE")
        let said = drawing.words.map(\.text).joined(separator: " ")
        for text in ["EINREISE", "VEREINIGTE ARABISCHE EMIRATE", "SEPT", "2019"] { #expect(said.contains(text), "\(form): \(said)") }
        #expect(said.contains("148") == (form == .ticket), "the number stands on the ticket alone")
        #expect((drawing.outline != nil) == (form == .circle))
        #expect(drawing.words.allSatisfy { $0.size >= 11.5 }, "nothing smaller than on the draft")
    }

    /// Lines and words stay inside the stamp's area, the uneven edge included.
    @Test(arguments: PassportStamp.Form.allCases)
    func nothingStandsOutside(form: PassportStamp.Form) {
        let stamp = PassportStamp(form: form, ink: .petrol, tilt: 5)
        for seed in ["AE", "IT", "GB", "NZ", "XK"] {
            let drawing = stamp.drawing(Self.texts, seed: seed)
            for line in drawing.lines {
                for point in line.points {
                    #expect(point.x >= 0 && point.x <= stamp.size.width && point.y >= 0 && point.y <= stamp.size.height, "\(form) \(seed): \(point)")
                }
            }
            for word in drawing.words {
                switch word.placement {
                case .straight(let x, let y, let width):
                    #expect(x - width / 2 >= 4 && x + width / 2 <= stamp.size.width - 4 && y - word.size * 0.75 >= 4 && y <= stamp.size.height - 6,
                            "\(form): '\(word.text)'")
                case .arc(_, let radiusX, let radiusY, _, let length):
                    #expect(length < Double.pi * (radiusX + radiusY) / 2 * 0.9, "\(form): words above and below never meet")
                }
            }
        }
    }

    /// The lines are uneven as rubber on paper, but the same every time, and the stamp's inner line never crosses its frame.
    @Test func theSameCountryIsDrawnTheSameEveryTime() {
        let stamp = PassportStamp(country: "IT")
        #expect(stamp.drawing(Self.texts, seed: "IT") == stamp.drawing(Self.texts, seed: "it"))
        #expect(stamp.drawing(Self.texts, seed: "IT") != stamp.drawing(Self.texts, seed: "FR"))
        let frame = stamp.drawing(Self.texts, seed: "IT").lines
        let straight = frame[0].points.filter { $0.x > 20 && $0.x < 130 && $0.y < 20 }.map(\.y)
        #expect(Set(straight.map { ($0 * 10).rounded() }).count > 3, "a long side bends a little")
        #expect(straight.allSatisfy { abs($0 - 3) < 1 })
    }

    /// Words on an arc stand evenly on it, read from left to right above and below, and are turned with it.
    @Test func lettersStandEvenlyOnTheArc() {
        for atTop in [true, false] {
            let arc = StampDrawing.Placement.arc(center: .init(75, 52), radiusX: 62, radiusY: 38, atTop: atTop, length: 130)
            let places = arc.letterPlaces(at: stride(from: -60.0, through: 60, by: 10).map { $0 })
            #expect(places.count == 13)
            #expect(abs(places[6].x - 75) < 0.001 && abs(places[6].y - (atTop ? 14 : 90)) < 0.001 && abs(places[6].angle) < 0.001)
            for (one, next) in zip(places, places.dropFirst()) {
                #expect(next.x > one.x, "from left to right")
                #expect(abs(hypot(next.x - one.x, next.y - one.y) - 10) < 0.3, "evenly spaced")
                #expect(abs(sin(one.angle - atan2(next.y - one.y, next.x - one.x))) < 0.25, "turned with the line")
            }
            #expect(places.allSatisfy { abs(pow(($0.x - 75) / 62, 2) + pow(($0.y - 52) / 38, 2) - 1) < 0.02 }, "on the line")
        }
        #expect(StampDrawing.Placement.straight(x: 0, y: 0, width: 10).letterPlaces(at: [0]).isEmpty)
    }

    /// A long name is pressed together, a very long one written smaller too, and it always fits.
    @Test func aLongNameFitsItsPlace() {
        let place = StampDrawing.Placement.straight(x: 57, y: 52, width: 88)
        #expect(place.fit(natural: 60) == (1, 1))
        for natural in [88.0, 100, 120, 200, 400] {
            let fit = place.fit(natural: natural)
            #expect(fit.across >= 0.72 && fit.size <= 1 && natural * fit.across * fit.size <= 88.001, "\(natural)")
        }
        #expect(place.fit(natural: 110).size == 1, "first pressed together")
    }
}
