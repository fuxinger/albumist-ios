import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The eighth recording of the film (2.12.2026): while the camera came down, the line was thick behind the pen and thin
/// at it, with a break between. Apple's map draws a line's tiles as wide as the camera's distance says when they are
/// drawn, and the film had begun to draw again only the piece a line grew by (against M2 of the fifth recording: drawn
/// whole every frame, the line fell up to 0.7 s behind the pen). Test gap: no test asked from how far away each piece of
/// line on the map had been drawn (`FilmLineRedraw`).
extension TripFlightTests {
    /// Each leg's line in this many pieces, each remembering the camera's distance when it was last drawn.
    static let linePieces = 200

    /// How the film's lines were drawn (`drawLines`).
    struct LineDrawing {
        /// The worst ratio between the camera's distance in a frame and the one a piece of line on the map then had
        /// been drawn from.
        var worst = 1.0
        /// When the lines were drawn whole.
        var wholes: [Double] = []
        /// In how many frames a line changed.
        var changing = 0
    }

    /// The film's lines drawn as `FilmMap.show` draws them, frame by frame at 60 frames a second: every line that shows
    /// whole when `FilmLineRedraw` says so, a line that fades whole, else only the piece a line grew by.
    static func drawLines(_ flight: TripFlight) -> LineDrawing {
        let legs = flight.route.legs.count
        var redraw = FilmLineRedraw()
        var drawnFrom = Array(repeating: [Double?](repeating: nil, count: linePieces), count: legs)
        var tips = Array(repeating: 0.0, count: legs), opacities = Array(repeating: 1.0, count: legs)
        var drawing = LineDrawing()
        for (t, frame) in frames(flight) {
            let distance = frame.camera.distance
            let whole = zip(frame.lineTips, frame.lineOpacities).contains { $0 > 0 && $1 > 0 } && redraw.whole(at: distance)
            if whole { drawing.wholes.append(t) }
            var changed = false
            for leg in tips.indices where leg < frame.lineTips.count {
                let tip = frame.lineTips[leg], opacity = frame.lineOpacities[leg]
                let changes = tip != tips[leg] || opacity != opacities[leg]
                changed = changed || changes
                var pieces = 0..<0
                if (whole && tip > 0 && opacity > 0) || (changes && opacity != opacities[leg]) {
                    pieces = 0..<linePieces
                } else if changes {
                    let low = Int((min(tips[leg], tip) * Double(linePieces)).rounded(.down))
                    let high = Int((max(tips[leg], tip) * Double(linePieces)).rounded(.up))
                    pieces = max(low, 0)..<min(max(high, low + 1), linePieces)
                }
                for piece in pieces { drawnFrom[leg][piece] = distance }
                tips[leg] = tip
                opacities[leg] = opacity
                guard tip > 0, opacity > 0 else { continue }
                for piece in 0..<linePieces where Double(piece) / Double(linePieces) < tip {
                    guard let from = drawnFrom[leg][piece] else { continue }
                    drawing.worst = max(drawing.worst, from / distance, distance / from)
                }
            }
            if changed { drawing.changing += 1 }
        }
        return drawing
    }

    @Test("Every piece of line on the map was drawn from nearly where the camera is, and whole only a few times a second",
          arguments: lengths)
    func lineDrawnFromNearlyHere(km: Double) {
        for flight in [Self.film(km), TripFlight(stops: Self.stops(km, count: 5), home: nil)] {
            let drawn = Self.drawLines(flight)
            #expect(drawn.worst <= FilmLineRedraw.largestChange + 1e-9,
                    "\(km) km: a piece of line drawn from \(drawn.worst) times as near or as far")
            let wholes = drawn.wholes
            let most = wholes.indices.map { start in wholes[start...].prefix { $0 < wholes[start] + 1 }.count }.max() ?? 0
            print("FILM_LINE \(km) km: worst \(drawn.worst), whole \(wholes.count) of \(drawn.changing) frames, at most \(most) a second")
            // Drawn whole every frame, 60 times a second, the line fell behind the pen (M2).
            #expect(most <= 20, "\(km) km: drawn whole \(most) times in a second")
            #expect(Double(wholes.count) <= 0.2 * Double(drawn.changing),
                    "\(km) km: drawn whole \(wholes.count) times, a line changed in \(drawn.changing) frames")
        }
    }

    @Test("The lines are drawn whole once the camera has been more than a little nearer and farther")
    func wholeOnceTheCameraMoved() {
        var redraw = FilmLineRedraw()
        let limit = FilmLineRedraw.largestChange
        // Each step: the camera's distance, and whether the lines are drawn whole then.
        let steps: [(distance: Double, whole: Bool)] = [
            (10_000, true), (10_000 * limit, false),
            // Back to where they were drawn whole, then a little nearer: nearest and farthest since differ by more.
            (10_000, false), (9_900, true),
            (9_900 / limit, false), (9_900 / limit / 1.01, true),
        ]
        for (index, step) in steps.enumerated() {
            let whole = redraw.whole(at: step.distance)
            #expect(whole == step.whole, "step \(index): \(step.distance) m")
        }
        #expect(redraw.since == (9_900 / limit / 1.01)...(9_900 / limit / 1.01))
    }
}
