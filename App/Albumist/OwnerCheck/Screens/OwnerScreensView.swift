#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore

/// The part of the big self-test's page that opens every page of the app (`OwnerScreens`). `done`: all of them were read.
struct OwnerScreensSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    var screens: OwnerScreens
    var done: @MainActor () -> Void

    var body: some View {
        if let plan = screens.plan, !plan.isEmpty, model.analysedOnce {
            let counts = screens.kept.counts(of: plan.map(\.id)), left = screens.left.count
            Section {
                Button { screens.open(model, again: left == 0, done: done) } label: { Text(verbatim: OwnerScreensText.start(left: left, of: plan.count)) }
                    .disabled(model.analysis.isRunning || screens.isOpen)
                    .accessibilityIdentifier("ownerCheck.screens")
                if counts.done > 0 {
                    LabeledContent { Text(verbatim: "\(counts.done.formatted()) von \(plan.count.formatted())") } label: { Text(verbatim: "Geöffnet") }
                    LabeledContent {
                        Text(verbatim: counts.faulty == 0 ? "keiner" : counts.faulty.formatted())
                    } label: {
                        Text(verbatim: "Bildschirme mit Fehler")
                    }
                }
            } header: {
                Text(verbatim: "Bildschirme")
            } footer: {
                Text(verbatim: OwnerScreensText.about(seconds: screens.kept.seconds(for: left == 0 ? plan.count : left, usual: OwnerScreens.usual,
                                                                                    between: OwnerScreens.between)))
            }
            .onChange(of: scenePhase, initial: true) { screens.isActive = scenePhase == .active }
        }
    }
}

extension View {
    /// Which pages there are is looked for while the self-test's page is there, also after a new analysis.
    func knowsOwnerScreens(_ screens: OwnerScreens, _ model: AppModel) -> some View {
        task(id: model.startTravelKey) { await screens.look(model) }
    }
}

/// Over the pages at the lower edge: how far it is, what it waits for, and the way out.
struct OwnerScreensBar: View {
    var screens: OwnerScreens

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 14) {
                Text(verbatim: "Seite \(screens.place.number.formatted()) von \(screens.place.count.formatted())").monospacedDigit()
                Button { screens.stop() } label: { Text(verbatim: "Aufhören").fontWeight(.semibold) }
                    .accessibilityIdentifier("ownerCheck.screensStop")
            }
            if let wait = screens.wait { Text(verbatim: OwnerFilmsText.waiting(for: wait)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
        }
        .font(.subheadline)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24))
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// The words of the pages' part.
enum OwnerScreensText {
    static func start(left: Int, of count: Int) -> String {
        if left == 0 { return "Alle \(count.formatted()) Bildschirme noch einmal öffnen" }
        if left == count { return "Alle \(count.formatted()) Bildschirme öffnen" }
        return left == 1 ? "Weiter mit dem letzten Bildschirm" : "Weiter mit den restlichen \(left.formatted()) Bildschirmen"
    }

    static func about(seconds: Double) -> String {
        "Albumist öffnet jeden Bildschirm von selbst, jede Reise und jedes Land, zusammen etwa \(OwnerFilmsText.length(seconds)): hell, dunkel und mit "
            + "der größten Schrift. Dabei misst es Ladezeit, Ruckler, Titelbilder und abgeschnittene Texte. Es tippt nichts an. Lass das iPhone so lange "
            + "am Ladegerät liegen. „Aufhören“ geht jederzeit, beim nächsten Mal geht es dort weiter."
    }
}
#endif
