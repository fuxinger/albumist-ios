#if ALBUMIST_OWNER
import SwiftUI
import UIKit
import AlbumistCore

/// The part of the big self-test's page that plays every trip's film (`OwnerFilms`). `done`: all of them have played.
struct OwnerFilmsSection: View {
    @Environment(AppModel.self) private var model
    var films: OwnerFilms
    var done: @MainActor () -> Void

    var body: some View {
        if let trips = films.trips, !trips.isEmpty {
            let counts = films.kept.counts(of: trips.map(\.rawValue)), left = films.left.count
            Section {
                Button { films.play(model, again: left == 0, done: done) } label: { Text(verbatim: OwnerFilmsText.start(left: left, of: trips.count)) }
                    .disabled(model.analysis.isRunning)
                    .accessibilityIdentifier("ownerCheck.films")
                if counts.done > 0 {
                    LabeledContent { Text(verbatim: "\(counts.done.formatted()) von \(trips.count.formatted())") } label: { Text(verbatim: "Abgespielt") }
                    LabeledContent { Text(verbatim: counts.faulty == 0 ? "keiner" : counts.faulty.formatted()) } label: { Text(verbatim: "Filme mit Fehler") }
                }
            } header: {
                Text(verbatim: "Filme")
            } footer: {
                Text(verbatim: OwnerFilmsText.about(seconds: films.kept.seconds(for: left == 0 ? trips.count : left, usual: OwnerFilms.usual,
                                                                                between: OwnerFilms.between)))
            }
        }
    }
}

extension View {
    /// The films over the whole page while they play. Which trips have one is looked for while the page is there, also after a new analysis.
    func playsOwnerFilms(_ films: OwnerFilms, _ model: AppModel) -> some View {
        fullScreenCover(isPresented: Binding { films.isOpen } set: { if !$0 { films.stop() } }) { OwnerFilmsStage(films: films) }
            .task(id: model.startTravelKey) { await films.look(model) }
    }
}

/// The films, one after the other over the whole screen, and a card between them.
struct OwnerFilmsStage: View {
    @Environment(\.scenePhase) private var scenePhase
    var films: OwnerFilms

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch films.stage {
            case .closed: EmptyView()
            case .between(let wait): card(wait)
            case .plays(let film): TripFlightView(request: film, onClose: films.stop, onAgain: {}).id(film.id)
            }
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: scenePhase, initial: true) { films.isActive = scenePhase == .active }
        // Nobody touches it for an hour.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .closesForArrival(close: films.stop)
        .accessibilityIdentifier("ownerCheck.filmsStage")
    }

    private func card(_ wait: OwnerWait?) -> some View {
        VStack(spacing: 16) {
            if wait == nil { ProgressView().controlSize(.large) } else { Image(systemName: "pause.circle").font(.largeTitle).accessibilityHidden(true) }
            Text(verbatim: "Film \(films.place.number.formatted()) von \(films.place.count.formatted())").font(.title3.weight(.semibold)).monospacedDigit()
            if let wait { Text(verbatim: OwnerFilmsText.waiting(for: wait)).multilineTextAlignment(.center).foregroundStyle(.secondary) }
            Button { films.stop() } label: { Text(verbatim: "Aufhören").frame(minWidth: 120, minHeight: 28) }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("ownerCheck.filmsStop")
        }
        .foregroundStyle(.white)
        .padding(32)
    }
}

/// The words of the films' part.
enum OwnerFilmsText {
    static func start(left: Int, of count: Int) -> String {
        if left == 0 { return count == 1 ? "Den Film noch einmal abspielen" : "Alle \(count.formatted()) Filme noch einmal abspielen" }
        if left == count { return count == 1 ? "Den Film abspielen" : "Alle \(count.formatted()) Filme abspielen" }
        return left == 1 ? "Weiter mit dem letzten Film" : "Weiter mit den restlichen \(left.formatted()) Filmen"
    }

    static func about(seconds: Double) -> String {
        "Jeder Reisefilm läuft einmal von selbst, zusammen etwa \(length(seconds)). Albumist misst dabei Ruckler, graue Stellen, Sprünge der "
            + "gelben Linie, fehlende Fotos, Speicher und Wärme. Lass das iPhone so lange am Ladegerät liegen. Das X im Film hört auf, beim nächsten Mal "
            + "geht es dort weiter. Danach prüft Albumist alles und packt den Bericht."
    }

    /// Whole minutes, from 90 on in hours to the half.
    static func length(_ seconds: Double) -> String {
        let minutes = max(Int((seconds / 60).rounded(.up)), 1)
        guard minutes >= 90 else { return minutes == 1 ? "eine Minute" : "\(minutes) Minuten" }
        let halves = Int((Double(minutes) / 30).rounded())
        return "\(halves / 2)\(halves % 2 == 1 ? ",5" : "") Stunden"
    }

    static func waiting(for wait: OwnerWait) -> String {
        switch wait {
        case .away: "Gleich geht es weiter."
        case .power: "Steck das iPhone ans Ladegerät, dann geht es weiter."
        case .lowPowerMode: "Schalte den Stromsparmodus aus, dann geht es weiter."
        case .warmth: "Das iPhone ist warm. Es kühlt kurz ab, dann geht es weiter."
        }
    }
}
#endif
