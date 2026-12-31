import Foundation

/// The period of a suggestion's photos for the name of its new album, for when an album has the suggestion's own name already
/// and is not its album (Fuchs 17.12.2026, E30-90 point 16 with E30-92 T3-F2 and T3-F3): a trip gets its days in place of its
/// month („Lissabon, 10.–12. Mai 2024“), everything else its months within one year („Rom, Mai–August 2024“), otherwise its
/// years („Rom 2024–2025“).
public struct TitleDates: Hashable, Sendable, Codable {
    /// How the title ends when it says a period itself: the endings take its place. Nil: they follow the title.
    public var replaces: String?
    /// With their separators, the wanted one first, then finer ones for when a name with it is taken too.
    public var endings: [String]

    public init(replaces: String? = nil, endings: [String]) {
        self.replaces = replaces
        self.endings = endings
    }

    /// `title` with each ending; none when it no longer ends with the period to replace.
    func names(for title: String) -> [String] {
        guard let replaces else { return endings.map { Self.name(title, ending: $0) } }
        guard title.hasSuffix(replaces) else { return [] }
        return endings.map { Self.name(String(title.dropLast(replaces.count)), ending: $0) }
    }

    /// A long title gives way, never its ending: cut off, two names would be the same again.
    static func name(_ title: String, ending: String) -> String {
        AlbumTitle.sanitize(String(title.prefix(max(0, AlbumTitle.maxLength - ending.count))) + ending)
    }
}

extension AlbumProposal {
    /// The name of a new album for this suggestion where the user gave none: its title, unless an album has that name already
    /// (`isTaken`, asked with `AlbumTitle.normalized`; any album in any folder, E30-92 T3-F4 and T3-F5). Then the title with its
    /// period, the first of `titleDates` that is free; a number in brackets where all are taken or the title says its period as
    /// finely as it can („Rom, 4. Mai 2024 (2)“). So no album Albumist names has the name of another one. The card
    /// (`ProposalOutcome`) and the plan (`OrganizationPlanner`) both ask here.
    public func newAlbumTitle(isTaken: (String) -> Bool) -> String {
        let own = AlbumTitle.sanitize(title)
        guard isTaken(AlbumTitle.normalized(own)) else { return own }
        let dated = titleDates?.names(for: title) ?? []
        if let free = dated.first(where: { !isTaken(AlbumTitle.normalized($0)) }) { return free }
        var number = 2
        while isTaken(AlbumTitle.normalized(TitleDates.name(dated.first ?? own, ending: " (\(number))"))) { number += 1 }
        return TitleDates.name(dated.first ?? own, ending: " (\(number))")
    }
}

extension OrganizationPlanner {
    /// The names of the new albums nobody named (`AlbumProposal.newAlbumTitle`): not one an album has, nor one of another new
    /// album of the plan (of two suggestions of one name, from two areas, the first keeps it).
    static func newAlbumTitles(_ items: [ConfirmedProposal], inventory: CollectionInventory) -> [AlbumistID: String] {
        let unnamed = items.filter { if case .createNew(nil, _) = $0.decision { true } else { false } }
        guard !unnamed.isEmpty else { return [:] }
        let albums = inventory.albumNames
        var given = Set(items.compactMap { item -> String? in
            guard case .createNew(let title?, _) = item.decision else { return nil }
            return AlbumTitle.normalized(title)
        })
        let own = Set(unnamed.map { AlbumTitle.normalized($0.proposal.title) })
        var result: [AlbumistID: String] = [:]
        for proposal in unnamed.map(\.proposal).sorted(by: { $0.id.rawValue < $1.id.rawValue }) {
            let name = AlbumTitle.normalized(proposal.title)
            let title = proposal.newAlbumTitle { albums.contains($0) || given.contains($0) || $0 != name && own.contains($0) }
            result[proposal.id] = title
            given.insert(AlbumTitle.normalized(title))
        }
        return result
    }
}

extension DateRangeFormatter {
    /// As the name Albumist gives a trip tells its time (`ProposalEngine`): its first day where the first of its `photos` was taken, its last
    /// where the last one was. By the iPhone's own clock a suggested name said another month than the name before it (Z836).
    /// `home`: the clock of photos without a place.
    public init(language: TitleLanguage, trip photos: some Sequence<AssetID>, home: TimeZone = .current, fact: (AssetID) -> AssetFacts?) {
        var finder = TimeZoneFinder(), first: (date: Date, zone: TimeZone)?, last: (date: Date, zone: TimeZone)?
        for id in photos {
            guard let fact = fact(id), let date = fact.asset.creationDate,
                  let zone = finder.zone(of: fact.gpsPlace, at: fact.asset.usableLocation) else { continue }
            if first.map({ date < $0.date }) ?? true { first = (date, zone) }
            if last.map({ date > $0.date }) ?? true { last = (date, zone) }
        }
        self.init(language: language, timeZone: first?.zone ?? home, endTimeZone: last?.zone)
    }
}

extension ProposalEngine {
    /// The dates of a trip's title: its days, in place of the period the title ends with (`NamingTemplate.tripDefault`).
    static func titleDates(ofTrip title: String, start: Date, end: Date, formatter: DateRangeFormatter) -> TitleDates {
        let days = formatter.period(start: start, end: end, precise: true)
        if let said = [days, formatter.period(start: start, end: end)].first(where: { title.hasSuffix($0) }) {
            return TitleDates(replaces: said, endings: [days])
        }
        return TitleDates(endings: [", " + days])
    }

    /// `proposals` with the dates for their titles: from the first to the last photo of each, both on the date where they were
    /// taken. A trip has its own already; a year, month or season says its period itself. An ending that would give the album
    /// another suggestion's name is left out („Rom“ with all its photos in May beside the trip „Rom, Mai 2024“).
    func withTitleDates(_ proposals: [AlbumProposal], facts: [AssetFacts]) -> [AlbumProposal] {
        let byID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let names = Set(proposals.map { AlbumTitle.normalized($0.title) })
        var finder = TimeZoneFinder()
        func isCalendar(_ p: AlbumProposal) -> Bool { if case .chronology = p.kind { true } else { false } }
        return proposals.map { p in
            var result = p
            if p.titleDates == nil, !isCalendar(p) { result.titleDates = titleDates(of: p.assetIDs, facts: byID, finder: &finder) }
            if var dates = result.titleDates {
                let own = AlbumTitle.normalized(p.title)
                dates.endings = zip(dates.endings, dates.names(for: p.title)).filter { _, name in
                    let name = AlbumTitle.normalized(name)
                    return name == own || !names.contains(name)
                }.map(\.0)
                result.titleDates = dates
            }
            return result
        }
    }

    private func titleDates(of assets: Set<AssetID>, facts: [AssetID: AssetFacts], finder: inout TimeZoneFinder) -> TitleDates? {
        var first: AssetFacts?, last: AssetFacts?
        for id in assets {
            guard let fact = facts[id], let date = fact.asset.creationDate else { continue }
            // Of photos of one moment the smaller id: the same name in every run.
            if first.flatMap(\.asset.creationDate).map({ (date, id) < ($0, first!.id) }) ?? true { first = fact }
            if last.flatMap(\.asset.creationDate).map({ (date, id) > ($0, last!.id) }) ?? true { last = fact }
        }
        guard let first, let last, let start = first.asset.creationDate, let end = last.asset.creationDate else { return nil }
        func zone(_ fact: AssetFacts) -> TimeZone { finder.zone(of: fact.gpsPlace, at: fact.asset.usableLocation) ?? calendar.timeZone }
        let formatter = DateRangeFormatter(language: settings.titleLanguage, timeZone: zone(first), endTimeZone: zone(last))
        return TitleDates(endings: formatter.titleEndings(start: start, end: end))
    }
}
