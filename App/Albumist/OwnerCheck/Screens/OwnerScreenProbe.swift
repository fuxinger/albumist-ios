#if ALBUMIST_OWNER
import QuartzCore
import SwiftUI
import UIKit

/// Measures one page: opens it as the user does and scrolls it, then opens it twice more to read it from top to bottom.
@MainActor
struct OwnerScreenProbe {
    typealias Measured = (opening: OwnerScreen.Opening, readings: [OwnerScreen.Reading])

    private let window: OwnerScreensWindow
    private let isActive: @MainActor () -> Bool
    private let longest: (empty: Double, loading: Double)
    /// A cut text was read just now, and still lies there: for the proof on a Mac, which keeps a picture of the made-up page.
    var onCut: (@MainActor (_ look: OwnerScreen.Look, _ screen: Int, _ stays: Bool) -> Void)?

    /// `longest`: the tests' own, which plant a page that stays empty and one that never stops loading.
    init(_ window: OwnerScreensWindow, longest: (empty: Double, loading: Double) = (OwnerScreen.longestEmpty, OwnerScreen.longestLoading),
         isActive: @escaping @MainActor () -> Bool) {
        (self.window, self.longest, self.isActive) = (window, longest, isActive)
    }

    /// How fast and how long it scrolls, and how many screens of a page are read.
    private static let screensASecond = 2.0, scrollsFor = 4.0, screensRead = 40
    /// A time journey is over after this, seconds.
    private static let longestPlay = 150.0

    /// nil: the app was left meanwhile, or the task was cancelled.
    func measure(_ page: OwnerPage) async -> Measured? {
        if let plays = page.plays { return await played(plays()).map { ($0, []) } }
        guard let opening = await opened(page) else { return nil }
        var readings: [OwnerScreen.Reading] = []
        for look in OwnerScreen.Look.allCases {
            guard let reading = await read(page, as: look) else { return nil }
            readings.append(reading)
        }
        return (opening, readings)
    }

    private var goesOn: Bool { !Task.isCancelled && isActive() }

    // MARK: As the user opens it

    private func opened(_ page: OwnerPage) async -> OwnerScreen.Opening? {
        let covers = OwnerCoverWatch(), clock = OwnerFrameClock()
        OwnerCoverWatch.current = covers
        defer { OwnerCoverWatch.current = nil }
        clock.starts()
        window.shows(page.view(), largest: false)
        guard let (shown, ready) = await isThere(covers, clock) else { return nil }
        let stood = await clock.ends()
        var opening = OwnerScreen.Opening(shown: shown, ready: ready, stand: stood.longest, standAt: stood.longestAt, covers: covers.covers, screens: 1)
        if let list = window.page.flatMap(OwnerPageLook.list) {
            opening.screens = OwnerPageLook.screens(list)
            clock.starts()
            await scrolls(list)
            opening.scroll = await clock.ends()
        }
        guard goesOn else { return nil }
        opening.memoryLeft = FilmMemory.left()
        return opening
    }

    /// Until something is there, and until nothing loads any more: milliseconds, nil where it did not come in time.
    private func isThere(_ covers: OwnerCoverWatch, _ clock: OwnerFrameClock) async -> (shown: Int?, ready: Int?)? {
        var shown: Int?, calm: Int?
        while goesOn {
            guard let page = window.page else { return nil }
            let now = clock.elapsed
            if shown == nil {
                if OwnerPageLook.hasContent(page) { shown = now } else if now > Int(longest.empty * 1_000) { return (nil, nil) }
            } else if covers.open > 0 || OwnerPageLook.isLoading(page) {
                calm = nil
                if now > Int(longest.loading * 1_000) { return (shown, nil) }
            } else if let calm {
                if now - calm >= 400, now >= 1_000 { return (shown, calm) }
            } else {
                calm = now
            }
            try? await Task.sleep(for: .milliseconds(shown == nil ? 16 : 100))
        }
        return nil
    }

    /// Down as far as four seconds go, and up again: a list makes its rows on the way as under a finger.
    private func scrolls(_ list: UIScrollView) async {
        let speed = list.bounds.height * Self.screensASecond
        for direction in [1.0, -1.0] {
            let from = list.contentOffset.y, begun = CACurrentMediaTime()
            while goesOn {
                let gone = CACurrentMediaTime() - begun, top = -list.adjustedContentInset.top
                let end = max(list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height, top)
                let y = min(max(from + direction * speed * gone, top), end)
                list.setContentOffset(CGPoint(x: list.contentOffset.x, y: y), animated: false)
                if gone >= Self.scrollsFor || y == (direction > 0 ? end : top) { break }
                await OwnerFrameClock.next()
            }
        }
    }

    // MARK: From top to bottom

    private func read(_ page: OwnerPage, as look: OwnerScreen.Look) async -> OwnerScreen.Reading? {
        let covers = OwnerCoverWatch(), texts = OwnerTextWatch(), time = OwnerReadingTime()
        OwnerCoverWatch.current = covers
        defer { OwnerCoverWatch.current = nil }
        window.shows(OwnerReadPage(page: page.view(), watch: texts, time: time), largest: look == .largest)
        guard await isThere(covers, OwnerFrameClock.still()) != nil else { return nil }
        var screens = 1, isWhole = true
        let list = window.page.flatMap(OwnerPageLook.list)
        await looks(look, texts, time, list, covers)
        if let list {
            while goesOn {
                guard Self.next(list) != nil else { break }
                guard screens < Self.screensRead else {
                    isWhole = false
                    break
                }
                screens += 1
                texts.screen = screens
                if let next = Self.next(list) { await shows(next, of: list, covers) }
                await looks(look, texts, time, list, covers)
            }
        }
        guard goesOn else { return nil }
        return .init(look: look, screens: screens, isWhole: isWhole, texts: texts.count, cuts: texts.cuts, covers: covers.covers)
    }

    /// A moment to draw, and up to three seconds for its title photos.
    /// Where the list's next screen begins; nil: it is at its end.
    private static func next(_ list: UIScrollView) -> CGPoint? {
        let top = -list.adjustedContentInset.top, end = max(list.contentSize.height + list.adjustedContentInset.bottom - list.bounds.height, top)
        guard list.contentOffset.y < end - 1 else { return nil }
        let step = max(list.bounds.height - list.adjustedContentInset.top - list.adjustedContentInset.bottom, 100) * 0.9
        return CGPoint(x: list.contentOffset.x, y: min(list.contentOffset.y + step, end))
    }

    private func shows(_ place: CGPoint, of list: UIScrollView, _ covers: OwnerCoverWatch) async {
        list.setContentOffset(place, animated: false)
        await loads(covers)
    }

    /// Reads the screen, and once more if something on it is cut: what lay below it comes onto the screen in between and gets its room
    /// (`OwnerTextWatch`).
    private func looks(_ look: OwnerScreen.Look, _ texts: OwnerTextWatch, _ time: OwnerReadingTime, _ list: UIScrollView?,
                       _ covers: OwnerCoverWatch) async {
        await reads(time)
        guard texts.looksAgain() else { return }
        if let list, let next = Self.next(list) {
            let here = list.contentOffset
            await shows(next, of: list, covers)
            await shows(here, of: list, covers)
        }
        await reads(time)
        onCut?(look, texts.screen, texts.counts())
    }

    private func loads(_ covers: OwnerCoverWatch) async {
        for round in 0..<12 where goesOn && (round == 0 || covers.open > 0) { try? await Task.sleep(for: .milliseconds(250)) }
    }

    /// What lies there now is drawn once more and read.
    private func reads(_ time: OwnerReadingTime) async {
        time.isNow = true
        try? await Task.sleep(for: .milliseconds(150))
        time.isNow = false
        await OwnerFrameClock.next()
    }

    // MARK: One that plays

    private func played(_ page: (view: AnyView, isOver: @MainActor () -> Bool)) async -> OwnerScreen.Opening? {
        let clock = OwnerFrameClock()
        clock.starts()
        window.shows(page.view, largest: false)
        guard let (shown, _) = await isThere(OwnerCoverWatch(), clock) else { return nil }
        while goesOn, !page.isOver(), clock.elapsed < Int(Self.longestPlay * 1_000) { try? await Task.sleep(for: .milliseconds(100)) }
        let ended = page.isOver() ? clock.elapsed : nil, all = await clock.ends()
        guard goesOn else { return nil }
        // Its pictures are the film's: what stood while it opened counts there too.
        return .init(shown: shown, ready: ended, stand: 0, standAt: 0, scroll: all, screens: 1, memoryLeft: FilmMemory.left())
    }
}

/// The screen's own beat while a page opens or scrolls.
@MainActor
final class OwnerFrameClock: NSObject {
    private var link: CADisplayLink?
    private var ticks: [OwnerFrames.Tick] = []
    private var begun = CACurrentMediaTime()

    /// One that only tells the time.
    static func still() -> OwnerFrameClock { OwnerFrameClock() }

    var elapsed: Int { Int((CACurrentMediaTime() - begun) * 1_000) }

    /// From now on: a page that holds the app before the first picture counts from here.
    func starts() {
        link?.invalidate()
        begun = CACurrentMediaTime()
        ticks = [.init(at: begun, due: begun + 1.0 / 60)]
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// With the next beat: how long the last picture stood shows only there.
    func ends() async -> OwnerFrames {
        await Self.next()
        link?.invalidate()
        link = nil
        return OwnerFrames(ticks)
    }

    @objc private func tick(_ link: CADisplayLink) { ticks.append(.init(at: link.timestamp, due: link.targetTimestamp)) }

    /// The next beat of the screen.
    static func next() async {
        await withCheckedContinuation { done in
            let beat = OwnerBeat { done.resume() }
            let link = CADisplayLink(target: beat, selector: #selector(OwnerBeat.tick(_:)))
            link.add(to: .main, forMode: .common)
        }
    }
}

/// One beat, once.
@MainActor
private final class OwnerBeat: NSObject {
    private var done: (@MainActor () -> Void)?

    init(_ done: @escaping @MainActor () -> Void) { self.done = done }

    @objc func tick(_ link: CADisplayLink) {
        link.invalidate()
        done?()
        done = nil
    }
}

/// What of a page is on the screen, read from its layers and views.
@MainActor
enum OwnerPageLook {
    /// Something is drawn below the bar: a text, a photo, a map.
    static func hasContent(_ page: UIView) -> Bool {
        let bar = first(UINavigationBar.self, in: page).map { $0.convert($0.bounds, to: page).maxY } ?? 0
        let seen = CGRect(x: 0, y: bar, width: page.bounds.width, height: page.bounds.height - bar)
        func isDrawn(_ layer: CALayer) -> Bool {
            guard !layer.isHidden, layer.opacity > 0.01 else { return false }
            if layer.contents != nil || layer is CAMetalLayer, layer.bounds.width >= 8, layer.bounds.height >= 8,
               layer.convert(layer.bounds, to: page.layer).intersects(seen) { return true }
            return layer.sublayers?.contains(where: isDrawn) == true
        }
        return isDrawn(page.layer)
    }

    static func isLoading(_ page: UIView) -> Bool {
        all(UIActivityIndicatorView.self, in: page).contains { $0.isAnimating && $0.convert($0.bounds, to: page).intersects(page.bounds) }
    }

    /// The view that scrolls the page up and down; nil: it all fits.
    static func list(_ page: UIView) -> UIScrollView? {
        all(UIScrollView.self, in: page)
            .filter { $0.bounds.height > page.bounds.height / 2 && screens($0) > 1.02 && !$0.isPagingEnabled }
            .max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }

    static func screens(_ list: UIScrollView) -> Double {
        let insets = list.adjustedContentInset, height = list.bounds.height - insets.top - insets.bottom
        return height > 1 ? (Double(list.contentSize.height / height) * 10).rounded() / 10 : 1
    }

    private static func first<T: UIView>(_ type: T.Type, in root: UIView) -> T? { all(type, in: root).first }

    /// Those that are not hidden, with all above them.
    private static func all<T: UIView>(_ type: T.Type, in root: UIView) -> [T] {
        guard !root.isHidden, root.alpha > 0.01 else { return [] }
        return ((root as? T).map { [$0] } ?? []) + root.subviews.flatMap { all(type, in: $0) }
    }
}
#endif
