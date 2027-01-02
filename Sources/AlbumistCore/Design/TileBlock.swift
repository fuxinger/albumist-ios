/// The outline of a block of square photo tiles, as a grid with as many equal columns as fit lays them out: whole rows, then what is
/// left. The rounded corners belong to the photos, not to the empty rest of the row: a single hit of the search was round on its left
/// side only, and so was the last photo of an album (A229).
public struct TileBlock: Equatable, Sendable {
    public struct Part: Equatable, Sendable {
        public var width: Double
        public var top: Double
        public var bottom: Double
        public var roundsTop: Bool
        public var roundsBottomLeft: Bool
        public var roundsBottomRight: Bool
    }

    /// From top to bottom, one directly on the other: the whole rows, and the last one where it is not full.
    public var parts: [Part]

    /// - Parameters:
    ///   - count: how many tiles there are.
    ///   - width: of the grid; each column is at least `minimum` wide, with `spacing` between two.
    public init(count: Int, width: Double, minimum: Double, spacing: Double) {
        parts = []
        guard count > 0, width > 0, minimum > 0 else { return }
        let columns = max(1, Int((width + spacing) / (minimum + spacing)))
        let side = (width - spacing * Double(columns - 1)) / Double(columns)
        let rows = count / columns, rest = count % columns
        let whole = Double(rows) * (side + spacing) - spacing
        if rows > 0 {
            parts.append(Part(width: width, top: 0, bottom: whole, roundsTop: true, roundsBottomLeft: rest == 0, roundsBottomRight: true))
        }
        if rest > 0 {
            let top = rows > 0 ? whole : 0
            parts.append(Part(width: Double(rest) * (side + spacing) - spacing, top: top, bottom: Double(rows) * (side + spacing) + side,
                              roundsTop: rows == 0, roundsBottomLeft: true, roundsBottomRight: true))
        }
    }
}

/// Square photos from one edge of the screen to the other, as Fotos lays them: how many stand beside each other, and how large each of them is.
public struct PhotoColumns: Equatable, Sendable {
    public var count: Int
    public var side: Double
    /// Between two photos.
    public static let gap = 2.0

    /// - Parameter width: of the screen; three columns on every iPhone held upright, more on a wider one. nil: it is not known yet.
    public init?(across width: Double) {
        guard width > 0 else { return nil }
        count = max(3, Int((width / 150).rounded()))
        side = (width - Self.gap * Double(count - 1)) / Double(count)
    }
}
