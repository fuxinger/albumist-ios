#if ALBUMIST_OWNER
import SwiftUI
import UniformTypeIdentifiers
import AlbumistCore

/// The part of the big self-test's page that checks other people's libraries (`OwnerStrangersStore`, A243). It names no person and no place, and it
/// shows no picture.
struct OwnerStrangersSection: View {
    @Environment(AppModel.self) private var model
    var store: OwnerStrangersStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var picks = false
    @State private var asksToRemove = false

    var body: some View {
        Section {
            content
            if let problem = store.problem {
                Text(verbatim: OwnerStrangersText.problem(problem)).foregroundStyle(.noteText)
                    .accessibilityIdentifier("ownerCheck.strangersProblem")
            }
            if store.state != .none, !store.isRunning, !store.isSending { away }
        } header: {
            Text(verbatim: "Fremde Mediathek")
        } footer: {
            Text(verbatim: OwnerStrangersText.about(store.state, sends: store.inbox != nil, staysOpen: store.staysOpen, sent: store.sent))
        }
        .task { await store.looks() }
        .onChange(of: scenePhase) { if scenePhase == .active { store.cameBack() } }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .none:
            Button { picks = true } label: { Text(verbatim: "Liste auswählen") }
                .accessibilityIdentifier("ownerCheck.strangersList")
                .fileImporter(isPresented: $picks, allowedContentTypes: [.json]) { picked in
                    guard case .success(let place) = picked else { return }
                    Task { await store.opens(place) }
                }
        case .ready:
            if let size = store.size {
                LabeledContent { Text(verbatim: size.photos.formatted()) } label: { Text(verbatim: "Fotos von \(OwnerStrangersText.people(size.people))") }
                if size.answered > 0 { LabeledContent { Text(verbatim: size.answered.formatted()) } label: { Text(verbatim: "Davon geprüft") } }
                LabeledContent { Text(verbatim: OwnerStrangersText.megabytes(size.bytesLeft)) } label: { Text(verbatim: "Lädt über WLAN") }
                Button { store.start(model) } label: { Text(verbatim: OwnerStrangersText.start(size, sends: store.inbox != nil)) }
                    .accessibilityIdentifier("ownerCheck.strangersStart")
            } else {
                Text(verbatim: "Die Liste wird gelesen …")
            }
        case .asking, .working:
            ProgressView(value: store.fraction) { Text(verbatim: OwnerStrangersText.now(store.state, store.size, pace: store.pace)) }
                .accessibilityIdentifier("ownerCheck.strangersProgress")
            Button { store.pause() } label: { Text(verbatim: "Pause") }
                .accessibilityIdentifier("ownerCheck.strangersPause")
        case .finished:
            if store.isSending {
                Text(verbatim: "Das Ergebnis wird gesendet …")
            } else {
                if store.inbox != nil {
                    Button { Task { await store.send() } } label: { Text(verbatim: "Ergebnis senden") }
                        .accessibilityIdentifier("ownerCheck.strangersSend")
                }
                Button {
                    guard let archive = store.archive() else { return }
                    OwnerReportSheet.present(archive) { store.shared(handedOn: $0) }
                } label: {
                    Label {
                        Text(verbatim: store.isShared ? "Ergebnis noch einmal teilen" : "Ergebnis teilen")
                    } icon: { Image(systemName: "square.and.arrow.up") }
                }
                .accessibilityIdentifier("ownerCheck.strangersShare")
            }
        }
    }

    private var away: some View {
        Button(role: .destructive) { asksToRemove = true } label: { Text(verbatim: "Wegräumen") }
            .accessibilityIdentifier("ownerCheck.strangersRemove")
            .confirmationDialog(Text(verbatim: "Alles dazu wegräumen?"), isPresented: $asksToRemove, titleVisibility: .visible) {
                Button(role: .destructive) { Task { await store.remove() } } label: { Text(verbatim: "Wegräumen") }
                Button(role: .cancel) {} label: { Text(verbatim: "Abbrechen") }
            } message: {
                Text(verbatim: store.state == .finished ? "Liste, Antworten und Ergebnis gehen vom iPhone. Tu das erst, wenn das Ergebnis angekommen ist."
                     : "Die Liste und alle Antworten bis hierher gehen vom iPhone. Deine eigenen Fotos betrifft das nicht.")
            }
    }
}

extension OwnerStrangersStore {
    /// The file he picked: it is read where it lies, and nothing else there.
    func opens(_ place: URL) async {
        let data = await Task.detached(priority: .userInitiated) { () -> Data? in
            let mayRead = place.startAccessingSecurityScopedResource()
            defer { if mayRead { place.stopAccessingSecurityScopedResource() } }
            return OwnerStrangers.file(place)
        }.value
        await take(data ?? Data())
    }
}

/// Its words.
enum OwnerStrangersText {
    static func people(_ count: Int) -> String { count == 1 ? "einem Menschen" : "\(count.formatted()) Menschen" }
    static func megabytes(_ bytes: Int) -> String { bytes.formatted(.byteCount(style: .file)) }

    static func start(_ size: OwnerStrangersStore.Size, sends: Bool) -> String {
        if size.left == 0 { return "Fertig rechnen" + (sends ? " und senden" : "") }
        let what = size.answered == 0 ? "Prüfen" : size.left == 1 ? "Weiter mit dem letzten Foto" : "Weiter mit den restlichen \(size.left.formatted()) Fotos"
        return what + (sends && size.answered == 0 ? " und senden" : "")
    }

    static func about(_ state: OwnerStrangersStore.State, sends: Bool, staysOpen: Bool, sent: Date?) -> String {
        let onlyThere = "Nichts davon kommt in deine Mediathek, deinen Pass oder deine Zahlen, und kein Bild wird gezeigt."
        switch state {
        case .none:
            return (sent.map { "Angekommen am \($0.formatted(date: .abbreviated, time: .shortened)), alles ist weggeräumt. " } ?? "")
                + "Prüft Fotos anderer Menschen, die sie frei veröffentlicht haben, auf deinem iPhone, als wären es deine. Dafür brauchst du die Liste aus "
                + "deinem Projekt. " + onlyThere
        case .ready:
            return "Lädt ein paar Bilder nach dem anderen, fragt dein iPhone, was darauf ist, und behält nur die Antworten, zusammen wenige Megabyte. "
                + "Mehr als \(OwnerStrangersWait.mostOnBattery.formatted()) Fotos nur am Ladegerät. "
                + "Geht nach einer Pause dort weiter, wo es war, auch nachts von selbst. "
                + (sends ? "Das Ergebnis wird am Ende verschlüsselt an dein Projekt gesendet. " : "") + onlyThere
        case .asking, .working:
            return (staysOpen ? "Läuft, solange Albumist offen ist, und nachts am Ladegerät weiter. " : "Läuft auch weiter, wenn du Albumist verlässt. ")
                + "Deine eigenen Fotos gehen immer vor. " + onlyThere
        case .finished:
            return "Das Ergebnis ist verschlüsselt und enthält keine Bilder und nichts von dir. "
                + (sends ? "Sobald es angekommen ist, räumt Albumist alles weg." : "Räum es weg, wenn es angekommen ist.")
                + " Die Datei mit der Liste löschst du selbst in „Dateien“."
        }
    }

    static func now(_ state: OwnerStrangersStore.State, _ size: OwnerStrangersStore.Size?, pace: Double?) -> String {
        switch state {
        case .asking(let wait?), .working(_, let wait?): return short(state, size) + "\n" + waiting(for: wait)
        case .none, .ready, .asking, .working, .finished: break
        }
        guard case .asking = state, let size else { return short(state, size) }
        guard let pace, pace >= 1 else { return short(state, size) }
        return short(state, size) + "\nNoch etwa \(OwnerFilmsText.length(Double(size.left) / pace * 60))"
    }

    /// Also on the Lock Screen.
    static func short(_ state: OwnerStrangersStore.State, _ size: OwnerStrangersStore.Size?) -> String {
        switch state {
        case .working: "Reisen und Alben werden ausgerechnet"
        case .finished: "Fertig"
        case .none, .ready, .asking: size.map { "\($0.answered.formatted()) von \($0.photos.formatted()) Fotos" } ?? "Es geht gleich los"
        }
    }

    static func waiting(for wait: OwnerStrangersWait) -> String {
        switch wait {
        case .ownPhotos: "Wartet, bis deine eigenen Fotos fertig sind."
        case .selfTest: "Wartet, bis der große Selbsttest fertig ist."
        case .lowPowerMode: "Wartet: Der Stromsparmodus ist an."
        case .warmth: "Wartet, bis dein iPhone abkühlt."
        case .memory: "Der Speicher ist fast voll. Schließ Albumist ganz und öffne es neu, dann geht es hier weiter."
        case .power: "Wartet auf das Ladegerät."
        case .battery: "Wartet: Der Akku ist zu leer."
        case .wifi: "Wartet auf WLAN."
        case .behind: "Geht weiter, sobald Albumist offen ist."
        }
    }

    static func problem(_ problem: OwnerStrangersStore.Problem) -> String {
        switch problem {
        case .list(.unreadable): "Das ist keine Liste für diese Prüfung."
        case .list(.over): "Die Zeit dieser Liste ist um. Du bekommst eine neue."
        case .list(.notSafe), .list(.faulty): "Die Liste ist beschädigt. Du bekommst eine neue."
        case .offline: "Das Internet hat eine Weile nicht geantwortet. Es ist nichts verloren, versuche es später noch einmal."
        case .refused: "Die Bilder sind dort nicht mehr so, wie die Liste sagt. Du bekommst eine neue."
        case .noAnswers: "Die Bilderkennung deines iPhones antwortet gerade nicht. Starte das iPhone neu und mach dann weiter."
        case .inbox: "Das Postfach hat das Ergebnis nicht angenommen. Teile es stattdessen."
        case .noSpace: "Auf deinem iPhone ist kein Platz mehr. Mach etwas frei und dann weiter."
        case .somethingElse: "Das hat nicht geklappt. Es ist nichts verloren, versuche es noch einmal."
        }
    }
}
#endif
