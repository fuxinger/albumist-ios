import AppIntents
import AlbumistCore
import AlbumistMap

// "Siri, spiel meinen Film aus Italien" (A217, E30-151, Fuchs 24.12.2026). Which trip is meant, when Siri asks and why nothing opens is decided
// in the core (`TripVoice`, tested on Linux); here it is asked, said and opened. Siri works in the background until the trip is clear, so
// her questions stand over whatever is on the screen, and only then Albumist comes to the front: through `AppModel.arrival`, as from a
// notification. The film goes through the one gate of the free films on the trip's page (`TripPageFilm`).
//
// The iPhone has to be unlocked for all of them: the names of trips are nothing for the lock screen.

/// "Spiel meinen Film aus Italien".
struct PlayCountryFilmIntent: AppIntent {
    static let title: LocalizedStringResource = "Film aus einem Land abspielen"
    static let description = IntentDescription("Spielt den Film deiner Reise in ein Land. Warst du dort mehrmals, wählst du die Reise aus.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Land", requestValueDialog: "Aus welchem Land?")
    var country: CountryEntity

    /// The answer to "Welche Reise?".
    @Parameter(title: "Reise")
    var trip: TripEntity?

    static var parameterSummary: some ParameterSummary { Summary("Film aus \(\.$country) abspielen") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await TripVoiceRun.open(trip, or: .country(country.id), film: true, by: self) { try await $trip.which(of: $0) }
        return .result()
    }
}

/// "Spiel einen Reisefilm": Siri asks which trip.
struct PlayTripFilmIntent: AppIntent {
    static let title: LocalizedStringResource = "Film einer Reise abspielen"
    static let description = IntentDescription("Spielt eine deiner Reisen als Film.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Reise")
    var trip: TripEntity?

    static var parameterSummary: some ParameterSummary { Summary("Film von \(\.$trip) abspielen") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await TripVoiceRun.open(trip, or: .any, film: true, by: self) { try await $trip.which(of: $0) }
        return .result()
    }
}

/// "Spiel meinen letzten Film": the newest trip that plays as a film.
struct PlayLatestFilmIntent: AppIntent {
    static let title: LocalizedStringResource = "Neuesten Film abspielen"
    static let description = IntentDescription("Spielt den Film deiner letzten Reise.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult {
        try await TripVoiceRun.open(nil, or: .latest, film: true, by: self) { _ in nil }
        return .result()
    }
}

/// "Zeig meine Reise nach Italien".
struct ShowCountryTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Reise in ein Land zeigen"
    static let description = IntentDescription("Zeigt deine Reise in ein Land. Warst du dort mehrmals, wählst du die Reise aus.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Land", requestValueDialog: "In welches Land?")
    var country: CountryEntity

    /// The answer to "Welche Reise?".
    @Parameter(title: "Reise")
    var trip: TripEntity?

    static var parameterSummary: some ParameterSummary { Summary("Reise nach \(\.$country) zeigen") }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await TripVoiceRun.open(trip, or: .country(country.id), film: false, by: self) { try await $trip.which(of: $0) }
        return .result()
    }
}

/// "Zeig meine letzte Reise".
struct ShowLatestTripIntent: AppIntent {
    static let title: LocalizedStringResource = "Letzte Reise zeigen"
    static let description = IntentDescription("Zeigt deine letzte Reise in Albumist.")
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult {
        try await TripVoiceRun.open(nil, or: .latest, film: false, by: self) { _ in nil }
        return .result()
    }
}

/// Opens one trip. Also runs when a trip is tapped in Spotlight; one that is gone meanwhile is said in Albumist (`ArrivalGate`).
struct OpenTripIntent: OpenIntent {
    static let title: LocalizedStringResource = "Reise öffnen"
    static let description = IntentDescription("Öffnet eine deiner Reisen in Albumist.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Reise")
    var target: TripEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let trip = target.target else { return .result() }
        TripVoiceStore.shared.opened(film: false)
        AppModel.shared.arrival = .trip(trip)
        return .result()
    }
}

// MARK: - The way

private extension IntentParameter where Value == TripEntity? {
    /// "Welche Reise?": among these, with their time and their photos; nil: by its name (`TripQuery`).
    func which(of trips: [TripEntity]?) async throws -> TripEntity? {
        guard let trips else { return try await requestValue("Welche Reise?") }
        return try await requestDisambiguation(among: trips, dialog: "Welche Reise?")
    }
}

@MainActor
private enum TripVoiceRun {
    /// - Parameters:
    ///   - trip: the one picked in the shortcut; without one it is `wish`.
    ///   - ask: Siri's question, of these trips or for a name; its answer.
    static func open(_ trip: TripEntity?, or wish: TripWish, film: Bool, by intent: some AppIntent,
                     ask: ([TripEntity]?) async throws -> TripEntity?) async throws {
        let films = await prepare(film: film)
        var wish = trip.map(picked) ?? wish
        // A picked trip opens or is refused, so she asks once.
        while true {
            switch TripVoice.step(for: wish, film: film, input(films: films)) {
            case .refuse(let refusal):
                TripVoiceStore.shared.refused(refusal)
                throw TripVoiceRefusal(refusal: refusal)
            case .ask(let trips):
                wish = picked(try await ask(trips.map { TripEntity($0) }))
            case .askForName:
                wish = picked(try await ask(nil))
            case .go(let trip):
                if film { try await askForFreeFilm(trip, by: intent) }
                if intent.systemContext.currentMode == .background { try await intent.continueInForeground(alwaysConfirm: false) }
                let target = TripReminderTarget(trip: trip.id, firstDay: trip.days.lowerBound)
                TripVoiceStore.shared.opened(film: film)
                AppModel.shared.arrival = film ? .film(target) : .trip(target)
                return
            }
        }
    }

    private static func picked(_ trip: TripEntity?) -> TripWish { .trip(trip?.target.flatMap(AppModel.shared.trip(of:))) }

    /// Albumist may have been started only for this. The trips that play as a film, once they are known; nil: not within ten seconds, which a
    /// first look at a very large library takes, and Siri does not wait longer. The trip's page then finds out.
    private static func prepare(film: Bool) async -> Set<AlbumistID>? {
        guard let model = await IntentData.readyModel(), film else { return nil }
        let key = model.startTravelKey, end = ContinuousClock.now.advanced(by: .seconds(10))
        guard key.analysedOnce, key.online else { return nil }
        Task { await model.travel.load(model, for: key) }
        while model.travel.films(for: key) == nil, ContinuousClock.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        return model.travel.films(for: key)
    }

    private static func input(films: Set<AlbumistID>?) -> TripVoice.Input {
        let model = AppModel.shared
        return TripVoice.Input(isSetUp: model.phase == .ready || model.phase == .noAccess, access: model.access, analysedOnce: model.analysedOnce,
                               knowsTrips: model.knowsTrips, mapIsOn: model.settings.privacy.allowOnlineGeocoding, films: films,
                               trips: model.phase == .ready ? IntentData.trips(model) : [])
    }

    /// A film that would take one of the free films plays only after a yes; "no" ends the shortcut here (`requestConfirmation` throws). The
    /// gate on the trip's page decides again, and there the purchase sheet comes if it is locked: nothing here lets a film through.
    private static func askForFreeFilm(_ trip: SpokenTrip, by intent: some AppIntent) async throws {
        let purchases = Purchases.shared
        // Asked with Albumist closed, no window has started it yet, and every buyer looks locked (Z597).
        purchases.start()
        await purchases.ready()
        let decision = AppModel.shared.travel.freeFilm(trip.id).map { purchases.filmDecision($0.trip, in: $0.trips) }
        let step = TripVoice.step(beforeFilm: decision, knowsPurchase: purchases.purchaseState != .unknown, left: purchases.remainingFreeFilms)
        guard case .ask(let left) = step else { return }
        try await intent.requestConfirmation(actionName: .play, dialog: left == 1
            ? "Du hast noch einen kostenlosen Film. Soll ich ihn für „\(trip.title)“ nehmen?"
            : "Du hast noch \(left) kostenlose Filme. Soll ich einen davon für „\(trip.title)“ nehmen?")
    }
}

/// Why nothing opens, as Siri says it.
struct TripVoiceRefusal: Error, CustomLocalizedStringResourceConvertible {
    var refusal: TripVoice.Refusal

    var localizedStringResource: LocalizedStringResource {
        switch refusal {
        case .notSetUp: "Öffne zuerst die App Albumist, dort geht es weiter."
        case .noAccess: "Albumist darf deine Fotos nicht sehen. Das änderst du in den Einstellungen des iPhones."
        case .filmNeedsFullAccess: "Für Filme braucht Albumist Zugriff auf alle deine Fotos."
        case .filmNeedsTheMap: "Für Filme braucht Albumist „Orte online genauer bestimmen“. Du schaltest es in den Einstellungen von Albumist ein."
        case .notAnalysed: "Albumist hat deine Fotos noch nicht ganz durchgesehen. Öffne die App, dann geht es weiter."
        case .tripsAreBeingMade: "Albumist stellt deine Reisen gerade neu zusammen. Versuch es gleich noch einmal."
        case .noTrips: "Albumist hat in deinen Fotos noch keine Reise gefunden."
        case .noTripTo(let country): "Albumist findet keine Reise mit dem Ziel \(AtlasStyle.countryName(country))."
        case .tripIsGone: "Diese Reise ist nicht mehr in deinen Fotos."
        case .noFilm(let title): "Von „\(title)“ gibt es keinen Film. Dafür braucht eine Reise mehrere Fotos von mindestens zwei Orten."
        case .noFilms: "Von diesen Reisen gibt es noch keinen Film. Dafür braucht eine Reise mehrere Fotos von mindestens zwei Orten."
        }
    }
}
