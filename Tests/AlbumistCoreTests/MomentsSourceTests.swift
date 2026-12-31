import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The two moments of design wave 2 (Scheibe 3) as the App draws them: the stack of covers above
/// the result (draft E3) and the cover that flies into "Alben" after "Anlegen" on a card (draft
/// E6). What they decide is core and tested as such (`ResultCoverStackTests`,
/// `QuickCreateMomentTests`); the App does not build on Linux, so these tests read its code
/// (`AppSource`). On a Mac the UI tests see the result and the banner; the feel of both moments
/// is a device check.
@Suite("Moments in the App: the result's stack and the cover that flies")
struct MomentsSourceTests {
    static let review = "App/Albumist/Views/PlanReviewView.swift"
    static let show = "App/Albumist/Views/SortingShow.swift"
    static let stack = "App/Albumist/Views/Moments/ResultCoverMoment.swift"
    static let layer = "App/Albumist/Views/Moments/QuickCreateMomentLayer.swift"
    static let sources = "App/Albumist/Views/Moments/QuickCreateMomentSources.swift"
    static let model = "App/Albumist/Model/AppModel+Moments.swift"
    static let tabs = "App/Albumist/Views/RootView.swift"
    static let banner = "App/Albumist/Views/Frame/QuickCreateBar.swift"
    static let start = "App/Albumist/Views/Start/StartSections.swift"
    static let list = "App/Albumist/Views/ProposalViews.swift"
    static let overview = "App/Albumist/Views/OverviewView.swift"
    static let card = "App/Albumist/DesignSystem/PhotoCard.swift"
    static let cover = "App/Albumist/DesignSystem/CoverPhoto.swift"
    static let mark = "// Design W2 H6: moment source"
    static let trailMark = "// Design W2 H6: scroll trail"

    /// A file without comments, strings kept.
    static func code(_ path: String) throws -> String {
        AppSource.code(try AppSource.read(path), keepStrings: true)
    }

    static func body(_ path: [String], in file: String) throws -> String {
        try #require(AppSource.body(of: path, in: file), "\(path) is not there")
    }

    static func count(_ text: String, in code: String) -> Int {
        code.components(separatedBy: text).count - 1
    }

    // MARK: The big moment (draft E3)

    /// The covers lie above the count on the screen's ground (no card around the result), the
    /// count, "Fotos-App öffnen", "Alle Änderungen" and "Rückgängig machen" below them; the stack
    /// takes only the height they leave (review E of design wave 2, finding 8). It is worked out
    /// once per plan as the result shows and kept, never in the card's body (finding 7).
    @Test func theStackLiesAboveTheCount() throws {
        let file = try Self.code(Self.review)
        let card = try Self.body(["struct ResultCard"], in: file)
        let body = try Self.body(["struct ResultCard", "var body: some View"], in: file)
        let moment = try #require(body.range(of: "moment(headline"), "\(body)")
        let essentials = try #require(body.range(of: "essentials(receipt"), "\(body)")
        let more = try #require(body.range(of: "more(undoNote"), "\(body)")
        #expect(moment.lowerBound < essentials.lowerBound && essentials.lowerBound < more.lowerBound)
        #expect(!card.contains("Card {"), "the result still stands in a card")
        let stack = try Self.body(["struct ResultCard", "func moment("], in: file)
        #expect(stack.contains("ResultCoverMoment(plan: plan, sources: sources"), "\(stack)")
        #expect(stack.contains("room: stackRoom") && stack.contains("onSettled: onMoment"), "\(stack)")
        #expect(!card.contains("resultCoverStack("), "the card works the stack out in its body")
        let covers = try Self.code(Self.stack)
        let view = try Self.body(["struct ResultCoverMoment", "var body: some View"], in: covers)
        #expect(view.contains(".onChange(of: plan.id, initial: true) { make() }"), "\(view)")
        let make = try Self.body(["struct ResultCoverMoment", "func make()"], in: covers)
        for part in ["guard madeFor != plan.id else { return }", "model.resultCoverStack(for: plan, taken: sources)",
                     "ResultMomentLoader.kept(stack, held: held, plan: plan.id, scale: displayScale)", "madeFor = plan.id"] {
            #expect(make.contains(part), "\(part): \(make)")
        }
        let kept = try Self.body(["struct ResultCard", "func essentials("], in: file)
        #expect(kept.contains("ResultLead(headline: headline"), "\(kept)")
        #expect(kept.contains("photosButton"), "\(kept)")
        let photos = try Self.body(["struct ResultCard", "var photosButton: some View"], in: file)
        #expect(photos.contains("Button(\"Fotos-App öffnen\")") && photos.contains(".buttonStyle(PrimaryButtonStyle())"), "\(photos)")
        // Everything below the stack is measured and stays in view; the screen's height is the
        // scroll view's.
        #expect(body.contains(/belowHeight\s*=\s*\$0/), "\(body)")
        let below = try #require(body.range(of: "belowHeight"))
        #expect(body[..<below.lowerBound].contains("more(undoNote"), "\"Alle Änderungen\" and \"Rückgängig machen\" are not measured")
        let room = try Self.body(["struct ResultCard", "var stackRoom: CGFloat?"], in: file)
        #expect(room.contains("2 * screenPadding") && room.contains("belowHeight"), "\(room)")
        // Not measured yet is nil, until both the screen and everything below the stack are
        // measured: the fan is laid out at its smallest size meanwhile and can only grow (review
        // E2 of design wave 2, N7).
        #expect(room.contains("guard let room, let belowHeight else { return nil }"), "\(room)")
        #expect(card.contains("@State private var belowHeight: CGFloat?"), "the block below the stack counts as measured before it is")
        let screen = try Self.body(["struct ResultCard", "var screenHeight: some View"], in: file)
        #expect(screen.contains(/\.containerRelativeFrame\(\s*\.vertical\s*\)/), "\(screen)")
        // The screen hands the result the padding it puts around it, as it does to the show.
        let handed = try Self.body(["struct PlanReviewView", "func resultCard("], in: file)
        #expect(handed.contains("screenPadding: Self.contentPadding"), "\(handed)")
    }

    /// The stack is decorative: never tapped, hidden from VoiceOver (the count is the heading).
    /// With Reduce Motion the covers only fade in where they lie (and in the UI tests, whose
    /// picture of the result is taken a second after it shows). Fewer covers at the largest
    /// text, and the fan scales to the room it has.
    @Test func theStackIsDecorativeAndCalm() throws {
        let file = try Self.code(Self.stack)
        let fan = try Self.body(["struct ResultCoverMoment", "var fanArea: some View"], in: file)
        #expect(fan.contains(".allowsHitTesting(false)") && fan.contains(".accessibilityHidden(true)"), "\(fan)")
        let symbol = try Self.body(["struct ResultCoverMoment", "var symbolView: some View"], in: file)
        #expect(symbol.contains(".accessibilityHidden(true)"), "\(symbol)")
        let laid = try Self.body(["struct FannedCover", "var body: some View"], in: file)
        #expect(laid.contains("let rise: CGFloat = down || calm ? 0 : 1"), "\(laid)")
        #expect(laid.contains(".opacity(down ? 1 : 0)"), "\(laid)")
        let calm = try Self.body(["struct ResultCoverMoment", "var calm: Bool"], in: file)
        #expect(calm.contains("reduceMotion || UITestSupport.isRunning"), "\(calm)")
        let play = try Self.body(["struct ResultCoverMoment", "func play()"], in: file)
        let fades = try #require(AppSource.body(of: "if calm", in: play), "\(play)")
        #expect(fades.contains("withAnimation(.easeOut(duration: ResultCoverFan.fadeIn))") && !fades.contains("spring"), "\(fades)")
        // The core's times: the main cover lies within `ResultCoverFan.settleTime`.
        #expect(play.contains("ResultCoverFan.layingStep") && play.contains("ResultCoverFan.lastFall"), "\(play)")
        #expect(file.contains("down: position < laid, calm: calm)"))
        let limit = try Self.body(["struct ResultCoverMoment", "var limit: Int"], in: file)
        #expect(limit.contains("typeSize.isAccessibilitySize ? ResultCoverStack.limitAtLargestText : ResultCoverStack.limit"))
        let scale = try Self.body(["struct ResultCoverMoment", "func fanScale("], in: file)
        #expect(scale.contains("ResultCoverFan.scale(count:") && scale.contains("room"), "\(scale)")
        // An unmeasured room is the smallest scale (the core's), never the full size (review E2
        // of design wave 2, N7: the count jumped up as the fan shrank in the first frames).
        #expect(scale.contains("height: room.map { Double($0) }") && !scale.contains(".infinity"), "\(scale)")
        // No room held for covers that may come: the fan is as high as what it shows (finding 9).
        #expect(!file.contains("heldHeight") && !file.contains("expected"), "the stack still holds room while it loads")
        // No glow, no confetti: a white edge and a soft shadow.
        #expect(!file.contains("blur(") && !file.contains("confetti") && !file.contains(".glow"))
    }

    /// The covers come only from the device, through the cards' own loader (`CoverLoader`, which
    /// keeps only sharp ones), never from iCloud; the flying cover is the very image its card
    /// keeps. No second image loader. They load while the plan runs; the result takes them from
    /// the covers' store and never waits for Photos (review E of design wave 2, finding 1).
    @Test func theCoversComeOnlyFromTheDevice() throws {
        for path in [Self.stack, Self.layer, Self.sources] {
            let file = try Self.code(path)
            for loader in ["PHImageManager", "PHCachingImageManager", "requestImage", "isNetworkAccessAllowed", "ThumbnailRequest"] {
                #expect(!file.contains(loader), "\(path) asks Photos itself: \(loader)")
            }
        }
        let stack = try Self.code(Self.stack)
        // Side by side, as the core decides (review E2 of design wave 2, N3): a few cards at once
        // in the stack's order, a card Photos did not answer for comes back later, and the
        // loading stops once the stack is decided, cancelled or out of patience.
        let load = try Self.body(["enum ResultMomentLoader", "static func prefetch("], in: stack)
        for part in ["withTaskGroup(of: ResultCoverPrefetch.Arrival.self)", "ResultCoverPrefetch(cards: stack.cards.map(\\.id))",
                     "while let start = loading.next()", "loading.record(arrival)", "!loading.isDecided", "!Task.isCancelled",
                     "prefetchPatience", "group.cancelAll()", "CoverLoader.Request(ids: candidates[start.card] ?? [], pixels: pixels)",
                     "await ThumbnailCache.shared.lookUp("] {
            #expect(load.contains(part), "\(part): \(load)")
        }
        let fetch = try Self.body(["enum ResultMomentLoader", "static func fetch("], in: stack)
        for part in ["await CoverLoader.load(request)", "Task.isCancelled", "try? await Task.sleep(for: retryDelay)",
                     "held.keep(ResultMomentCover(", "ThumbnailCache.shared.cachedCover(for: $0, pixels: request.pixels)"] {
            #expect(fetch.contains(part), "\(part): \(fetch)")
        }
        // Kept as they arrive in the result's own state, not observed (nothing is drawn again).
        #expect(stack.contains("@MainActor\nfinal class ResultMomentCovers {"), "the kept covers are observed, or not a class")
        #expect(stack.contains("static func kept(_ stack: ResultCoverStack, held: ResultMomentCovers?, plan: AlbumistID, scale: CGFloat)"
                               + " -> [ResultMomentCover] {"),
                "the result's covers are not taken from what was kept at once")
        let fromStore = try Self.body(["enum ResultMomentLoader", "static func kept("], in: stack)
        #expect(fromStore.contains("stack.sharpPhotos(held: ahead)"), "\(fromStore)")
        #expect(fromStore.contains("ThumbnailCache.shared.cachedCover(for: $0, pixels: pixels)"), "\(fromStore)")
        #expect(!fromStore.contains("await"), "\(fromStore)")
        // The view itself never asks Photos: its only waits are the covers lying down.
        let view = try Self.body(["struct ResultCoverMoment"], in: stack)
        for asks in ["CoverLoader.load", "ResultMomentLoader.prefetch", "ResultMomentLoader.load"] {
            #expect(!view.contains(asks), "the result waits for Photos: \(asks)")
        }
        let waits = view.components(separatedBy: "await ").dropFirst().map { String($0.prefix(10)) }
        #expect(waits.allSatisfy { $0.hasPrefix("Task.sleep") || $0.hasPrefix("play()") }, "\(waits)")
        let sources = try Self.code(Self.sources)
        let kept = try Self.body(["final class QuickCreateMomentSources", "func keptCover("], in: sources)
        #expect(kept.contains("QuickCreateMoment.coverPixels(") && kept.contains("ThumbnailCache.shared.cachedCover("), "\(kept)")
        #expect(kept.contains("prefix(CoverLoader.attempts)"), "\(kept)")
        // The size the card asked for: `coverPixels` follows `CoverPhoto` and `PhotoCard`.
        let cover = try Self.code(Self.cover)
        let request = try Self.body(["struct CoverPhoto", "var request: CoverLoader.Request?"], in: cover)
        #expect(request.contains("width.rounded(.up)") && request.contains("(width / aspectRatio).rounded(.up)"), "\(request)")
        #expect(request.contains("displayScale"), "\(request)")
        let card = try Self.code(Self.card)
        let shown = try Self.body(["var shownAspectRatio: CGFloat"], in: card)
        #expect(shown.contains("typeSize.isAccessibilitySize ? max(aspectRatio, 3) : aspectRatio"), "\(shown)")
    }

    /// Personal content never shows: a sensitive suggestion's or a hidden preview's photo is
    /// neither on the stack nor flies. What the result knows of the suggestions is taken as the
    /// plan starts; a suggestion the analysis does not know is taken as personal, at the start as
    /// later (`ResultCoverStack.personalSources`, review E of design wave 2, finding 10).
    @Test func personalContentNeverShows() throws {
        let model = try Self.code(Self.model)
        let taken = try Self.body(["func resultCoverSources("], in: model)
        #expect(taken.contains("proposal.isSensitive || previewHidden(for: proposal)"), "\(taken)")
        #expect(taken.contains("known.insert(proposal.id)") && taken.contains("personal.insert(proposal.id)"), "\(taken)")
        #expect(taken.contains("ResultCoverStack.personalSources(of: plan, known: known, personal: personal)"), "\(taken)")
        let stack = try Self.body(["func resultCoverStack("], in: model)
        #expect(stack.contains("taken.plan == plan.id"), "\(stack)")
        #expect(stack.contains("resultCoverSources(for: plan)"), "\(stack)")
        #expect(!stack.contains(".subtracting("), "the stack decides personal sources a second way: \(stack)")
        #expect(stack.contains("personalSources: sources.personal"), "\(stack)")
        let sources = try Self.code(Self.sources)
        let photo = try Self.body(["final class QuickCreateMomentSources", "func photo(for"], in: sources)
        #expect(photo.contains("proposal.isSensitive || model.previewHidden(for: proposal)"), "\(photo)")
        #expect(photo.contains("personal ? nil : keptCover("), "\(photo)")
        // The card's own suggestion, whether or not the analysis still has it as the banner comes.
        #expect(photo.contains("let proposal = source.proposal") && !photo.contains("model.proposals"), "\(photo)")
        // As the card shows it now: a suggestion the analysis updates in place while its card
        // rests is noted anew, so the flying photo is never an older cover (review E2 of design
        // wave 2, N5).
        let layer = try Self.code(Self.layer)
        let source = try Self.body(["struct QuickCreateMomentSource:", "func body(content: Content)"], in: layer)
        let changed = try #require(AppSource.body(of: ".onChange(of: proposal)", in: source), "\(source)")
        #expect(changed.contains("if let frame { note(frame) }"), "\(changed)")
    }

    /// One success tap per run, as before: it waits for the show's end and then for the main
    /// cover to lie down (or the symbol to show), but never longer than
    /// `ResultCoverFan.successDeadline` once the result shows; a run without a result lets it go
    /// at once, and the covers loaded ahead stop loading then (review E of design wave 2,
    /// findings 1, 11 and 15). The stack makes no haptic of its own.
    @Test func theSuccessTapWaitsForTheMoment() throws {
        let file = try Self.code(Self.review)
        #expect(Self.count(".sensoryFeedback(", in: file) == 2, "the result screen has haptics of its own")
        #expect(file.contains("ExecutionHaptics(finished: model.execution.isRunning ? nil : result?.id, failure: failure, "
                              + "holdSuccess: show != nil || momentPending)"))
        let begin = try Self.body(["struct PlanReviewView", "func beginMoment("], in: file)
        for part in ["momentPending = true", "coverSources = sources",
                     "model.resultCoverStack(for: plan, taken: sources, expected: true)", "prefetch?.cancel()",
                     "covers.start(id)",
                     "prefetch = Task { await ResultMomentLoader.prefetch(stack, plan: id, scale: scale, keepingIn: covers) }"] {
            #expect(begin.contains(part), "\(part): \(begin)")
        }
        // The covers that arrive are the screen's own, kept while the result shows (review E2 of
        // design wave 2, N3).
        #expect(file.contains("@State private var momentCovers = ResultMomentCovers()"))
        let handed = try Self.body(["struct PlanReviewView", "func resultCard("], in: file)
        #expect(handed.contains("held: momentCovers"), "\(handed)")
        let moment = try Self.body(["struct ResultCard", "func moment("], in: file)
        #expect(moment.contains("held: held"), "\(moment)")
        let end = try Self.body(["struct PlanReviewView", "func endMoment()"], in: file)
        for part in ["momentPending = false", "prefetch?.cancel()", "prefetch = nil"] {
            #expect(end.contains(part), "\(part): \(end)")
        }
        let button = try Self.body(["struct PlanReviewView", "func applyButton("], in: file)
        // Taken once as the plan starts, for the show and the stack (second review of H13, K10).
        #expect(button.contains("let sources = model.resultCoverSources(for: plan)"), "\(button)")
        #expect(button.contains("beginMoment(plan, sources: sources)"), "\(button)")
        // A plan that did not start, or stopped with an error, has no result: the tap goes.
        let notTaken = try #require(button.range(of: "freshness.notTaken()"))
        #expect(button[notTaken.upperBound...].prefix(180).contains("if model.execution.finished?.id != plan.id { endMoment() }"),
                "\(button)")
        let result = try Self.body(["struct PlanReviewView", "func resultCard("], in: file)
        #expect(result.contains("endMoment()"), "\(result)")
        // A real deadline once the result shows, which also ends the loading ahead.
        let body = try Self.body(["struct PlanReviewView", "var body: some View"], in: file)
        #expect(body.contains(".task(id: momentDue) { await holdMomentAtMost() }"), "\(body)")
        let due = try Self.body(["struct PlanReviewView", "var momentDue: AlbumistID?"], in: file)
        for part in ["momentPending", "show == nil", "!model.execution.isRunning", "result?.id"] {
            #expect(due.contains(part), "\(part): \(due)")
        }
        let hold = try Self.body(["struct PlanReviewView", "func holdMomentAtMost()"], in: file)
        let cancel = try #require(hold.range(of: "prefetch?.cancel()"), "\(hold)")
        let sleep = try #require(hold.range(of: "try? await Task.sleep(for: .seconds(ResultCoverFan.successDeadline))"), "\(hold)")
        let ends = try #require(hold.range(of: "endMoment()", options: .backwards), "\(hold)")
        #expect(cancel.lowerBound < sleep.lowerBound && sleep.upperBound <= ends.lowerBound, "\(hold)")
        let stack = try Self.code(Self.stack)
        #expect(!stack.contains("sensoryFeedback"), "the stack has a haptic of its own")
        let settle = try Self.body(["struct ResultCoverMoment", "func settle("], in: stack)
        #expect(settle.contains("onSettled()"))
        #expect(Self.count("onSettled()", in: stack) == 1, "the moment is told settled only once per plan")
        #expect(settle.contains("guard settledFor != plan.id else { return }"), "\(settle)")
    }

    /// "Zum Ergebnis" and the show's own end hand over to the same result: one `onFinish`, which
    /// ends the show; the result depends only on the plan. The show's counter ends on the
    /// receipt's count (`confirmedAddedMedia`).
    @Test func skippingTheShowEndsOnTheSameResult() throws {
        let show = try Self.code(Self.show)
        let skip = try Self.body(["struct SortingShow", "var skip: some View"], in: show)
        #expect(skip.contains("Button(\"Zum Ergebnis\", action: onFinish)"), "\(skip)")
        #expect(show.contains("let applied = finished.confirmedAddedMedia"))
        #expect(!show.contains("appliedAssets"), "the show still counts what the receipt does not")
        let review = try Self.code(Self.review)
        let body = try Self.body(["struct PlanReviewView", "var body: some View"], in: review)
        let ends = try #require(body.firstMatch(of: /SortingShow\([^)]*\)\s*\{\s*withAnimation\([^)]*\)\)?\s*\{\s*self\.show\s*=\s*nil\s*\}/),
                                "the show's end does not simply end the show: \(body)")
        #expect(!ends.output.isEmpty)
        for call in AppSource.calls(of: "ResultCard(", in: review) {
            #expect(!call.contains("show"), "the result depends on the show: \(call)")
        }
    }

    /// The button says where it leads, true while photos fly and after the last landing alike
    /// (design panel A144, D-43): it said "Animation überspringen", a word of the trade, also under
    /// "1 von 1 Album fertig" while the end was held. A plain "Überspringen" had sounded like
    /// stopping the work (IMPROVEMENTS, design review B): the albums are made either way.
    @Test func theButtonSaysWhereItLeads() throws {
        let show = try Self.code(Self.show)
        let skip = try Self.body(["struct SortingShow", "var skip: some View"], in: show)
        #expect(skip.contains("Button(\"Zum Ergebnis\", action: onFinish)"), "\(skip)")
        for word in ["\"Animation überspringen\"", "\"Überspringen\"", "\"Weiter\""] {
            #expect(!show.contains(word), "\(word) is back in the show")
        }
        // The screen it leads to is the result, under that title.
        let review = try Self.code(Self.review)
        let titles = try Self.body(["extension PlanReviewPhase", "var title: LocalizedStringKey"], in: review)
        #expect(titles.contains("case .result: LocalizedStringKey(\"Ergebnis\")"), "\(titles)")
    }
}
