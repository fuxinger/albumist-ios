#if ALBUMIST_OWNER
import SwiftUI
import UIKit

/// The settings' row of the big self-test (A226, A228), only in Fuchs' own builds (`OwnerCheckStore`). Its words are German and stand
/// here, not in the catalog of the app's texts: nobody else ever reads them.
struct OwnerCheckSection: View {
    @State private var store = OwnerCheckStore.shared

    var body: some View {
        if OwnerCheckStore.isOffered {
            Section {
                NavigationLink {
                    OwnerCheckView(store: store)
                } label: {
                    Label { Text(verbatim: "Großer Selbsttest") } icon: { Image(systemName: "stethoscope") }
                }
                .accessibilityIdentifier("settings.ownerCheck")
            } footer: {
                Text(verbatim: "Prüft alles auf einmal und macht daraus einen verschlüsselten Bericht. Nur in deinen eigenen Builds.")
            }
        }
    }
}

/// One button for everything, one for the short pass, what the last one found, and the report to hand on.
struct OwnerCheckView: View {
    @Environment(AppModel.self) private var model
    var store: OwnerCheckStore
    var films = OwnerFilms.shared
    var screens = OwnerScreens.shared
    var albums = OwnerAlbums.shared
    var strangers = OwnerStrangersStore.shared
    @State private var needsNewStart = false

    var body: some View {
        List {
            Section {
                if case .running(let stage, let fraction) = store.state {
                    ProgressView(value: fraction) { Text(verbatim: OwnerCheckText.step(stage)) }
                        .accessibilityIdentifier("ownerCheck.progress")
                    Button { store.cancel() } label: { Text(verbatim: "Abbrechen") }
                        .accessibilityIdentifier("ownerCheck.cancel")
                } else {
                    if needsNewStart {
                        Text(verbatim: OwnerCheckText.newStart).foregroundStyle(.noteText)
                            .accessibilityIdentifier("ownerCheck.newStart")
                    }
                    Button { store.everything(model, screens: screens, films: films) } label: {
                        Text(verbatim: OwnerCheckText.everything(sends: store.inbox != nil)).fontWeight(.semibold)
                    }
                    .disabled(isBusy || needsNewStart || screens.plan == nil || films.trips == nil)
                    .accessibilityIdentifier("ownerCheck.everything")
                    Button { store.start(model) } label: { Text(verbatim: "Nur kurz prüfen, ohne Bildschirme und Filme") }
                        .disabled(isBusy || needsNewStart)
                        .accessibilityIdentifier("ownerCheck.start")
                    if case .failed(let problem) = store.state {
                        Text(verbatim: OwnerCheckText.failed(problem)).foregroundStyle(.noteText)
                    }
                }
            } footer: {
                Text(verbatim: model.analysis.isRunning ? "Geht erst, wenn die Analyse fertig ist."
                     : OwnerCheckText.about(seconds: screens.secondsLeft + films.secondsLeft + OwnerCheckText.shortPass))
            }
            if let last = store.last, !isBusy { OwnerQuestionsSection(store: store, build: last.version) }
            if store.inbox != nil { OwnerSendingSection(store: store) }
            OwnerScreensSection(screens: screens) { store.start(model) }
            OwnerFilmsSection(films: films) { store.start(model) }
            OwnerAlbumsSection(albums: albums, isBusy: store.isRunning || store.isSending)
            OwnerStrangersSection(store: strangers)
            if let last = store.last { results(last) }
            if store.hasReport, let last = store.last { report(last) }
            Section {
                Text(verbatim: "Was die Prüfungen gefunden haben")
                Text(verbatim: "Jedes Land mit Fotos, das nicht zählt, mit Grund")
                Text(verbatim: "Die Diagnose")
                Text(verbatim: "Zeit, Ort und Art jedes Fotos")
                Text(verbatim: "Wie die Bildschirme geöffnet haben und die Filme gelaufen sind")
                Text(verbatim: "Welches Titelbild oder Filmfoto nicht passt, nur als Nummer")
                Text(verbatim: "Dein Zuhause und was du an Reisen geändert hast")
                Text(verbatim: "Deine Antworten und wie die Testalben geklappt haben")
            } header: {
                Text(verbatim: "Das steht im Bericht")
            } footer: {
                Text(verbatim: "Nie darin: Bilder, erkannter Text, Personen, Dateinamen und Namen von Alben oder Reisen. Öffnen lässt er sich nur mit dem "
                     + "Schlüssel auf deinem Projektlaufwerk.")
            }
        }
        .onPageGround()
        .navigationTitle(Text(verbatim: "Großer Selbsttest"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("ownerCheck.page")
        .onAppear { needsNewStart = store.needsNewStart() }
        .onChange(of: isBusy) { needsNewStart = store.needsNewStart() }
        .knowsOwnerScreens(screens, model)
        .playsOwnerFilms(films, model)
    }

    private var isBusy: Bool { model.analysis.isRunning || store.isRunning || store.isSending || albums.state != .resting }

    private func results(_ last: OwnerCheckSummary) -> some View {
        Section {
            ForEach(OwnerCheckText.lines(last)) { line in
                LabeledContent { Text(verbatim: line.value) } label: { Text(verbatim: line.title) }
            }
        } header: {
            Text(verbatim: "Letzte Prüfung")
        }
        .accessibilityIdentifier("ownerCheck.results")
    }

    private func report(_ last: OwnerCheckSummary) -> some View {
        Section {
            Button {
                guard let archive = store.archive() else { return }
                OwnerReportSheet.present(archive) { store.shared(handedOn: $0) }
            } label: {
                Label { Text(verbatim: "Bericht teilen") } icon: { Image(systemName: "square.and.arrow.up") }
            }
            .accessibilityIdentifier("ownerCheck.share")
        } footer: {
            Text(verbatim: "Verschlüsselt, \(last.bytes.formatted(.byteCount(style: .file))). Nach dem "
                 + (store.inbox == nil ? "Teilen" : "Senden oder Teilen") + " löscht Albumist ihn vom iPhone.")
        }
    }
}

/// Only in a build that knows the inbox: the switch, when a report arrived last, and what became of the one that waits.
struct OwnerSendingSection: View {
    var store: OwnerCheckStore
    @Environment(\.scenePhase) private var phase
    @State private var refresh = UIApplication.shared.backgroundRefreshStatus

    var body: some View {
        Section {
            Toggle(isOn: Binding { store.sending.isOn } set: { store.sendsByItself($0) }) { Text(verbatim: "Von selbst senden") }
                .accessibilityIdentifier("ownerCheck.byItself")
                // Changed in the settings of iOS, with this page open behind them.
                .onChange(of: phase) { refresh = UIApplication.shared.backgroundRefreshStatus }
            if store.sending.isOn, let why = OwnerCheckText.noNights(refresh) {
                Text(verbatim: why).foregroundStyle(.noteText)
                    .accessibilityIdentifier("ownerCheck.noNights")
            }
            LabeledContent {
                Text(verbatim: store.sending.sent.map { $0.date.formatted(date: .abbreviated, time: .shortened) } ?? "noch nie")
            } label: {
                Text(verbatim: "Zuletzt gesendet")
            }
            if store.isSending {
                Text(verbatim: "Der Bericht wird gesendet …")
            } else if store.hasReport {
                if let failure = store.sending.failure {
                    Text(verbatim: OwnerCheckText.notSent(failure, again: store.sending.goesByItself)).foregroundStyle(.noteText)
                }
                Button { Task { await store.send() } } label: { Text(verbatim: "Bericht jetzt senden") }
                    .disabled(store.isRunning)
                    .accessibilityIdentifier("ownerCheck.send")
            }
        } header: {
            Text(verbatim: "Senden")
        } footer: {
            Text(verbatim: OwnerCheckText.whenItSends(store.sending))
        }
    }
}

/// The words of the page.
enum OwnerCheckText {
    /// Only a new start of the app gives back what web pages took (`OwnerMemory.needsNewStart`).
    static let newStart = "Für den Selbsttest ist gerade zu wenig Speicher frei. Schließ Albumist ganz und öffne es neu."

    static func everything(sends: Bool) -> String { sends ? "Alles prüfen und senden" : "Alles prüfen" }

    /// A pass without pages and films, seconds: a guess until it was measured on his iPhone.
    static let shortPass = 480.0

    static func about(seconds: Double) -> String {
        "Öffnet jeden Bildschirm, spielt jeden Film und prüft dann alles, zusammen etwa \(OwnerFilmsText.length(seconds)). Leg das iPhone dafür ans "
            + "Ladegerät und lass Albumist offen. Du kannst jederzeit aufhören: Was bis dahin geprüft ist, zählt, und beim nächsten Mal geht es dort weiter. "
            + "An deinen Fotos und Alben ändert sich nichts."
    }

    static func whenItSends(_ sending: OwnerSending) -> String {
        guard sending.isOn else { return "Aus: Gesendet wird nur, wenn du auf „\(everything(sends: true))“ oder „Bericht jetzt senden“ tippst." }
        return (sending.hasBegun ? "Jeder neue Build prüft" : "Sobald du einmal auf „\(everything(sends: true))“ getippt hast: Jeder neue Build prüft")
            + " und sendet einmal von selbst, nachts am Strom, und auch jede andere Prüfung schickt ihren Bericht."
    }

    /// iOS runs nothing at night while this is off, and the check would wait without a word (the first report of Build 127, Z691).
    static func noNights(_ refresh: UIBackgroundRefreshStatus) -> String? {
        switch refresh {
        case .available: nil
        default: "Nachts läuft gerade nichts, weil „Hintergrundaktualisierung“ aus ist. Einschalten: Einstellungen → Allgemein → "
            + "Hintergrundaktualisierung, dort auch bei Albumist."
        }
    }

    static func notSent(_ failure: OwnerInbox.Failure, again: Bool) -> String {
        let why = switch failure {
        case .offline: "Der Bericht kam nicht an, wahrscheinlich ohne Internet."
        case .refused(let status): "Die Ablage hat den Bericht nicht angenommen (\(status))."
        case .notEncrypted: "Der Bericht ist beschädigt und wurde nicht gesendet. Prüfe noch einmal."
        }
        return failure == .notEncrypted ? why : why + " Er liegt weiter verschlüsselt hier" + (again ? ", heute Nacht kommt der nächste Versuch." : ".")
    }

    static func step(_ stage: OwnerCheckWork.Stage) -> String {
        switch stage {
        case .reading: "Mediathek wird gelesen"
        case .rules: "Regeln werden geprüft"
        case .detection: "Reisen werden noch einmal gesucht"
        case .pictures: "Titelbilder und Filmfotos werden groß nachgesehen"
        case .edits: "Bearbeiten wird an einer Kopie geprobt"
        case .rooms: "Fotos aus deinen Räumen werden verglichen"
        case .report: "Bericht wird gepackt"
        }
    }

    static func failed(_ problem: OwnerCheckStore.Problem) -> String {
        switch problem {
        case .nothingToCheck: "Noch nichts zu prüfen. Lass Albumist zuerst deine Fotos analysieren."
        case .somethingElse: "Das hat nicht geklappt. Versuche es noch einmal."
        }
    }

    struct Line: Identifiable {
        var title: String
        var value: String
        var id: String { title }
    }

    static func lines(_ last: OwnerCheckSummary) -> [Line] {
        let faults = last.faults.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value.formatted())" }.joined(separator: ", ")
        let looked = last.looked.formatted() + (last.notLooked == 0 ? "" : ", \(last.notLooked.formatted()) nicht möglich")
        return [
            Line(title: "Geprüft", value: last.made.formatted(date: .abbreviated, time: .shortened)),
            Line(title: "Fotos", value: last.photos.formatted()),
            Line(title: "Regeln geprüft", value: looked),
            Line(title: "Fehler", value: faults.isEmpty ? "keine" : faults),
            Line(title: "Auffällig", value: last.worthALook.formatted()),
            Line(title: "Dauer", value: Duration.seconds(last.seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))),
        ] + (last.wasShort == true ? [Line(title: "Ausgelassen", value: "ein Teil, weil der Speicher fast voll war")] : [])
    }
}

/// iOS's share sheet over the settings; `done`: whether the report was handed on.
@MainActor
enum OwnerReportSheet {
    static func present(_ file: URL, done: @escaping @MainActor (Bool) -> Void) {
        guard let top = PhotoShare.topController() else { return done(false) }
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, completed, _, _ in Task { @MainActor in done(completed) } }
        top.present(sheet, animated: true)
    }
}
#endif
