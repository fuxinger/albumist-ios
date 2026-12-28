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

/// One button, what the last pass found, and the report to hand on.
struct OwnerCheckView: View {
    @Environment(AppModel.self) private var model
    var store: OwnerCheckStore
    var films = OwnerFilms.shared
    var screens = OwnerScreens.shared

    var body: some View {
        List {
            Section {
                if case .running(let stage, let fraction) = store.state {
                    ProgressView(value: fraction) { Text(verbatim: OwnerCheckText.step(stage)) }
                        .accessibilityIdentifier("ownerCheck.progress")
                    Button { store.cancel() } label: { Text(verbatim: "Abbrechen") }
                        .accessibilityIdentifier("ownerCheck.cancel")
                } else {
                    Button { store.start(model) } label: { Text(verbatim: "Jetzt alles prüfen") }
                        .disabled(model.analysis.isRunning)
                        .accessibilityIdentifier("ownerCheck.start")
                    if case .failed(let problem) = store.state {
                        Text(verbatim: OwnerCheckText.failed(problem)).foregroundStyle(.noteText)
                    }
                }
            } footer: {
                Text(verbatim: model.analysis.isRunning ? "Geht erst, wenn die Analyse fertig ist."
                     : "Schaut nur nach. An deinen Fotos und Alben ändert sich nichts.")
            }
            OwnerScreensSection(screens: screens) { store.start(model) }
            OwnerFilmsSection(films: films) { store.start(model) }
            if let last = store.last { results(last) }
            if store.hasReport, let last = store.last { report(last) }
            Section {
                Text(verbatim: "Was die Prüfungen gefunden haben")
                Text(verbatim: "Jedes Land mit Fotos, das nicht zählt, mit Grund")
                Text(verbatim: "Die Diagnose")
                Text(verbatim: "Zeit, Ort und Art jedes Fotos")
                Text(verbatim: "Wie die Bildschirme geöffnet haben und die Filme gelaufen sind")
                Text(verbatim: "Dein Zuhause und was du an Reisen geändert hast")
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
        .knowsOwnerScreens(screens, model)
        .playsOwnerFilms(films, model)
    }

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
            Text(verbatim: "Verschlüsselt, \(last.bytes.formatted(.byteCount(style: .file))). Nach dem Teilen löscht Albumist ihn vom iPhone.")
        }
    }
}

/// The words of the page.
enum OwnerCheckText {
    static func step(_ stage: OwnerCheckWork.Stage) -> String {
        switch stage {
        case .reading: "Mediathek wird gelesen"
        case .rules: "Regeln werden geprüft"
        case .detection: "Reisen werden noch einmal gesucht"
        case .edits: "Bearbeiten wird an einer Kopie geprobt"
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
        ]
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
