#if ALBUMIST_OWNER
import SwiftUI

/// Hears from the title photos of the page the self-test has open (`CoverPhoto`) what became of each.
@MainActor
final class OwnerCoverWatch {
    static var current: OwnerCoverWatch?

    private(set) var covers = OwnerScreen.Covers()
    /// Those that still ask.
    private(set) var open = 0

    func asks() -> OwnerCoverWord {
        covers.asked += 1
        open += 1
        return OwnerCoverWord(self)
    }

    fileprivate func ended(_ outcome: CoverOutcome?, isCancelled: Bool, after asked: ContinuousClock.Instant) {
        open -= 1
        switch outcome {
        // Scrolled away or made anew: it says nothing, and the next one asks again.
        case nil where isCancelled: covers.asked -= 1
        case nil: covers.silent += 1
        case .sharp: covers.sharp += 1
        case .noSharpPhoto: covers.noneSharp += 1
        }
        if outcome != nil { covers.slowest = max(covers.slowest ?? 0, Int(asked.duration(to: .now) / .milliseconds(1))) }
    }
}

/// One title photo that asks; it says once how it ended.
@MainActor
final class OwnerCoverWord {
    private let watch: OwnerCoverWatch, asked = ContinuousClock.now
    private var isOver = false

    fileprivate init(_ watch: OwnerCoverWatch) { self.watch = watch }

    /// `outcome`: nil, Photos never answered, or the photo is not needed any more.
    func ends(_ outcome: CoverOutcome?) {
        guard !isOver else { return }
        isOver = true
        watch.ended(outcome, isCancelled: Task.isCancelled, after: asked)
    }
}

/// Counts the texts of a page and those that end in "…", each shape once. SwiftUI may draw a text off the main thread.
///
/// A text that ends in "…" only counts once it does so in two looks at the same screen, with the page moved on in between
/// (`OwnerScreenProbe.looks`): a list lays out what comes below the screen before anyone sees it, in the room it guesses, and gives it its
/// own once it is there (Mac proofs of 28.12.2026: on a trip's page the title of a day that was not on the screen yet, "Sonntag, 3. A…").
/// The page moves on by one screen, so a text farther down that gets its room only once it is seen would be told; the app has none.
final class OwnerTextWatch: Sendable {
    private struct Seen {
        var screen = 1
        var whole = Set<OwnerScreen.Cut>()
        var cut = Set<OwnerScreen.Cut>()
        /// Those of this look, and those of the first one while the second runs.
        var now = Set<OwnerScreen.Cut>()
        var first = Set<OwnerScreen.Cut>()
        var cuts: [OwnerScreen.Cut] = []
    }

    private let seen = LockedBox(Seen())

    /// Which screen of the page is on, from 1.
    var screen: Int {
        get { seen.value.screen }
        set { seen.update { $0.screen = newValue } }
    }
    var count: Int { seen.value.whole.count + seen.value.cut.count }
    var cuts: [OwnerScreen.Cut] { seen.value.cuts }

    /// The first look at this screen is over; false: nothing on it is cut, one look is enough.
    func looksAgain() -> Bool {
        var isCut = false
        seen.update { seen in
            isCut = !seen.now.isEmpty
            (seen.first, seen.now) = (seen.now, [])
        }
        return isCut
    }

    /// The second look is over: what was cut in both counts. Whether there is any.
    func counts() -> Bool {
        var isCut = false
        seen.update { seen in
            let both = seen.first.intersection(seen.now)
            isCut = !both.isEmpty
            (seen.first, seen.now) = ([], [])
            seen.cut.formUnion(both)
            seen.cuts += both.sorted { ($0.lines, $0.letters, $0.width) < ($1.lines, $1.letters, $1.width) }.map { shape in
                var shape = shape
                shape.screen = seen.screen
                return shape
            }
        }
        return isCut
    }

    func saw(_ text: Text.Layout) {
        guard let first = text.first else { return }
        let letters = text.reduce(0) { $0 + $1.reduce(0) { $0 + $1.characterIndices.count } }
        let width = text.map(\.typographicBounds.width).max() ?? 0, line = first.typographicBounds
        let height = line.ascent + line.descent, isCut = text.isTruncated
        seen.update { seen in
            let shape = OwnerScreen.Cut(lines: text.count, letters: letters, width: Int(width.rounded()), lineHeight: Int(height.rounded()), screen: 0)
            // One text is drawn many times: it counts where it was seen first.
            if !isCut { seen.whole.insert(shape) } else if !seen.cut.contains(shape) { seen.now.insert(shape) }
        }
    }
}

/// Whether the texts are read now: a page that is being laid out draws a text as "…" for a moment, so only one that lies still is read.
@MainActor @Observable
final class OwnerReadingTime {
    var isNow = false
}

/// A page whose texts tell their shape. When the time to read comes, all of them are drawn again.
struct OwnerReadPage: View {
    let page: AnyView
    let watch: OwnerTextWatch
    let time: OwnerReadingTime

    var body: some View { page.textRenderer(OwnerTextReader(watch: watch, isNow: time.isNow)) }
}

/// Around a title of the app's own in the bar, instead of the page's reader: it draws and tells nothing. One line there by design, as every
/// title of a bar, so a "…" is no fault (Mac proof of 28.12.2026: each trip page told of two cut texts, the title that waits unseen in the bar
/// until the page is scrolled).
struct OwnerBarTitle: TextRenderer {
    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout { context.draw(line) }
    }
}

/// Draws a text as SwiftUI does and tells its shape.
private struct OwnerTextReader: TextRenderer {
    let watch: OwnerTextWatch
    let isNow: Bool

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        if isNow { watch.saw(layout) }
        for line in layout { context.draw(line) }
    }
}
#endif
