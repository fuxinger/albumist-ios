import Foundation

/// Fable's version 2 „Reisemagazin“, its finale (FABLE-IDEEN.md, Phase 2, Schritt 6: „Finale: Lichtlauf, die Fotos springen
/// auf, lösen sich und reihen sich über dem Abspann „9 Tage · 6 Orte · 312 Fotos · 1.240 km“; das Schlussfoto liegt hell
/// dahinter“): after the light run (`FilmEnding.lightRun`) the photos standing on their stems leave them one after the
/// other and line up above the closing titles, and the last stop's photo comes up bright behind them (`lineupPhotos`).
extension TripFlight {
    /// The photos leave their stems once the last one has settled on its stem (`spring`: settled within 0.6 s) ...
    static let lineupSettle = 0.6
    /// ... each in this long, the lowest on the map first, each next one this much later (blind critique 4.12.2026: one
    /// after the other 0.08 s apart, two photos going the same way ran over each other; 0.02 s apart none hides more than
    /// a tenth of another on Fable's 14 places, `TripFlightMagazineClearTests`) ...
    static let lineupMove = 0.9
    static let lineupStagger = 0.02
    /// ... into a row (two rows from `lineupTwoRows` photos on) this far above the closing titles' band, each at most
    /// `lineupSide` wide, `lineupGap` from the next and `lineupMargin` from the screen's edges.
    static let lineupSide = 56.0
    static let lineupGap = 10.0
    static let lineupAbove = 20.0
    static let lineupMargin = 20.0
    static let lineupTwoRows = 8
    /// The last photo comes up behind them as they leave.
    static let finalPhotoFade = 1.2

    /// When the first photo leaves its stem; nil without the row.
    public var lineupStart: Double? {
        guard lineupPhotos, farewell == nil, let last = pops.max() else { return nil }
        return last + Self.lineupSettle
    }

    /// How far stop `index`'s photo has gone from its stem into its place in the row at `t`: 0 on its stem, 1 in the row.
    /// The lowest on the map leaves first (`lineupTurns`), out of the way of those above it.
    func lineup(_ index: Int, at t: Double) -> Double {
        guard let start = lineupStart, pops.indices.contains(index), lineupTurns.indices.contains(index) else { return 0 }
        let stagger = lineupFades ? Self.lineupFadeStagger : Self.lineupStagger
        return Self.ramp(t, from: start + Double(lineupTurns[index]) * stagger, seconds: lineupFades ? Self.lineupFadeSeconds : Self.lineupMove)
    }

    /// Each stop's place in the row (`lineupSlot`), as its photo stands on the map when they leave their stems (`camera`,
    /// `standing`): from left to right; in two rows the higher ones above, each row from left to right. So each photo
    /// goes into the row without crossing another's way (blind critique 4.12.2026: in the trip's order, the first three
    /// places of the Tuscany trip lying from east to west, three photos ran over each other on their way). A place off the
    /// picture comes last, in the trip's order. `turns`: when each leaves, the lowest on the map first.
    static func lineupOrder(stops: [Stop], camera: FilmCamera, lens: FilmLens, side: Double, leans: [Double]) -> (places: [Int], turns: [Int]) {
        let spots = stops.indices.map { index -> (x: Double, y: Double) in
            guard let point = lens.project(stops[index].coordinate, camera: camera) else { return (.infinity, .infinity) }
            let stand = stand(side: side, lean: leans.indices.contains(index) ? leans[index] : 0, lift: 1)
            return (point.x + stand.x, point.y + stand.y)
        }
        let rows = stops.count >= Self.lineupTwoRows ? 2 : 1
        let perRow = (stops.count + rows - 1) / max(rows, 1)
        let byHeight = stops.indices.sorted { (spots[$0].y, $0) < (spots[$1].y, $1) }
        let upper = rows == 2 ? Array(byHeight.prefix(perRow)) : Array(stops.indices)
        let lower = rows == 2 ? Array(byHeight.dropFirst(perRow)) : []
        var places = Array(stops.indices), turns = Array(stops.indices)
        for (offset, row) in [upper, lower].enumerated() {
            for (column, index) in row.sorted(by: { (spots[$0].x, $0) < (spots[$1].x, $1) }).enumerated() {
                places[index] = offset * perRow + column
            }
        }
        for (turn, index) in byHeight.reversed().enumerated() { turns[index] = turn }
        return (places, turns)
    }

    /// How strongly the last photo shows behind the row at `t`.
    func finalPhoto(at t: Double) -> Double {
        guard let start = lineupStart else { return 0 }
        return Self.ramp(t, from: start, seconds: Self.finalPhotoFade)
    }

    /// Where stop `index`'s photo stands in the row: its middle in the screen's points from the top left, and its side.
    /// In its place (`lineupPlaces`) from left to right, the row's lower edge `lineupAbove` over the titles' band
    /// (`titles`; without it, where Build 58's trip ends); from `lineupTwoRows` photos on in two rows, the first places
    /// the upper.
    public func lineupSlot(_ index: Int) -> FilmStand {
        let count = max(stops.count, 1)
        let rows = count >= Self.lineupTwoRows ? 2 : 1
        let perRow = (count + rows - 1) / rows
        let room = lens.width - 2 * Self.lineupMargin
        let side = max(min(Self.lineupSide, (room - Double(perRow - 1) * Self.lineupGap) / Double(perRow)), 1)
        let place = lineupPlaces.indices.contains(index) ? lineupPlaces[index] : index
        let row = min(place / perRow, rows - 1), column = place - row * perRow
        let inRow = row == rows - 1 ? count - row * perRow : perRow
        let width = Double(inRow) * side + Double(inRow - 1) * Self.lineupGap
        let bottom = (titles ?? lens.height * Self.finaleBand.bottom) - Self.lineupAbove
        return FilmStand(side: side, x: (lens.width - width) / 2 + side / 2 + Double(column) * (side + Self.lineupGap),
                         y: bottom - side / 2 - Double(rows - 1 - row) * (side + Self.lineupGap), lean: 0)
    }
}
