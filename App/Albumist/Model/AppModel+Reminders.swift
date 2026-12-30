import Foundation
import AlbumistCore

/// The reminders of trips (A158, E30-126): which trips they are of, the user's choices about them, and the way from one into the app. The
/// rules are in the core (`TripReminders`, `ReminderSettings`, `TripReminderUpkeep`), tested on Linux.
extension AppModel {
    /// Where a notification, Siri, Shortcuts or a Spotlight result leads. What lies over the tabs closes first (`ArrivalGate`, Z483).
    enum Arrival: Hashable {
        case page(Route)
        /// A trip's reminder, or a trip asked for with Siri.
        case trip(TripReminderTarget)
        /// Its film too (`TripIntents.swift`).
        case film(TripReminderTarget)
    }

    /// A film asked for with Siri: its trip, and when the way there was free.
    struct AskedFilm: Hashable {
        var trip: AlbumistID
        var since = ContinuousClock.now
    }

    // MARK: The trips

    /// The days of the trips there are now, on the clocks of their photos, without those the user took out of them (Z598, B5: the start page
    /// said September, the reminder came on 30 August).
    private var daysOfTrips: [AlbumistID: ClosedRange<Int>] {
        var days: [AlbumistID: ClosedRange<Int>] = [:]
        for trip in proposals where trip.kind.area == .trips { days[trip.id] = self.days(of: trip) }
        return days
    }

    /// The trips there are, those set aside with "Nicht jetzt" too: the analysis suggests them no more (`AnalysisSnapshot.dismissed`), but the
    /// passport, the map and Siri still have them (E30-92, T1-F1; Z598, B8).
    var tripsWithThoseSetAside: [AlbumProposal] {
        var seen = Set<AlbumistID>()
        return (proposals.filter { $0.kind.area == .trips } + (snapshot?.dismissed ?? []).filter { $0.kind == .trip }).filter { seen.insert($0.id).inserted }
    }

    /// The trips are those of the photos now: made, and not being made anew.
    var knowsTrips: Bool { snapshot != nil && !suggestionsRebuilding && restoreFailed == nil }

    /// A trip the reminders and the start page's day of a trip may bring up: not set aside with "Nicht jetzt", not left out.
    func mayRemind(of trip: AlbumProposal, days: ClosedRange<Int>) -> Bool {
        decisions[trip.id] != .reject && settings.reminders.choice(for: trip.id, days: days, photos: photos(of: trip).count) == .mute
    }

    /// The trips to remind of, with how many of their photos are favourites (a walk over all their photos: off the main thread).
    private func tripsToRemindOf(today: Int) async -> [TripReminders.Trip] {
        let days = daysOfTrips, favorites = factsByID.favorites
        let trips = proposals.filter { trip in days[trip.id].map { mayRemind(of: trip, days: $0) } ?? false }
        // Albumist's sample photos make a trip to try the app with, none to remember.
        let samples = SamplePhotos.shared.arePresent ? facts : []
        let photos = Dictionary(trips.map { ($0.id, self.photos(of: $0)) }, uniquingKeysWith: { first, _ in first })
        // Asked only of the trips that may be told of as ready.
        let recent = (today - TripReady.age.upperBound)...today
        let oftenHere = Set(trips.filter { trip in days[trip.id].map { recent.contains($0.upperBound) } ?? false }
            .filter { recurringPlaceQuestion(for: $0) != nil }.map(\.id))
        return await Task.detached(priority: .utility) {
            let films = FilmTrips.analysed(samples)
            return trips.compactMap { trip in
                guard let days = days[trip.id], let photos = photos[trip.id], films.trip(trip.id)?.isSample != true else { return nil }
                return TripReminders.Trip(id: trip.id, days: days, photos: photos.count, favorites: photos.count { favorites.contains($0) },
                                          isOftenHere: oftenHere.contains(trip.id))
            }
        }.value
    }

    /// The trip that began on this day a year or more ago, with its full years, for the start page's big photo: of several the one the
    /// reminder takes (`TripReminders.ofToday`).
    func startAnniversaries(on date: Date, in zone: TimeZone = .current) -> [AlbumistID: Int] {
        let today = LocalTime.day(LocalTime.wallClock(date, in: zone))
        let days = daysOfTrips
        let trips = proposals.filter { trip in days[trip.id].map { mayRemind(of: trip, days: $0) } ?? false }
        let began = trips.filter { trip in days[trip.id].flatMap { TripAnniversary.years(of: $0, photos: photos(of: trip).count, today: today) } != nil }
        guard !began.isEmpty else { return [:] }
        // The favourites decide only between several, a day in years: then all trips are asked, whose turn it is hangs on them.
        let favorites = factsByID.favorites
        let asked = (began.count > 1 ? trips : began).compactMap { trip in
            let photos = photos(of: trip)
            return days[trip.id].map {
                TripReminders.Trip(id: trip.id, days: $0, photos: photos.count, favorites: began.count > 1 ? photos.count { favorites.contains($0) } : 0)
            }
        }
        return TripReminders.ofToday(asked, today: today).map { [$0.trip: $0.years] } ?? [:]
    }

    /// "Heute vor einem Jahr ging es los" on the trip's page: on the day and the days after it, for a trip the user wants to be reminded of.
    func reminderLine(for trip: AlbumProposal, on date: Date = .now) -> String? {
        guard trip.kind.area == .trips, let days = days(of: trip), mayRemind(of: trip, days: days),
              let since = TripAnniversary.recent(since: days.lowerBound, today: LocalTime.day(LocalTime.wallClock(date, in: .current))) else { return nil }
        return TripReminderWords.line(years: since.years, isToday: since.isToday)
    }

    // MARK: The choices

    /// What the trip's menus offer: "Nicht an diese Reise erinnern", or "Wieder an diese Reise erinnern"; nil for a trip that is never
    /// reminded of.
    func reminderChoice(for trip: AlbumProposal) -> TripReminderChoice? {
        guard trip.kind.area == .trips, let days = days(of: trip) else { return nil }
        return settings.reminders.choice(for: trip.id, days: days, photos: photos(of: trip).count)
    }

    func isLeftOut(_ trip: AlbumProposal) -> Bool {
        days(of: trip).map { settings.reminders.isMuted(trip.id, days: $0) } ?? false
    }

    func choose(_ choice: TripReminderChoice, for trip: AlbumProposal) {
        guard let days = days(of: trip) else { return }
        switch choice {
        case .mute:
            settings.reminders.mute(trip.id, days: days)
            // At once, not with the next plan two seconds later: the user may leave Albumist before that (Z621, E5).
            Task { await TripReminderNotifications.remove(of: trip.id) }
        case .unmute:
            settings.reminders.unmute(trip.id, days: days, others: daysOfTrips)
            TripReminderStore.shared.wantedAgain(trip.id, days: days)
        }
        saveSettings()
    }

    /// "Nicht an diese Reise erinnern" on the notification itself; iOS may have started Albumist for it without a screen.
    func leaveOut(_ target: TripReminderTarget) {
        TripReminderStore.shared.leftOut(target)
        // While Albumist still starts, the start takes it in (`remindersRead`), or the first look at the reminders after it.
        if phase == .ready { takeThoseLeftOut() }
    }

    private func takeThoseLeftOut() {
        let reminders = TripReminderStore.shared.withThoseLeftOut(settings.reminders, days: daysOfTrips)
        guard reminders != settings.reminders else { return }
        settings.reminders = reminders
        saveSettings()
    }

    /// The settings were read as they are stored, at the start: with the trips left out on a notification since; true when they are to be
    /// stored.
    func remindersRead() -> Bool {
        let store = TripReminderStore.shared, read = settings.reminders
        store.areStored(read)
        settings.reminders = store.withThoseLeftOut(read, days: [:])
        return settings.reminders != read
    }

    // MARK: The question on the start page

    enum ReminderCard: Equatable {
        case question
        case answered(TripReminderStore.Answer)
    }

    /// The card on the start page now. In UI runs only where a test asks for it: the page would change under every other one.
    func reminderCard(permission: FinishNotice.Permission?, isBusy: Bool) -> ReminderCard? {
        guard !UITestSupport.isRunning || UITestSupport.asksTripReminders else { return nil }
        if let answer = TripReminderStore.shared.answer { return .answered(answer) }
        guard analysedOnce, knowsTrips, settings.reminders.isOn != false else { return nil }
        let days = daysOfTrips
        let input = TripReminderQuestion.Input(
            isOn: settings.reminders.isOn, permission: permission,
            hasTrip: proposals.contains { trip in days[trip.id].map { mayRemind(of: trip, days: $0) } ?? false },
            filmPlayed: TripReminderStore.shared.filmPlayed || Purchases.shared.remainingFreeFilms < FreeFilmLedger.limit,
            isAnniversary: !startAnniversaries(on: .now).isEmpty, isBusy: isBusy)
        return TripReminderQuestion.asks(input) ? .question : nil
    }

    /// "Ja, erinnern": iOS asks, if it has not yet, and the card says what came of it. "Nein, danke" is for good (the settings have the switch).
    func answerReminders(_ isOn: Bool) async {
        guard TripReminderStore.shared.answer != .asking else { return }
        settings.reminders.isOn = isOn
        saveSettings()
        guard isOn else { return }
        TripReminderStore.shared.answered(.asking)
        let ask = FinishNotificationAsk.shared
        await ask.refresh()
        if ask.permission == .notAsked { await ask.ask(forFinish: false) }
        TripReminderStore.shared.answered(ask.permission == .allowed ? .promised : .denied)
    }

    // MARK: iOS's reminders

    /// iOS gets the reminders to come, or gives all of them back (`TripReminderUpkeep`).
    func keepReminders(_ input: TripReminderUpkeep.Input) async {
        let clock = LocalTime.wallClock(.now, in: .current), today = LocalTime.day(clock)
        let minute = Int(clock.timeIntervalSinceReferenceDate / 60) - today * 1_440
        switch TripReminderUpkeep.step(input) {
        case .leave:
            return
        case .clear:
            await TripReminderStore.shared.bring(today: today, minute: minute) { _ in [] }
        case .plan:
            takeThoseLeftOut()
            let trips = await tripsToRemindOf(today: today), photos = factsByID
            let home = await Task.detached(priority: .utility) { photos.photosAtHome() }.value
            // Another change since: the next call has it.
            guard !Task.isCancelled else { return }
            let calendar = "\(Calendar.current.identifier)"
            await TripReminderStore.shared.bring(today: today, minute: minute) { log in
                let plan = await Task.detached(priority: .utility) {
                    TripReminders.plan(trips, home: home, log: log, today: today, minute: minute)
                }.value
                return plan.map {
                    TripReminderNotice($0, title: TripReminderWords.title(of: $0), body: TripReminderWords.body(of: $0), calendar: calendar)
                }
            }
        }
    }

    /// At the end of a night run that went through: a trip that is over is told of on the next morning, also when Albumist was not opened
    /// since. iOS may have started the app for the run without a screen: its answer about notifications is asked for first. `isFresh`: the
    /// trips on screen are those of this run; else iOS keeps what it has.
    func keepRemindersAtNight(isFresh: Bool) async {
        guard TripReminderKeeper.isAllowed, phase == .ready, settings.reminders.isOn == true else { return }
        let ask = FinishNotificationAsk.shared
        await ask.refresh()
        await keepReminders(TripReminderUpkeep.Input(isOn: settings.reminders.isOn, permission: ask.permission, hasPhotoAccess: access.canRead,
                                                     knowsTrips: knowsTrips && isFresh))
    }

    /// For the diagnosis: only the switch, numbers and how far away the next one is.
    var reminderReport: String {
        let isOn = settings.reminders.isOn.map { $0 ? "on" : "off" } ?? "not asked"
        let permission = FinishNotificationAsk.shared.permission.map { "\($0)" } ?? "?"
        let today = LocalTime.day(LocalTime.wallClock(.now, in: .current))
        return "trip reminders \(isOn), notifications \(permission), trips left out \(settings.reminders.muted.count), "
            + TripReminderStore.shared.summary(today: today)
    }

    // MARK: The way into the app

    /// The trip a reminder, a shortcut or a search result is of, as it is now. One made before the user took its first days out of it is found
    /// by all its photos.
    func trip(of target: TripReminderTarget) -> AlbumistID? {
        let trips = tripsWithThoseSetAside, whole = factsByID.tripDays
        var days: [AlbumistID: ClosedRange<Int>] = [:]
        for trip in trips { days[trip.id] = self.days(of: trip) }
        return target.found(among: days) ?? target.found(among: whole.filter { days[$0.key] != nil })
    }
}

extension AppMessage {
    /// A reminder's trip is gone: its photos were deleted since.
    static var tripGone: AppMessage {
        AppMessage(title: String(localized: "Reise nicht gefunden"), text: String(localized: "Diese Reise ist nicht mehr in deinen Fotos."))
    }
}
