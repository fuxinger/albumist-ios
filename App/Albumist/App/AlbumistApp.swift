import SwiftUI
import UIKit

/// The app's entry: launch set-up (background work, notifications, UI-run helpers), one
/// `AppModel` and `Purchases` for the window, and what happens when the app comes on screen or
/// goes to the background (the analysis goes on, the backup copy of the decisions is written).
@main
struct AlbumistApp: App {
    @State private var model = AppModel.shared
    @State private var purchases = Purchases.shared
    @Environment(\.scenePhase) private var scenePhase
    /// The app went to the background: its return is an opening of the app (the film offer, `FilmOfferStore`).
    @State private var wasInBackground = false

    init() {
        // UI runs only: a full console pipe held the main thread (see the function).
        UITestSupport.moveConsoleToFile()
        UITestSupport.takeAwayWhatADeletedAppLoses()
        BackgroundWork.register()
        UITestSupport.prepareLaunch()
        // Before launch ends, so the tap on "Analyse fertig" that opened the app arrives.
        NotificationRouter.register()
        // MetricKit's daily numbers and hang reports, for the diagnostic report.
        EnergyMetricsSubscriber.start()
        AppStateReporter.shared.start()
        // Apple Intelligence's availability, asked off the main thread (views read it in `body`).
        SmartAssistant.watchAvailability()
        // UI runs only: says in the log when the main thread or the whole app stood still.
        MainThreadWatch.shared.start()
        // Design W2 H8: a photo shared while the app was ended stays in tmp no longer than until
        // the next launch (review D, M5).
        PhotoShare.removeLeftovers()
        PhotoMotion.removeLeftovers()
        #if ALBUMIST_OWNER
        OwnerStrangersStore.removeWhatIsOver()
        #endif
        // iOS warns that memory runs low: the caches go before iOS has to end the app, also
        // while the analysis goes on in the background (P4-06).
        _ = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AppModel.shared.memoryWarning() }
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .modifier(TripReminderKeeper())
                #if ALBUMIST_OWNER
                .modifier(SunWidgetKeeper())
                #endif
                .environment(model)
                .environment(purchases)
                // White clock over the dark room of „Deine Zeitreise“ (A195), until the start page comes out of it.
                .preferredColorScheme(UITestSupport.forcesDarkMode || model.timeJourney?.isDark == true ? .dark : nil)
                .uiTestAnimations()
                .task {
                    // An opening of the app: the film offer ends at the third one (`FilmOffer`).
                    FilmOfferStore.shared.appOpened()
                    purchases.start()
                    await model.bootstrap()
                    if model.access.canRead { LibraryChangeWatcher.shared.start() }
                    // Photos may have changed while Albumist was closed (albums made in Photos).
                    // (UI runs start it themselves, except the ones that rebuild the database or
                    // test a relaunch; a fast-started UI run creates its demo library first.)
                    if model.phase == .ready && model.access.canRead && (!UITestSupport.isRunning || UITestSupport.startsAnalysisAtLaunch) {
                        model.startAnalysis()
                    }
                    await UITestSupport.didLaunch(model)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    model.timeChanged()
                }
                .onChange(of: scenePhase) { _, phase in
                    ContinuedAnalysis.sceneChanged(onScreen: phase == .active)
                    model.sceneChanged(onScreen: phase == .active)
                    AppStateReporter.shared.app(isInBackground: phase == .background)
                    // Back on screen: an analysis that iOS ended goes on by itself, a running
                    // one asks for background time again.
                    if phase == .active {
                        model.sceneBecameActive()
                        // Back from the background is an opening of the app too.
                        if wasInBackground {
                            wasInBackground = false
                            FilmOfferStore.shared.appOpened()
                        }
                        // An approval or a purchase elsewhere whose update did not arrive.
                        Task { await purchases.becameActive() }
                    }
                    // The copy of the decisions for the iPhone backup is current before iOS may
                    // end the app (a background task keeps the app awake for the short write).
                    guard phase == .background else { return }
                    wasInBackground = true
                    let assertion = BackgroundAssertion(name: "Albumist decisions copy")
                    Task {
                        await model.writeSafetyBackupNow()
                        await model.albumMemory?.sync()
                        assertion.end()
                    }
                }
        }
    }
}

private extension View {
    /// UI runs with `-AlbumistUITestNoAnimations` only (`UITestSupport.disablesAnimations`, A100
    /// 1b): every transaction in the window loses its animation, also one that `withAnimation` or
    /// `.animation(_:value:)` gave it, so animations and transitions end at once. A release build
    /// and every other launch get the view as it is.
    @ViewBuilder func uiTestAnimations() -> some View {
        #if DEBUG
        if UITestSupport.disablesAnimations {
            transaction { transaction in
                transaction.animation = nil
                transaction.disablesAnimations = true
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// Asks iOS for a little time in the background and gives it back when the work is done
/// (or when the time runs out).
@MainActor
final class BackgroundAssertion {
    private var id: UIBackgroundTaskIdentifier = .invalid

    init(name: String) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
