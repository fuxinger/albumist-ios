#if ALBUMIST_OWNER
import Foundation
import Observation
import SwiftUI
import UIKit
import AlbumistCore

/// Opens every page of the app by itself, one after the other, and keeps how each one opened (`OwnerScreen`): on Fuchs' own iPhone, with
/// his own library. The pages lie in a window of their own over the app and cannot be touched, so nothing on them is ever tapped. It goes
/// on by itself; „Aufhören“ or leaving the app stops it, and the next time it goes on with the pages that are left.
///
/// A page opened here is none the user saw: the start page gets a stack that is not on the screen (`Navigator.showing`), so the film's offer
/// and the stamps wait for him, its stage still moves for him that day, and the passport opens where he left it.
@MainActor @Observable
final class OwnerScreens {
    static let shared = OwnerScreens()

    typealias Stop = OwnerScreen.Stop

    /// Every page there is now; nil until looked for.
    private(set) var plan: [Stop]?
    private(set) var kept: OwnerKept<OwnerScreen>
    /// Which page of how many is open, of this time.
    private(set) var place = (number: 0, count: 0)
    /// What the next page waits for.
    private(set) var wait: OwnerWait?
    private(set) var isOpen = false
    /// The page of the self-test is on the screen (`OwnerScreensSection`).
    @ObservationIgnored var isActive = true { didSet { if !isActive { timesLeft += 1 } } }
    /// How often the app was left: nothing runs meanwhile, so who measures sees only this once it is back.
    @ObservationIgnored private var timesLeft = 0

    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private let screen = ScreenHold()
    @ObservationIgnored private let defaults: UserDefaults
    private static let key = "ownerCheck.screens"

    /// What is left, or all of it again when nothing is: how long it takes, seconds.
    var secondsLeft: Double { kept.seconds(for: left.isEmpty ? plan?.count ?? 0 : left.count, usual: Self.usual, between: Self.between) }

    /// How many suggestions other than trips and how many albums are opened: they are all the same page.
    static let suggestions = 30, albums = 10
    /// One page before any was measured, and the pause after each, seconds.
    static let usual = 18.0, between = 0.5

    var left: [Stop] {
        let all = plan ?? [], left = Set(kept.left(of: all.map(\.id)))
        return all.filter { left.contains($0.id) }
    }

    init(defaults: UserDefaults = .standard, build: String = AppInfo.version) {
        self.defaults = defaults
        kept = OwnerKept(defaults.data(forKey: Self.key), build: build)
    }

    func look(_ model: AppModel) async {
        await model.travel.load(model, for: model.startTravelKey)
        await model.findJourneyAgain()
        plan = OwnerPages.all(model)
    }

    /// Opens the pages that are left, or all of them again. `done`: true when the last one was read, false when it was stopped before.
    func open(_ model: AppModel, again: Bool = false, done: @escaping @MainActor (_ isWhole: Bool) -> Void = { _ in }) {
        if again { change { $0 = .init(build: $0.build) } }
        if left.isEmpty { return done(true) }
        open(left, page: { OwnerPages.page($0, model) }, done: done)
    }

    func open(_ stops: [Stop], page: @escaping @MainActor (Stop) -> OwnerPage?, done: @escaping @MainActor (Bool) -> Void = { _ in }) {
        guard run == nil, !stops.isEmpty, let window = OwnerScreensWindow() else { return done(false) }
        (place, isOpen) = ((0, stops.count), true)
        window.covers(with: OwnerScreensBar(screens: self))
        screen.isOn = true
        run = Task {
            let seen = OwnerPages.Seen()
            OwnerMemoryWatch.shared.enters("pages")
            defer { OwnerMemoryWatch.shared.ends() }
            for stop in stops where !Task.isCancelled {
                place.number += 1
                await opens(stop, in: window, page: page)
                _ = OwnerMemoryWatch.shared.isShort()
                seen.forget()
            }
            window.close()
            screen.isOn = false
            let isDone = !Task.isCancelled
            (isOpen, wait, run) = (false, nil, nil)
            done(isDone)
        }
    }

    func stop() { run?.cancel() }

    // MARK: One page

    /// Until it was read, or this was stopped: a page the app was left on is opened again.
    private func opens(_ stop: Stop, in window: OwnerScreensWindow, page: (Stop) -> OwnerPage?) async {
        while !Task.isCancelled {
            await isReady()
            guard !Task.isCancelled else { return }
            let opened = Date(), begun = ContinuousClock.now
            guard let page = page(stop) else { return }
            let measured = await OwnerScreenProbe(window) { [weak self, timesLeft] in self?.isActive == true && self?.timesLeft == timesLeft }.measure(page)
            window.empties()
            guard !Task.isCancelled else { return }
            guard let (opening, readings) = measured else { continue }
            let seconds = (begun.duration(to: .now) / .milliseconds(100)).rounded() / 10
            change { $0.keep(OwnerScreen(stop: stop, opened: opened, build: $0.build, seconds: seconds, opening: opening, readings: readings)) }
            try? await Task.sleep(for: .seconds(Self.between))
            return
        }
    }

    private func isReady() async {
        while !Task.isCancelled {
            let now = OwnerWait(OwnerFilms.iphone(isActive: isActive))
            if wait != now { wait = now }
            if now == nil { return }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    private func change(_ step: (inout OwnerKept<OwnerScreen>) -> Void) {
        step(&kept)
        defaults.set(try? JSONEncoder().encode(kept), forKey: Self.key)
    }
}
#endif
