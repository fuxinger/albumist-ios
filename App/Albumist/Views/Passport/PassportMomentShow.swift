import SwiftUI
import UIKit
import AlbumistMap

/// What happens in a moment of the passport, one step after the other (draft 2, kept in draft 3, E30-109): the closed book comes up,
/// opens, comes near; the stamps fall, or the new country's page is printed and stamped; then the words, and the book closes and
/// flies to its tile. `PassportMomentView` draws each state.
///
/// A tap anywhere jumps to the words; with "Reduce Motion" every step fades instead of moving; with VoiceOver the words stand there
/// from the start and wait for a tap.
@MainActor
@Observable
final class PassportMomentShow: Identifiable {
    enum Place: Equatable { case below, closed, open, near, tile }
    enum Answer { case film, done }

    let moment: PassportMoment
    let passport: Passport
    /// The country of "Neues Land!".
    let country: Passport.Country?
    let stamped: [Passport.Country]

    private(set) var place = Place.below
    /// 0: closed; −180: open, left of the spine.
    private(set) var cover = 0.0
    private(set) var printing: PassportPrinting
    /// The stage behind the book, and the country whose photo lies on it.
    private(set) var isDark = false
    private(set) var stage: String?
    /// The country whose stamp has just come down.
    private(set) var line: Passport.Country?
    private(set) var hasWords = false
    private(set) var hasButtons = false
    private(set) var canSkip = false
    /// 0 while the book changes its place unseen ("Reduce Motion"), and once it has landed.
    private(set) var bookOpacity = 0.0
    /// Goes up with every stamp that hits the paper: felt, not heard.
    private(set) var impacts = 0

    @ObservationIgnored private var skipped: Bool
    @ObservationIgnored private var sleep: Task<Void, Never>?
    @ObservationIgnored private let answers = AsyncStream<Answer>.makeStream()
    @ObservationIgnored private let fades: Bool
    @ObservationIgnored private let speaks: Bool

    init(_ moment: PassportMoment, passport: Passport, fades: Bool, speaks: Bool) {
        (self.moment, self.passport, self.fades, self.speaks) = (moment, passport, fades, speaks)
        skipped = speaks
        switch moment {
        case .firstStamps:
            (country, stamped) = (nil, passport.stampedAtFirst)
            printing = PassportPrinting(count: passport.countries.count - stamped.count, page: stamped)
        case .newCountry(let code):
            country = passport.country(code)
            stamped = country.map { [$0] } ?? []
            printing = PassportPrinting(count: passport.countries.count - 1, engraved: 0, words: 0)
        }
        stage = stamped.first?.code
    }

    #if DEBUG
    /// AlbumistTests only: it stands still where the stamps fall (`words`: at its last words), for a picture.
    func standForTesting(words: Bool) {
        (stands, isDark, bookOpacity, cover) = (true, true, 1, -180)
        place = words && country == nil ? .open : .near
        (printing.engraved, printing.words, printing.count) = (1, 1, passport.countries.count)
        for country in stamped { printing.stamps[country.code] = .dry }
        (hasWords, hasButtons, canSkip) = (words, words && (country != nil || speaks), !words)
        if !words { line = stamped.last }
        stage = stamped.last?.code
    }
    @ObservationIgnored private var stands = false
    #endif

    /// Runs to the end; what the user chose. nil: it was taken from the screen before.
    func run() async -> Answer? {
        #if DEBUG
        if stands { return nil }
        #endif
        withAnimation(.easeInOut(duration: 0.8)) { isDark = true }
        await move(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.7)) { [self] in (place, bookOpacity) = (.closed, 1) }
        if !skipped { showSkip() }
        await wait(850)
        await move(Self.turning) { [self] in (place, cover) = (.open, -180) }
        await wait(1000)
        await move(.timingCurve(0.45, 0, 0.2, 1, duration: 0.8)) { [self] in place = .near }
        await wait(820)
        let answer = country == nil ? await stampAll() : await printAndStamp()
        guard let answer, !Task.isCancelled else { return nil }
        return answer
    }

    /// The user does not want to wait: everything still to come is there at once.
    func skip() {
        guard !skipped else { return }
        skipped = true
        withAnimation(.easeOut(duration: 0.2)) { canSkip = false }
        sleep?.cancel()
    }

    func answer(_ answer: Answer) { answers.continuation.yield(answer) }

    // MARK: The two moments

    private func stampAll() async -> Answer? {
        var gap = 560.0
        for (index, country) in stamped.enumerated() {
            if skipped { break }
            withAnimation(.easeInOut(duration: 0.55)) { stage = country.code }
            withAnimation(.easeOut(duration: 0.2)) { line = country }
            await land(country, count: passport.countries.count - stamped.count + index + 1, falling: 0.18)
            await wait(gap)
            gap = max(150, gap * 0.78)
        }
        withAnimation(.easeOut(duration: 0.25)) {
            for country in stamped { printing.stamps[country.code] = .dry }
            printing.count = passport.countries.count
            stage = stamped.last?.code
        }
        await wait(500)
        withAnimation(.easeOut(duration: 0.3)) { line = nil }
        await move(.timingCurve(0.45, 0, 0.2, 1, duration: 0.8)) { [self] in place = .open }
        await wait(700)
        withAnimation(.easeOut(duration: 0.45)) { (hasWords, hasButtons, canSkip) = (true, speaks, false) }
        guard !speaks else { return await answered() }
        // Also after a tap that skipped the rest: the words are why it was shown.
        await pause(skipped ? 1500 : 2200)
        return .done
    }

    private func printAndStamp() async -> Answer? {
        guard let country else { return nil }
        if skipped || fades {
            withAnimation(.easeOut(duration: 0.4)) { printing.engraved = 1 }
        } else {
            withAnimation(.linear(duration: 1.5)) { printing.engraved = 1 }
            await wait(1500)
        }
        withAnimation(.easeOut(duration: 0.5)) { printing.words = 1 }
        await wait(450)
        await land(country, count: passport.countries.count, falling: 0.44)
        await wait(440)
        withAnimation(.easeOut(duration: 0.45)) { (hasWords, hasButtons, canSkip) = (true, true, false) }
        return await answered()
    }

    /// A stamp comes down, hits the paper and springs back.
    private func land(_ country: Passport.Country, count: Int, falling: Double) async {
        if skipped || fades {
            withAnimation(.easeOut(duration: 0.25)) { (printing.stamps[country.code], printing.count) = (.dry, count) }
            impacts += 1
            return
        }
        withAnimation(.timingCurve(0.55, 0, 0.8, 0.45, duration: falling)) { printing.stamps[country.code] = .pressed }
        await wait(falling * 1000)
        impacts += 1
        withAnimation(.spring(duration: 0.22, bounce: 0.3)) { (printing.stamps[country.code], printing.count) = (.dry, count) }
    }

    private func answered() async -> Answer? {
        for await answer in answers.stream { return answer }
        return nil
    }

    // MARK: The way to the tile

    /// The words go, the book closes and lands on its tile; without a tile on screen it fades.
    func close(ontoTile: Bool) async {
        withAnimation(.easeOut(duration: 0.3)) { (hasWords, hasButtons, line, canSkip) = (false, false, nil, false) }
        guard ontoTile, !fades else {
            withAnimation(.easeInOut(duration: 0.4)) { (isDark, bookOpacity) = (false, 0) }
            return await pause(400)
        }
        withAnimation(Self.turning) { (place, cover) = (.closed, 0) }
        await pause(700)
        withAnimation(.easeInOut(duration: 0.7)) { isDark = false }
        await pause(200)
        withAnimation(.timingCurve(0.5, 0, 0.15, 1, duration: 0.75)) { place = .tile }
        await pause(750)
    }

    // MARK: Time

    private static let turning = Animation.timingCurve(0.45, 0, 0.2, 1, duration: 0.95)

    private func showSkip() {
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard let self, !skipped, !hasWords else { return }
            withAnimation(.easeOut(duration: 0.4)) { self.canSkip = true }
        }
    }

    /// The book moves; with "Reduce Motion" it fades out and stands there anew.
    private func move(_ animation: Animation, _ change: @escaping () -> Void) async {
        guard fades else { return withAnimation(animation, change) }
        let wasThere = bookOpacity
        if wasThere > 0 {
            withAnimation(.easeOut(duration: 0.2)) { bookOpacity = 0 }
            await wait(200)
        }
        change()
        bookOpacity = 0
        withAnimation(.easeIn(duration: 0.25)) { bookOpacity = 1 }
    }

    /// Ends at once when the user skips.
    private func wait(_ milliseconds: Double) async {
        guard !skipped, !Task.isCancelled else { return }
        await rest(milliseconds)
    }

    private func pause(_ milliseconds: Double) async {
        guard !Task.isCancelled else { return }
        await rest(milliseconds)
    }

    private func rest(_ milliseconds: Double) async {
        let sleep = Task { _ = try? await Task.sleep(for: .milliseconds(milliseconds)) }
        self.sleep = sleep
        await withTaskCancellationHandler { await sleep.value } onCancel: { sleep.cancel() }
    }
}
