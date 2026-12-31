#if ALBUMIST_OWNER
import SwiftUI
import UniformTypeIdentifiers
import AlbumistMap

/// The settings' row of the own world (A244), only in Fuchs' own builds (`OwnWorldStore`). Its words are German and stand here, not in the
/// catalog of the app's texts: nobody else ever reads them.
struct OwnWorldSection: View {
    @State private var store = OwnWorldStore.shared

    var body: some View {
        if OwnWorldStore.isOffered {
            Section {
                NavigationLink {
                    OwnWorldPage(store: store)
                } label: {
                    Label { Text(verbatim: "Eigene Landschaft im Film") } icon: { Image(systemName: "mountain.2") }
                }
                .accessibilityIdentifier("settings.ownWorld")
            } footer: {
                Text(verbatim: "Ein Beispielfilm über unserer eigenen Landschaft statt über Apples Karte. Nur in deinen eigenen Builds.")
            }
        }
    }
}

/// The sample film over the page; a tap that leads elsewhere closes it, as every film (`OpenCovers`).
private struct OwnWorldFilm: View {
    var request: FilmRequest
    var onClose: () -> Void
    var onAgain: () -> Void

    var body: some View {
        TripFlightView(request: request, onClose: onClose, onAgain: onAgain)
            .id(request.id)
            .closesForArrival(close: onClose)
    }
}

/// The landscape's file, the ground under the film, and the film.
struct OwnWorldPage: View {
    var store: OwnWorldStore
    @State private var picks = false
    @State private var removes = false
    @State private var isStarting = false
    @State private var playing: FilmRequest?

    var body: some View {
        List {
            landscape
            ground
            Section {
                Button { play() } label: { Label { Text(verbatim: "Film abspielen") } icon: { Image(systemName: "play.fill") } }
                    .disabled(isStarting || store.isLoading)
                    .accessibilityIdentifier("ownWorld.play")
            } footer: {
                Text(verbatim: OwnWorldText.trip(store.package))
            }
            if let package = store.package { sources(package) }
        }
        .onPageGround()
        .navigationTitle(Text(verbatim: "Eigene Landschaft"))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("ownWorld.page")
        .task { await store.prepare() }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let file): Task { await store.load(file) }
            case .failure: store.couldNotPick()
            }
        }
        .fullScreenCover(item: $playing) { request in
            OwnWorldFilm(request: request, onClose: { playing = nil }, onAgain: { play() })
        }
    }

    private var landscape: some View {
        Section {
            if let package = store.package {
                LabeledContent { Text(verbatim: package.number.map(String.init) ?? "ohne Nummer") } label: { Text(verbatim: "Fassung") }
                    .accessibilityIdentifier("ownWorld.edition")
                if let place = package.place { LabeledContent { Text(verbatim: place) } label: { Text(verbatim: "Ort") } }
                LabeledContent { Text(verbatim: package.bytes.formatted(.byteCount(style: .file))) } label: { Text(verbatim: "Größe") }
            }
            if store.isLoading {
                HStack(spacing: Theme.Spacing.s) {
                    ProgressView().accessibilityHidden(true)
                    Text(verbatim: "Wird geprüft und geladen")
                }
                .accessibilityElement(children: .combine)
            } else {
                Button { picks = true } label: { Text(verbatim: store.package == nil ? "Landschaft laden" : "Andere Fassung laden") }
                    .accessibilityIdentifier("ownWorld.load")
                if store.package != nil {
                    Button(role: .destructive) { removes = true } label: { Text(verbatim: "Landschaft entfernen") }
                        .accessibilityIdentifier("ownWorld.remove")
                        .confirmationDialog(Text(verbatim: "Landschaft vom iPhone entfernen?"), isPresented: $removes, titleVisibility: .visible) {
                            Button(role: .destructive) { store.remove() } label: { Text(verbatim: "Entfernen") }
                        }
                }
            }
            if let problem = store.problem {
                Text(verbatim: OwnWorldText.problem(problem, keepsOld: store.package != nil))
                    .foregroundStyle(.noteText)
                    .accessibilityIdentifier("ownWorld.problem")
            }
        } header: {
            Text(verbatim: "Landschaft")
        } footer: {
            Text(verbatim: "Du bekommst sie als eine Datei. Lege sie in „Dateien“ ab und wähle sie hier aus. Albumist prüft sie, bevor es sie benutzt.")
        }
    }

    private var ground: some View {
        Section {
            ForEach(OwnWorldLook.allCases, id: \.self) { look in
                Button { store.chosen = look } label: {
                    HStack {
                        Text(verbatim: OwnWorldText.name(look)).foregroundStyle(store.canShow(look) ? .primary : .secondary)
                        Spacer()
                        if store.look == look { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityHidden(true) }
                    }
                    .contentShape(.rect)
                }
                .disabled(!store.canShow(look))
                .accessibilityAddTraits(store.look == look ? .isSelected : [])
                .accessibilityIdentifier("ownWorld.look.\(look.rawValue)")
            }
        } header: {
            Text(verbatim: "Boden unter dem Film")
        } footer: {
            Text(verbatim: OwnWorldText.looks(store))
        }
    }

    private func sources(_ package: OwnWorldPackage) -> some View {
        Section {
            ForEach(package.sources, id: \.self) { Text(verbatim: $0) }
            ForEach(package.photos, id: \.self) { photo in
                if let address = URL(string: photo.from), address.scheme == "https" {
                    Link(destination: address) { Text(verbatim: photo.line) }
                } else {
                    Text(verbatim: photo.line)
                }
            }
        } header: {
            Text(verbatim: "Quellen")
        }
        .font(.footnote)
    }

    private func play() {
        guard !isStarting else { return }
        isStarting = true
        let shown = playing?.id
        Task {
            let film = await store.film()
            // „Nochmal“ and then „Fertig“ while the photos load: the film stays closed (Z823).
            if playing?.id == shown { playing = film }
            isStarting = false
        }
    }
}

/// The words of the page.
enum OwnWorldText {
    static func name(_ look: OwnWorldLook) -> String {
        switch look {
        case .apple: "Apples Karte"
        case .own: "Unsere Landschaft"
        case .wide: "Unsere Landschaft, weiter Blick"
        }
    }

    @MainActor
    static func looks(_ store: OwnWorldStore) -> String {
        if store.package == nil { return "Unsere Landschaft geht erst, wenn du sie geladen hast." }
        if !store.canShow(.wide) { return "Der weite Blick kommt mit einer späteren Fassung der Landschaft." }
        return "Gilt für den nächsten Film. Klappt unsere Landschaft nicht, spielt der Film über Apples Karte."
    }

    static func trip(_ package: OwnWorldPackage?) -> String {
        "Eine erfundene Reise nach \(package?.place ?? "Bora Bora") mit \((package?.trip ?? .sample).places.count) Orten. "
            + "Wie es lief, steht danach in der Diagnose."
    }

    static func problem(_ problem: OwnWorldShelf.Problem, keepsOld: Bool) -> String {
        let why = switch problem {
        case .archive(.cutOff): "Die Datei ist nicht vollständig. Lade sie noch einmal herunter."
        case .archive(.damaged): "Die Datei ist beschädigt. Lade sie noch einmal herunter."
        case .archive, .noWorld: "Das ist nicht die Datei mit der Landschaft."
        case .notStored: "Die Datei ließ sich nicht laden. Ist genug Platz auf dem iPhone frei?"
        }
        return why + (keepsOld ? " Die bisherige Fassung bleibt." : " Der Film spielt über Apples Karte.")
    }
}
#endif
