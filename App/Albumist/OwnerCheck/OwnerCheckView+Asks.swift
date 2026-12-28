#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore

/// The parts of the self-test's page that need him: the short questions, and the tap for real albums.

/// One question at a time, after a pass: what no test can tell.
struct OwnerQuestionsSection: View {
    @Environment(AppModel.self) private var model
    var store: OwnerCheckStore
    /// The build the last pass looked at: the questions come after it.
    var build: String

    var body: some View {
        let questions = build == AppInfo.version ? store.questions(model) : []
        if let question = questions.first {
            Section {
                Text(verbatim: OwnerAsksText.words(question, of: question.trip.flatMap { id in model.proposals.first { $0.id.rawValue == id } }))
                Button { store.answer(question, true, model) } label: { Text(verbatim: "Stimmt") }
                    .accessibilityIdentifier("ownerCheck.right")
                Button { store.answer(question, false, model) } label: { Text(verbatim: "Stimmt nicht") }
                    .accessibilityIdentifier("ownerCheck.wrong")
            } header: {
                Text(verbatim: questions.count == 1 ? "Die letzte kurze Frage" : "Noch \(questions.count.formatted()) kurze Fragen")
            } footer: {
                Text(verbatim: "Das kann kein Test wissen. Nach der letzten Antwort prüft Albumist kurz, und deine Antworten gehen mit.")
            }
            .accessibilityIdentifier("ownerCheck.questions")
        }
    }
}

/// Real albums in Photos, only after his tap and his yes.
struct OwnerAlbumsSection: View {
    @Environment(AppModel.self) private var model
    @State private var asks = false
    var albums: OwnerAlbums
    /// A pass or a report on its way: not beside it.
    var isBusy: Bool

    var body: some View {
        if model.analysedOnce {
            Section {
                switch albums.state {
                case .running: ProgressView { Text(verbatim: "Testalben werden angelegt, geprüft und wieder entfernt") }
                case .tidying: ProgressView { Text(verbatim: "Testalben werden entfernt") }
                case .resting: buttons
                }
                if let last = albums.last {
                    LabeledContent { Text(verbatim: OwnerAsksText.result(last)) } label: { Text(verbatim: "Zuletzt") }
                }
            } header: {
                Text(verbatim: "Echte Alben")
            } footer: {
                Text(verbatim: OwnerAsksText.aboutAlbums(isLeft: albums.last?.isLeft == true, isUnreadable: albums.isUnreadable))
            }
            .task { await albums.look(model) }
        }
    }

    @ViewBuilder private var buttons: some View {
        if albums.last?.isLeft == true {
            Button { Task { await albums.tidyUp(model) } } label: { Text(verbatim: "Testalben entfernen") }
                .disabled(isBusy || !albums.canStart(model))
                .accessibilityIdentifier("ownerCheck.albumsTidyUp")
        }
        Button { asks = true } label: { Text(verbatim: "Mit echten Alben prüfen") }
            .disabled(isBusy || !albums.canStart(model))
            .accessibilityIdentifier("ownerCheck.albums")
            .confirmationDialog(Text(verbatim: "Testalben anlegen?"), isPresented: $asks, titleVisibility: .visible) {
                Button { Task { await albums.run(model) } } label: { Text(verbatim: "Anlegen und wieder entfernen") }
                Button(role: .cancel) {} label: { Text(verbatim: "Abbrechen") }
            } message: {
                Text(verbatim: OwnerAsksText.beforeAlbums)
            }
    }
}

/// Their words.
enum OwnerAsksText {
    static func words(_ question: OwnerQuestion, of trip: AlbumProposal?) -> String {
        switch question.kind {
        case .sound: "Der Ton passt zu den Filmen."
        case .beauty: "Die Filme sehen schön aus. Ich würde einen herzeigen."
        case .siri: "Siri versteht „Spiel meinen letzten Film in Albumist“."
        case .trip:
            trip.map { trip in
                let when = trip.dateRange.map { ($0.start..<max($0.end, $0.start)).formatted(date: .abbreviated, time: .omitted) }
                return "„\(trip.title)“\(when.map { " (\($0))" } ?? "") war wirklich eine Reise."
            } ?? "Diese Reise war wirklich eine."
        }
    }

    static func aboutAlbums(isLeft: Bool, isUnreadable: Bool) -> String {
        let byHand = "lösche den Ordner „\(OwnerAlbumTrial.folder)“ in Fotos. Nimm vorher heraus, was du selbst hineingelegt hast. Deine Fotos bleiben."
        if isUnreadable { return "Albumist kann nicht nachsehen, ob noch Testalben da sind. Ist der Ordner da: " + byHand }
        if isLeft { return "Gehen die Testalben so nicht weg, versuche es in zehn Minuten noch einmal oder " + byHand }
        return "Legt in Fotos den Ordner „\(OwnerAlbumTrial.folder)“ mit bis zu drei Alben an, prüft sie, entfernt alles wieder und prüft noch einmal. "
            + "Deine Fotos und deine anderen Alben bleiben, wie sie sind. Läuft nie von selbst."
    }

    static let beforeAlbums = "Darin liegen einige Fotos aus deinen Reisen, nur als Verweis. Danach fragt iOS, ob Albumist die Testalben löschen "
        + "darf: Tippe auf „Löschen“. Kein Foto wird gelöscht."

    static func result(_ last: OwnerAlbumTrial.Outcome) -> String {
        if last.isLeft { return "Testalben sind noch da" }
        if last.isSound { return "alles in Ordnung" }
        return switch last.end {
        case .noTrips: "keine Reise da"
        case .noAccess: "Fotos erlaubt es nicht"
        case .nameTaken: "Ordner „\(OwnerAlbumTrial.folder)“ gibt es schon, bitte zuerst in Fotos umbenennen oder löschen"
        case .whole, .leftBehind, .unsafePlan, .stopped: "Fehler gefunden"
        }
    }
}
#endif
