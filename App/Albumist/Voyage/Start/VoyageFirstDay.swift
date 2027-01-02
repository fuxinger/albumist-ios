#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The new start page before there is a trip (A299): the silk of the first opening rises in the dark and ends the sentence that says what Albumist
/// does, or why there is nothing. Once there are trips the opening goes on with it.
struct VoyageFirstDay: View {
    var screen: VoyageScreen
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var ask = FinishNotificationAsk.shared
    @State private var showsWays = false
    /// Where the sentence ends: the silk's tip is its full stop.
    @State private var stop: SIMD2<Double>?

    private static let space = "voyage.first"

    fileprivate enum Now: Equatable {
        case empty(EmptyLibraryState)
        case looking(AnalysisCardState.Position?)
        /// The analysis stands and goes on with a tap.
        case stands
        case noTrips
    }

    private var now: Now {
        if let empty = EmptyLibraryCard.state(for: model) { return .empty(empty) }
        switch model.analysisCard {
        case .paused?: return .stands
        case .running(let place, _, _, _)?, .waiting(_, let place)?, .pausing(let place, _)?: return .looking(place)
        case .quickCheck?, .finished?, nil: break
        }
        if model.analysisEnded { return .stands }
        return model.analysisRunsOrSettles || model.suggestionsRebuilding || !model.analysedOnce ? .looking(nil) : .noTrips
    }

    var body: some View {
        let now = now, height = Double(screen.size.height), high = height / 874, isLarge = typeSize.isAccessibilitySize
        ZStack(alignment: .top) {
            if !isLarge {
                // Pulled up, the thread is gone before one sees that it ends at this page's foot.
                silk.accessibilityHidden(true).visualEffect { silk, proxy in silk.opacity(Self.stays(proxy, height, until: 0.3)) }
            }
            // No scroll view of its own: it lies in the one with the earth. The largest letters get as large as the page can carry.
            ViewThatFits(in: .vertical) {
                words(now)
                words(now).dynamicTypeSize(...DynamicTypeSize.accessibility3)
                words(now).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                words(now).dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .padding(.top, isLarge ? screen.top : 184 * high)
            .padding(.bottom, screen.foot + screen.note + 26)
            // And the words before they come between the two buttons at the top.
            .visualEffect { words, proxy in words.opacity(Self.stays(proxy, height, until: 0.24)) }
        }
        .foregroundStyle(VoyageLook.words)
        .frame(width: screen.size.width, height: screen.size.height, alignment: .top)
        .coordinateSpace(.named(Self.space))
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $showsWays) { VoyageNeedsSheet().sheetSize(.short) }
        .task { await ask.refresh() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await ask.refresh() } } }
    }

    /// The earth rises: how much of this page is still to be seen, and until which share of the way.
    nonisolated private static func stays(_ page: GeometryProxy, _ height: Double, until share: Double) -> Double {
        1 - VoyageGlobe.smooth(-Double(page.frame(in: .scrollView(axis: .vertical)).minY) / max(height, 1), 0.02, share)
    }

    private func words(_ now: Now) -> some View {
        VoyageFirstWords(now: now, ask: ask, width: screen.size.width, space: Self.space, ends: { stop = $0 }, onWays: { showsWays = true },
                         onResume: { model.startAnalysis(cause: .tap) })
    }

    /// As the first opening has it while its first sentence stands (`VoyageFilm.dark`); here it rests.
    private var silk: some View {
        let stop = stop
        return VoyageStillSilk { size in
            guard let stop, size.width > 0 else { return VoyagePicture() }
            return VoyageFilm(on: VoyageStage(width: size.width, height: size.height, bar: 54), isCalm: true).dark(.init(time: 100, stop: stop))
        }
    }
}

/// What the first day says, in letters of the size it is given.
private struct VoyageFirstWords: View {
    var now: VoyageFirstDay.Now
    var ask: FinishNotificationAsk
    var width: Double
    var space: String
    var ends: (SIMD2<Double>) -> Void
    var onWays: () -> Void
    var onResume: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var title: CGFloat = 54
    @ScaledMetric(relativeTo: .title3) private var small: CGFloat = 26

    var body: some View {
        VStack(spacing: 18) { content }
            .padding(.horizontal, 40 * width / 402)
            .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var content: some View {
        switch now {
        case .empty(let state):
            words(Self.title(state))
            line(Self.line(state))
            // Today's card with all its ways, on the sheet of what waits for the person.
            button("Ansehen", "voyage.first.empty") { onWays() }
        case .looking(let place):
            words("Albumist sucht deine Reisen")
            progress(place)
            tellsMe
        case .stands:
            words("Die Suche nach deinen Reisen wartet")
            line("Sie macht genau dort weiter, wo sie aufgehört hat.")
            button("Fortsetzen", "voyage.first.resume") { onResume() }
        case .noTrips:
            words("Noch keine Reisen")
            line("Sobald du unterwegs warst, stehen deine Reisen hier.")
        }
    }

    private func words(_ text: String) -> some View {
        VoyageSentence(text: text, size: min(title, 84) * width / 402, space: space, ends: ends)
            .accessibilityIdentifier("voyage.first.title")
            .padding(.horizontal, -18 * width / 402)
            .padding(.bottom, 34)
    }

    private func line(_ text: String) -> some View {
        Text(verbatim: text)
            .font(VoyageType.font(small))
            .lineHeight(.exact(points: small * 1.26))
            .foregroundStyle(VoyageLook.words.opacity(0.85))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The same count as on the card of the analysis, and how far the whole way is: the bar never goes back.
    @ViewBuilder
    private func progress(_ place: AnalysisCardState.Position?) -> some View {
        if let place {
            let part = place.hasCount ? Double(place.completed) / Double(max(place.total, 1)) : 0
            VStack(spacing: 12) {
                if place.hasCount { Text(AnalysisText.count(place)).font(.title3).monospacedDigit().foregroundStyle(VoyageLook.words.opacity(0.8)) }
                ProgressView(value: min((Double(place.step.number - 1) + part) / Double(AnalysisStep.count), 1))
                    .tint(VoyageLook.words)
                    .frame(maxWidth: 200)
            }
            .accessibilityElement(children: .combine)
        } else {
            ProgressView().tint(VoyageLook.words).accessibilityHidden(true)
        }
    }

    /// As the card of today's start page has it (`EmptyLibraryCard`), shorter.
    private static func title(_ state: EmptyLibraryState) -> String {
        switch state {
        case .emptyLibrary: "Noch keine Fotos"
        case .nothingShared: "Noch keine Fotos freigegeben"
        case .emptyTrialYear(let year): "Keine Fotos aus \(year)"
        case .fewPhotos: "Noch zu wenige Fotos"
        case .noPlaces: "Fotos ohne Ort"
        case .nothingFound: "Noch keine Reisen"
        }
    }

    private static func line(_ state: EmptyLibraryState) -> String {
        switch state {
        case .emptyLibrary: "Neue Fotos erkennt Albumist von selbst."
        case .nothingShared: "Gib Fotos frei, dann findet Albumist deine Reisen."
        case .emptyTrialYear(let year): "Albumist arbeitet nur mit Fotos aus \(year)."
        case .fewPhotos, .nothingFound: "Sobald du unterwegs warst, stehen deine Reisen hier."
        case .noPlaces: "Keines deiner Fotos hat einen Aufnahmeort."
        }
    }

    @ViewBuilder
    private var tellsMe: some View {
        switch ask.permission {
        case .notAsked?: button("Bescheid sagen, wenn fertig", "voyage.first.notify") { Task { await ask.ask() } }.disabled(ask.asking)
        case .allowed? where ask.allowedHere: line("Albumist sagt Bescheid, wenn die Analyse fertig ist.")
        default: EmptyView()
        }
    }

    private func button(_ text: String, _ id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: text)
                .font(.body.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .frame(minHeight: 48)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.top, 14)
        .accessibilityIdentifier(id)
    }
}
#endif
