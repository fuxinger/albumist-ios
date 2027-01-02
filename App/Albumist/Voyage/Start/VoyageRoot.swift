#if ALBUMIST_OWNER
import StoreKit
import SwiftUI
import AlbumistCore

/// The app with „Neue Startseite (Test)“ on (A299): one stack that begins with the photo, instead of the four tabs. It has the tabs' duties for
/// the whole app too (`MainTabs`; `VoyageSourceTests` holds the two side by side): messages, the purchase asked for by „Anlegen“, what Siri,
/// Spotlight and notifications open, „Rückgängig“ and the question about a rating.
struct VoyageRoot: View {
    /// Where the photos come from; the tests give their own.
    private let photos: any CoverSource
    /// What stands in front in a photo; the tests give their own.
    private let front: VoyageCut.Finder?
    @Environment(AppModel.self) private var model
    @Environment(\.requestReview) private var requestReview
    @Environment(\.scenePhase) private var scenePhase
    /// „Fetter Text“ in the iPhone's settings.
    @Environment(\.legibilityWeight) private var weight
    @State private var navigator = Navigator()
    @State private var width = 0.0
    @State private var backdrop: VoyageBackdrop

    init(photos: any CoverSource = ThumbnailCache.shared, front: VoyageCut.Finder? = nil) {
        (self.photos, self.front) = (photos, front)
        _backdrop = State(initialValue: VoyageBackdrop(photos: photos))
    }

    var body: some View {
        // Read here, not in the sheet's binding (as in `MainTabs`).
        let purchase = model.quickCreatePurchase, isStrong = VoyageType.draws(strong: weight == .bold)
        NavigationRoot(navigator, quickCreate: true) { VoyageStart(photos: VoyagePhotos(from: photos, front: front)) }
            // Every word is drawn and measured anew with the other letters.
            .id(isStrong)
            .background(VoyageFootMeasure(backdrop: backdrop))
            .showsQuickCreateBanner()
            .environment(backdrop)
            .environment(\.photoColumns, PhotoColumns(across: width))
            .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { width = $0 }
            .watchesTheNextTap()
            .modifier(VoyageDusk())
            .onAppear { AppStateReporter.shared.shows(.suggestions) }
            // It counts as broken until it stood for a while (`VoyageSwitch`).
            .task {
                VoyageSwitch.shared.begins()
                try? await Task.sleep(for: .seconds(8))
                VoyageSwitch.shared.stands()
                Task.detached(priority: .utility) { VoyageKeptStore.tidies() }
            }
            .onChange(of: scenePhase) { _, phase in if phase != .active { VoyageSwitch.shared.stands() } }
            .onChange(of: model.route, initial: true) { _, target in
                guard let target else { return }
                if case .suggestion(let id) = target,
                   let found = model.proposals.first(where: { $0.id == id }) ?? model.tripsWithThoseSetAside.first(where: { $0.id == id }) {
                    navigator.push(.proposal(ProposalRef(found)))
                } else {
                    navigator.push(.route(target))
                }
                model.route = nil
            }
            .opensArrivals { navigator.path = [] }
            .alert(model.message?.title ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } }),
                   presenting: model.message) { _ in
                Button("OK", role: .cancel) {}
            } message: { message in
                Text(message.text)
            }
            .sensoryFeedback(.success, trigger: model.quickCreateBanner?.id) { (old: AlbumistID?, new: AlbumistID?) in
                new != nil && new != old
            }
            .sheet(item: Binding(get: { purchase }, set: { model.quickCreatePurchase = $0 })) { request in
                UnlockSheet(reason: .quickCreate) {
                    Task { await model.continueQuickCreate(after: request) }
                }
                .sheetSize(.fitted)
            }
            .task(id: ReviewPrompt.shared.due) { await askForRatingIfDue() }
    }

    /// As in `MainTabs`: a moment after the result, never over a run or the banner.
    private func askForRatingIfDue() async {
        guard let moment = ReviewPrompt.shared.due else { return }
        do {
            try await Task.sleep(for: ReviewPromptPolicy.delay)
            var waited = Duration.zero
            while (model.analysis.isRunning || model.quickCreateBanner != nil) && waited < ReviewPromptPolicy.analysisWait {
                try await Task.sleep(for: .milliseconds(500))
                waited += .milliseconds(500)
            }
        } catch {
            return
        }
        guard model.quickCreateBanner == nil else { return }
        if ReviewPrompt.shared.confirm(moment, model: model) { requestReview() }
    }
}
#endif
