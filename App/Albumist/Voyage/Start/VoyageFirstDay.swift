#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistEngine

/// The new start page before there is a trip (A299): the thread's free end in the dark and what Albumist does; or why there is nothing.
struct VoyageFirstDay: View {
    var screen: VoyageScreen
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var ask = FinishNotificationAsk.shared
    @State private var showsWays = false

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

    /// The words' room: under the thread, in the largest letters the whole page.
    private var room: Double {
        max((Double(screen.size.height) - screen.top - screen.foot - screen.note) * (typeSize.isAccessibilitySize ? 1 : 0.6) - VoyageLook.foot, 1)
    }

    var body: some View {
        let now = now
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            // No scroll view of its own: it lies in the one with the earth. The largest letters get as large as the page can carry.
            ViewThatFits(in: .vertical) {
                words(now)
                words(now).dynamicTypeSize(...DynamicTypeSize.accessibility3)
                words(now).dynamicTypeSize(...DynamicTypeSize.accessibility1)
                words(now).dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
            .frame(maxHeight: room, alignment: .bottom)
        }
        .padding(.horizontal, 24)
        .padding(.top, screen.top)
        .padding(.bottom, screen.foot + screen.note + VoyageLook.foot)
        .foregroundStyle(VoyageLook.words)
        .frame(width: screen.size.width, height: screen.size.height)
        .background {
            if !typeSize.isAccessibilitySize {
                VoyageStillThread(knots: Self.thread, isFree: true).accessibilityHidden(true)
            }
        }
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $showsWays) { VoyageNeedsSheet().sheetSize(.short) }
        .task { await ask.refresh() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await ask.refresh() } } }
    }

    private func words(_ now: Now) -> some View {
        VoyageFirstWords(now: now, ask: ask, onWays: { showsWays = true }, onResume: { model.startAnalysis(cause: .tap) })
    }

    /// From close by at the left edge up to its free end: far away and thin.
    private static let thread: @Sendable (CGSize) -> [SilkPoint] = { size in
        [(-0.06, 0.52, 13.0), (0.1, 0.46, 12.0), (0.28, 0.42, 10.5), (0.44, 0.43, 9.0), (0.56, 0.47, 8.0), (0.66, 0.486, 7.0), (0.75, 0.465, 6.0),
         (0.795, 0.42, 5.0), (0.765, 0.37, 4.2), (0.68, 0.343, 3.4), (0.58, 0.315, 2.8), (0.517, 0.285, 2.3), (0.533, 0.26, 2.0), (0.56, 0.237, 1.7)].map {
            SilkPoint(x: $0.0 * size.width, y: $0.1 * size.height, width: $0.2, blur: max(0, ($0.2 - 8) * 0.18))
        }
    }
}

/// What the first day says, in letters of the size it is given.
private struct VoyageFirstWords: View {
    var now: VoyageFirstDay.Now
    var ask: FinishNotificationAsk
    var onWays: () -> Void
    var onResume: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var title: CGFloat = 42

    var body: some View {
        VStack(spacing: 14) { content }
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
        Text(verbatim: text)
            .font(.system(size: min(title, 76), weight: .regular, design: .serif))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("voyage.first.title")
    }

    private func line(_ text: String) -> some View {
        Text(verbatim: text).font(.title3).foregroundStyle(VoyageLook.words.opacity(0.8)).multilineTextAlignment(.center)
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
                .frame(minHeight: VoyageLook.button)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .padding(.top, 14)
        .accessibilityIdentifier(id)
    }
}
#endif
