import Foundation

/// Fable's version 2 „Reisemagazin“, its finale (FABLE-IDEEN.md, Phase 2, Schritt 6: „Finale: Lichtlauf, die Fotos springen
/// auf, lösen sich und reihen sich über dem Abspann „9 Tage · 6 Orte · 312 Fotos · 1.240 km“; das Schlussfoto liegt hell
/// dahinter“): after the light run (`FilmEnding.lightRun`) the photos standing on their stems leave them one after the
/// other and line up above the closing titles, and the last stop's photo comes up bright behind them (`lineupPhotos`).
extension TripFlight {
    /// The photos leave their stems once the last one has settled on its stem (`spring`: settled within 0.6 s) ...
    static let lineupSettle = 0.6
    /// ... each in this long, this much after the one before ...
    static let lineupMove = 0.9
    static let lineupStagger = 0.08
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
        guard lineupPhotos, let last = pops.max() else { return nil }
        return last + Self.lineupSettle
    }

    /// How far stop `index`'s photo has gone from its stem into its place in the row at `t`: 0 on its stem, 1 in the row.
    func lineup(_ index: Int, at t: Double) -> Double {
        guard let start = lineupStart, pops.indices.contains(index) else { return 0 }
        return Self.ramp(t, from: start + Double(index) * Self.lineupStagger, seconds: Self.lineupMove)
    }

    /// How strongly the last photo shows behind the row at `t`.
    func finalPhoto(at t: Double) -> Double {
        guard let start = lineupStart else { return 0 }
        return Self.ramp(t, from: start, seconds: Self.finalPhotoFade)
    }

    /// Where stop `index`'s photo stands in the row: its middle in the screen's points from the top left, and its side.
    /// The trip in order from left to right, the row's lower edge `lineupAbove` over the titles' band (`titles`; without
    /// it, where Build 58's trip ends); from `lineupTwoRows` photos on in two rows, the first one the upper.
    public func lineupSlot(_ index: Int) -> FilmStand {
        let count = max(stops.count, 1)
        let rows = count >= Self.lineupTwoRows ? 2 : 1
        let perRow = (count + rows - 1) / rows
        let room = lens.width - 2 * Self.lineupMargin
        let side = max(min(Self.lineupSide, (room - Double(perRow - 1) * Self.lineupGap) / Double(perRow)), 1)
        let row = min(index / perRow, rows - 1), column = index - row * perRow
        let inRow = row == rows - 1 ? count - row * perRow : perRow
        let width = Double(inRow) * side + Double(inRow - 1) * Self.lineupGap
        let bottom = (titles ?? lens.height * Self.finaleBand.bottom) - Self.lineupAbove
        return FilmStand(side: side, x: (lens.width - width) / 2 + side / 2 + Double(column) * (side + Self.lineupGap),
                         y: bottom - side / 2 - Double(rows - 1 - row) * (side + Self.lineupGap), lean: 0)
    }
}
