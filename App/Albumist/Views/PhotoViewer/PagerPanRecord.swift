#if DEBUG
import UIKit

/// For a UI run's record only (Z179): what the pages' own scroll view did with a swipe. Flow test1b's quick flick left
/// the photo on screen twice (PR #102, job 148030138477, 9.12.2026; PR #120, job 150786918969, 12.12.2026): the app
/// marked the pull down asked to begin and declining (the way was sideways), then nothing, no page change. Whether the
/// pages' pan began at all, how it ended (way and speed) and where the pages came to rest was not recorded, so a pager
/// that did not follow could not be told from one that followed too little, or from pages that turned without the
/// position following. Marked at each touch on a photo: the touch down and how late the app got it, the pages' pan
/// beginning and ending (way, speed, offset, ms since the touch), and where the pages rest 1 s after the end
/// ("viewer gesture …"; the test prints them for a swipe without effect and for its first flick, `explainSwipe`).
/// DEBUG builds of UI runs only (`ProgressLineLog.isOn`); nothing changes how the pages behave.
@MainActor
final class PagerPanRecord: NSObject {
    /// One record per scroll view of pages watched; a record whose view is gone is dropped at the next touch.
    private static var records: [PagerPanRecord] = []
    /// When the last touch on a photo came down (`UITouch.timestamp`, the system's uptime).
    private static var touchedAt: TimeInterval?

    private weak var pages: UIScrollView?

    private init(pages: UIScrollView) {
        self.pages = pages
    }

    /// A touch came down on a photo (`PullDownRecognizer.touchesBegan`): marks it and watches the pages above it.
    static func touched(_ touch: UITouch) {
        guard ProgressLineLog.isOn else { return }
        touchedAt = touch.timestamp
        let at = touch.location(in: nil)
        ProgressLineLog.mark("viewer gesture touch down at \(Int(at.x)),\(Int(at.y)), \(msSince(touch.timestamp)) ms late")
        watch(above: touch.view)
    }

    private static func watch(above view: UIView?) {
        guard let pages = pager(above: view) else {
            ProgressLineLog.mark("viewer gesture pages: no scroll view of pages above the photo")
            return
        }
        records.removeAll { $0.pages == nil }
        guard !records.contains(where: { $0.pages === pages }) else { return }
        let record = PagerPanRecord(pages: pages)
        records.append(record)
        pages.panGestureRecognizer.addTarget(record, action: #selector(panned(_:)))
    }

    /// The nearest scroll view above `view` that pages (SwiftUI's page-style `TabView`), else the nearest one that
    /// scrolls sideways.
    private static func pager(above view: UIView?) -> UIScrollView? {
        var sideways: UIScrollView?
        var next = view
        while let candidate = next {
            if let scroll = candidate as? UIScrollView {
                if scroll.isPagingEnabled { return scroll }
                if sideways == nil, scroll.contentSize.width > scroll.bounds.width * 1.5 { sideways = scroll }
            }
            next = candidate.superview
        }
        return sideways
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard ProgressLineLog.isOn, pan.state != .changed, let pages else { return }
        let moved = pan.translation(in: pages)
        let speed = pan.velocity(in: pages)
        let since = Self.touchedAt.map { ", \(Self.msSince($0)) ms after the touch" } ?? ""
        ProgressLineLog.mark("viewer gesture pages pan \(pan.state.recordName) at \(Int(moved.x)),\(Int(moved.y)), "
                             + "speed \(Int(speed.x)),\(Int(speed.y)), \(Self.place(of: pages))\(since)")
        guard pan.state == .ended || pan.state == .cancelled || pan.state == .failed else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard ProgressLineLog.isOn, let pages = self?.pages else { return }
            ProgressLineLog.mark("viewer gesture pages rest \(PagerPanRecord.place(of: pages))")
        }
    }

    /// "offset 786 of width 393 = page 2.00", with ", decelerating" or ", tracking" while it moves.
    private static func place(of pages: UIScrollView) -> String {
        let width = pages.bounds.width
        let page = width > 0 ? pages.contentOffset.x / width : 0
        return "offset \(Int(pages.contentOffset.x)) of width \(Int(width)) = page \(String(format: "%.2f", page))"
            + (pages.isDecelerating ? ", decelerating" : "") + (pages.isTracking ? ", tracking" : "")
    }

    /// Milliseconds from `uptime` (the system's uptime, as touches carry it) until now.
    private static func msSince(_ uptime: TimeInterval) -> Int {
        Int(((ProcessInfo.processInfo.systemUptime - uptime) * 1000).rounded())
    }
}
#endif
