/// The photos of "Deine ersten Alben" on the start page: one per album, in the albums' order.
public enum StarterCovers {
    /// Per album its cover candidates, best first (`PreviewPicker.coverCandidates`), without the photo an album before it
    /// shows: a trip and its country often have the same best photo, and the card shows no photo twice. An album whose every
    /// candidate shows already keeps its own, one without a candidate its calm placeholder: as many tiles as albums, or the
    /// photos would count wrong (rule P1-R3 of E30-92).
    public static func make(_ candidates: [[AssetID]]) -> [[AssetID]] {
        var shown: Set<AssetID> = []
        return candidates.map { own in
            let free = own.filter { !shown.contains($0) }
            let tile = free.isEmpty ? own : free
            if let first = tile.first { shown.insert(first) }
            return tile
        }
    }

    /// How many tiles stand in each row: up to four albums keep the mosaic with one large photo (nil); more stand in two
    /// even rows, the upper one with the odd one, at most five side by side.
    public static func rows(_ count: Int) -> [Int]? {
        guard count > 4 else { return nil }
        let shown = min(count, 10)
        return [(shown + 1) / 2, shown / 2]
    }
}
