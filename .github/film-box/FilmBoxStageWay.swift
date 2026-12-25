import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The way from the start page's photo into the film and back as the app plays it (A204): the film's own screen (`TripFlightView`), its album
/// and `TravelBookStage` over a page with the start page's photo, words and sheet. The recording is read picture by picture afterwards
/// (`Einzelbilder.swift`, `stage_frames.py`): the page has to lie there whole at the end, and nothing of the film may show itself once more.
/// The numbers in the strip are explained there.
@MainActor
enum FilmBoxStageWay {
    static func run(cut: CGImage, size: TravelBookCover.Stage, scale: Double, window: UIWindow) async throws {
        guard let scene = window.windowScene else { throw FilmBoxMissing(line: #line) }
        // Over the film's screen, which comes over everything in the page's own window.
        let above = UIWindow(windowScene: scene), clock = FilmBoxClock()
        above.windowLevel = window.windowLevel + 1
        above.rootViewController = UIViewController()
        above.rootViewController?.view.backgroundColor = .clear
        (above.isUserInteractionEnabled, above.isHidden) = (false, false)
        above.addSubview(clock.strip)
        let page = FilmBoxPage.Model(photo: UIImage(cgImage: cut, scale: scale, orientation: .up), size: size)
        window.rootViewController = UIHostingController(rootView: FilmBoxPage(model: page))
        let box = Box(cut: cut, size: size, page: page, clock: clock)
        // ✕ while the cover is still shut: in the middle of the way up, and just before it opens.
        try await box.way("early", from: -95) { try await reached(0.95, $0) }
        try await box.way("late", from: -85) { try await reached(1.9, $0) }
        // ... with the album open, and „Fertig“ under the closing titles.
        try await box.way("open", from: -75) { try await reached(3.6, $0) }
        FilmPlayer.proofSpeed = 2
        try await box.way("grown", from: -65) { [weak page] _ in
            for _ in 0..<1_800 where page?.isFinished == false { try await Task.sleep(for: .milliseconds(100)) }
            if page?.isFinished != true { FilmBoxChecks.failures.append("stage grown: the film did not end") }
            try await Task.sleep(for: .seconds(4))
        }
        FilmPlayer.proofSpeed = 1
        above.isHidden = true
    }

    /// Until the album is so far on its way, in the draft's seconds: by its own clock, for the simulator leaves pictures out.
    private static func reached(_ seconds: Double, _ book: TravelBookPlayer) async throws {
        for _ in 0..<3_000 where (book.clock.score.way(book.clock.time) ?? 0) < seconds && !book.isOver { try await Task.sleep(for: .milliseconds(5)) }
    }

    @MainActor
    private struct Box {
        let cut: CGImage
        let size: TravelBookCover.Stage
        let page: FilmBoxPage.Model
        let clock: FilmBoxClock

        func way(_ name: String, from start: Double, until: (TravelBookPlayer) async throws -> Void) async throws {
            TravelBookSeen.forget()
            var asked = FilmProofTests.album()
            asked.cover = cut
            let book = TravelBookPlayer(asked, version: .long, stage: size)
            page.slot.take(book.canvas)
            await book.prepare()
            // The recording has a picture only where something changes: the strip runs on the page at rest, too.
            clock.run(from: start + 0.1, upTo: start + 0.9)
            try await Task.sleep(for: .seconds(0.7))
            var request = FilmRequest(title: FilmProofTests.title, when: FilmProofTests.when, facts: FilmProofTests.facts, stops: FilmProofTests.stops,
                                      home: nil, captions: FilmProofTests.captions, given: FilmProofTests.photoNames.map { FilmProofTests.photo(named: $0) },
                                      days: FilmProofTests.days)
            request.edition = .journey
            request.opening = .signature
            request.ending = .lightRun
            request.lineupPhotos = true
            request.book = TravelBookSource(given: asked)
            let photo = FilmProofTests.album().trip.photos.first ?? AssetID("san-quirico-zypressen")
            let stage = TravelBookStage(photo: photo, cover: cut, size: size, slot: page.slot, book: book, tapped: CACurrentMediaTime(),
                                        measurement: TravelStageMeasurement())
            request.stage = stage
            page.isFinished = false
            clock.run(from: start + 1, upTo: start + 4.9)
            page.show(request, stage)
            try await until(book)
            guard let close = stage.closeForTesting else {
                FilmBoxChecks.failures.append("stage \(name): the film's screen did not come")
                return
            }
            clock.run(from: start + 5, upTo: start + 9.9)
            close()
            for _ in 0..<300 where page.film != nil { try await Task.sleep(for: .milliseconds(10)) }
            FilmProofTests.mark("FILM_STAGE back \(name) \(stage.measurement.line)")
            let wanted = ["early": "turned", "late": "turned", "open": "faded", "grown": "grew"][name]
            if page.film != nil || stage.measurement.back != wanted {
                let found = "\(page.film == nil ? "gone" : "still there"), \(stage.measurement.back ?? "no way")"
                FilmBoxChecks.failures.append("stage \(name): \(found) instead of \(wanted ?? "-")")
            }
            try await Task.sleep(for: .seconds(1.2))
            clock.stand(at: 0)
        }
    }
}

/// The strip's number: it stands, or runs with the screen's own pictures.
@MainActor
final class FilmBoxClock: NSObject {
    let strip = FilmClockStrip()
    private var link: CADisplayLink?
    private var began = 0.0, first = 0.0, most = 0.0

    func stand(at number: Double) {
        link?.invalidate()
        link = nil
        strip.show(number)
    }

    func run(from first: Double, upTo most: Double) {
        (self.first, self.most, began) = (first, most, CACurrentMediaTime())
        strip.show(first)
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() { strip.show(min(first + CACurrentMediaTime() - began, most)) }
}

/// The start page as far as the way needs it: photo, album, growing photo, words, sheet.
struct FilmBoxPage: View {
    @MainActor @Observable
    final class Model {
        let photo: UIImage
        let size: TravelBookCover.Stage
        @ObservationIgnored let slot = TravelBookCanvasHost()
        var film: FilmRequest?
        var stage: TravelBookStage?
        var isFinished = false

        init(photo: UIImage, size: TravelBookCover.Stage) { (self.photo, self.size) = (photo, size) }

        func show(_ film: FilmRequest?, _ stage: TravelBookStage?) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { (self.film, self.stage) = (film, stage) }
        }
    }

    @Bindable var model: Model

    var body: some View {
        let top = model.size.photoHeight - 32
        ZStack(alignment: .topLeading) {
            Color(uiColor: .systemGroupedBackground)
            Image(uiImage: model.photo)
                .resizable()
                .frame(width: model.size.width, height: model.size.photoHeight)
            TravelBookSlotView(host: model.slot)
            TravelBookGrowingView(stage: model.stage)
            Text(verbatim: "Toskana")
                .font(.system(size: 60, weight: .bold))
                .foregroundStyle(.white)
                .offset(x: 24, y: top - 90)
                .opacity(model.stage?.words ?? 1)
            RoundedRectangle(cornerRadius: 32)
                .fill(Color(uiColor: .systemGroupedBackground))
                .frame(width: model.size.width, height: model.size.height - top + 60)
                .offset(y: top + (model.size.height + 40 - top) * (model.stage?.sheet ?? 0))
        }
        .ignoresSafeArea()
        .fullScreenCover(item: $model.film) { request in
            TripFlightView(request: request, onClose: { model.show(nil, nil) }, onAgain: {}, log: { line in
                FilmProofTests.mark(line)
                if line.hasPrefix("FILM_REPORT") { model.isFinished = true }
            })
            // A window of its own has no scene phase from SwiftUI, and the film pauses without one.
            .environment(\.scenePhase, .active)
            .presentationBackground(.clear)
        }
    }
}
