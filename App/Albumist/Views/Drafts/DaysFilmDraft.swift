import SwiftUI
import UIKit
import AlbumistCore

/// Draft of point 10 of the app review A159 (Fuchs 17.12.2026, E30-90: „Auch eine Reise an einem Ort bekommt einen Film,
/// nach Tagen statt Stationen“; carries out E30-21 „alle Reisen als Film (auch Städtereisen)“). Today such a trip gets no
/// film, only its photos one after another (`TripFilm.minimumFilmStations`, „Geschichte statt Film“). Only for the draft's
/// pictures and its recording (`DraftA159FilmProbe`, `FilmProofTests.testTageFilm`); the app's films stay as they are
/// until Fuchs has seen it (Bau B4 builds it after that). German only, as the film's probes.
///
/// Second version, after the blind critique of the first („Nein, noch nicht“, sortly-app/design-a159/d2/kritik-p10.md):
/// - Rules for short and long trips (S1): the busiest days are main days (the day's date as a chapter of the line, then
///   up to three moments), the other days with photos get a glimpse (one photo, the point lights up), days without
///   photos stand only on the line; the film stays under `Seconds.longest` by thinning the glimpses first, then the main
///   days' moments; one day makes no film of days (the city day's film, „Ein Tag in deinem Leben“).
/// - The photos fill the screen as in the trip film (M1): a portrait photo whole screen, a landscape photo cut to it and
///   moving slowly across it, two landscape photos of one day one above the other, each whole (`PhotoPair`'s idea); a
///   small offline map with the town's point after the title, no words; the trip's best photo standing longer
///   (E30-42 (9)), none where none stands out; at the end the line's points grow into the closing page's tiles.
/// - The line of the days is the chapter (M2): at a new day it rises to the middle, its point lights up large with the
///   date under it and the weekday over it, no „Tag N“; the time of day is the sun at the point, no word.
/// - The line fills steadily through each day and reaches the next point as the next day begins (M3); the date numbers
///   under the points, from eight days only the first, the current and the last; a ring after the last point.
/// - VoiceOver and Reduce Motion (M4): one element for the film with the day as its value, adjustable by day, Escape
///   and the magic tap; the announcements as `spokenTitle` and `spokenDay`; with Reduce Motion the photos whole, nothing
///   moves or grows, the chapters only light up.
/// - As the trip film (M5): its buttons top right, the trip's numbers in the title, „Album ansehen“ on the closing page.
struct DaysFilmDraft: Sendable {
    struct Photo: Sendable, Equatable {
        /// The test photo's file (`FilmProof/FOTOS.md`).
        var name: String
        var portrait: Bool
        /// The hour on the photo's own clock (the sun at the line's point).
        var hour: Int
    }

    struct Day: Sendable {
        var weekday: String
        var number: Int
        var month: String
        /// All photos of the day: the rules go by them.
        var count: Int
        /// The day's best photos as the app picks them, in the day's order (at most three are shown).
        var chosen: [Photo]
    }

    enum Kind: Sendable, Equatable {
        /// The trip's title photo with its name, time and numbers: day 1's chapter.
        case opening
        /// The small offline map with the town's point.
        case place
        /// One photo of a main day.
        case moment
        /// Two landscape photos of a main day, one above the other.
        case pair
        /// One photo of another day, short.
        case glimpse
        /// The trip's best photo, standing longer.
        case highlight
    }

    struct Shot: Sendable {
        var kind: Kind
        var day: Int
        var start: Double
        var length: Double
        var photos: [Photo]
        /// A main day's first shot after day 1: the line rises with the day's date first (`Seconds.chapter` longer).
        var opensDay = false
        var end: Double { start + length }
    }

    /// How long each kind stands (the station film's moments stand 3.5 to 4.5 s, its title about 4 s).
    enum Seconds {
        static let opening = 4.6
        static let place = 3.0
        static let moment = 3.4
        static let pair = 4.2
        static let glimpse = 1.8
        static let highlight = 5.2
        /// A day without photos: the line's fill glides over its point.
        static let emptyDay = 0.4
        /// Added to a main day's first shot: the line rises with the date.
        static let chapter = 1.8
        /// From the last photo to the closing page: the points grow into the tiles.
        static let finale = 2.8
        /// The longest film of days, its finale included (a proposal: one place needs less than the station film's 80 to
        /// 120 s, E30-42 (2)).
        static let longest = 80.0
        /// How long a photo takes to come in over the one before.
        static let fade = 0.7
    }

    static let mostMainDays = 5
    /// From this many days the line names only the first, the current and the last date.
    static let fewLabelsFrom = 8
    /// The closing page shows this many days at most (E30-42 (10): fewer, larger photos; the full numbers stay).
    static let mostTileDays = 4

    var town: String
    var when: String
    /// For VoiceOver: „17. bis 20. Mai 2019“.
    var spokenWhen: String
    var center: GeoCoordinate
    var days: [Day]
    /// The trip's title photo, as on its tile (K3: the tap on the tile leads into the same photo).
    var cover: Photo
    /// The trip's best photo, if one stands out (E30-42 (9)); never the title photo.
    var best: String?
    var shots: [Shot] = []
    var dayStarts: [Double] = []
    /// When the last photo goes and the points begin to grow into the tiles.
    var finale = 0.0
    /// When the closing page stands.
    var end = 0.0
    /// Which rule kept the film short (0: none).
    var level = 0
    /// The days on the closing page, in the trip's order.
    var featured: [Int] = []

    var total: Int { days.reduce(0) { $0 + $1.count } }

    /// The film of a trip at one place; nil for one day (that trip gets the city day's film).
    static func plan(town: String, when: String, spokenWhen: String, center: GeoCoordinate, days: [Day], cover: Photo,
                     best: String?) -> DaysFilmDraft? {
        guard days.count >= 2 else { return nil }
        var film = DaysFilmDraft(town: town, when: when, spokenWhen: spokenWhen, center: center, days: days, cover: cover, best: best)
        for level in 0...3 {
            film.lay(level: level)
            if film.end <= Seconds.longest { break }
        }
        let withPhotos = days.indices.filter { !days[$0].chosen.isEmpty }
        let busiest = withPhotos.sorted { days[$0].count != days[$1].count ? days[$0].count > days[$1].count : $0 < $1 }
        film.featured = Array(busiest.prefix(Self.mostTileDays)).sorted()
        return film
    }

    /// The main days: the busiest days with photos, the best photo's day among them.
    private func mainDays() -> Set<Int> {
        let withPhotos = days.indices.filter { !days[$0].chosen.isEmpty }
        let busiest = withPhotos.sorted { days[$0].count != days[$1].count ? days[$0].count > days[$1].count : $0 < $1 }
        var main = Set(busiest.prefix(Self.mostMainDays))
        if let best, let day = days.firstIndex(where: { $0.chosen.contains { $0.name == best } }) { main.insert(day) }
        return main
    }

    /// Lays the shots out at a level of thinning: 0 none; 1 every second glimpse; 2 also at most two photos a main day;
    /// 3 every third glimpse.
    private mutating func lay(level: Int) {
        self.level = level
        shots = [Shot(kind: .opening, day: 0, start: 0, length: Seconds.opening, photos: [cover]),
                 Shot(kind: .place, day: 0, start: Seconds.opening, length: Seconds.place, photos: [cover])]
        dayStarts = []
        var time = Seconds.opening + Seconds.place
        let main = mainDays()
        let mostPhotos = level >= 2 ? 2 : 3
        let glimpseEvery = level == 0 ? 1 : level == 3 ? 3 : 2
        var sideDays = 0
        for (index, day) in days.enumerated() {
            dayStarts.append(index == 0 ? 0 : time)
            let photos = Self.shown(day.chosen, best: best, most: mostPhotos)
            if photos.isEmpty {
                time += glide()
                continue
            }
            if main.contains(index) {
                var first = index > 0
                for group in Self.moments(photos, best: best) {
                    var shot = Shot(kind: group.kind, day: index, start: time, length: group.length, photos: group.photos, opensDay: first)
                    if first { shot.length += Seconds.chapter }
                    shots.append(shot)
                    time += shot.length
                    first = false
                }
            } else {
                sideDays += 1
                guard sideDays % glimpseEvery == 0 || glimpseEvery == 1 else {
                    time += glide()
                    continue
                }
                shots.append(Shot(kind: .glimpse, day: index, start: time, length: Seconds.glimpse, photos: [photos[0]]))
                time += Seconds.glimpse
            }
        }
        finale = time
        end = time + Seconds.finale
    }

    /// A day the film only passes: the shot before stays a little longer while the line's fill glides over the point.
    private mutating func glide() -> Double {
        shots[shots.count - 1].length += Seconds.emptyDay
        return Seconds.emptyDay
    }

    /// The photos a day shows: at most `most`, the best photo always among them.
    static func shown(_ chosen: [Photo], best: String?, most: Int) -> [Photo] {
        var photos = Array(chosen.prefix(most))
        if let best, !photos.contains(where: { $0.name == best }), let photo = chosen.first(where: { $0.name == best }) {
            photos[photos.count - 1] = photo
        }
        return photos
    }

    /// A main day's moments: the best photo alone and longer; two landscape photos in a row together; else one by one.
    static func moments(_ photos: [Photo], best: String?) -> [(kind: Kind, length: Double, photos: [Photo])] {
        var groups: [(kind: Kind, length: Double, photos: [Photo])] = []
        var index = 0
        while index < photos.count {
            let photo = photos[index]
            if photo.name == best {
                groups.append((.highlight, Seconds.highlight, [photo]))
                index += 1
            } else if index + 1 < photos.count, !photo.portrait, !photos[index + 1].portrait, photos[index + 1].name != best {
                groups.append((.pair, Seconds.pair, [photo, photos[index + 1]]))
                index += 2
            } else {
                groups.append((.moment, Seconds.moment, [photo]))
                index += 1
            }
        }
        return groups
    }

    // MARK: - The film's clock

    /// The shot shown at `time`: the last one begun.
    func current(at time: Double) -> Int {
        shots.lastIndex { $0.start <= time } ?? 0
    }

    /// The day shown at `time`.
    func day(at time: Double) -> Int {
        dayStarts.lastIndex { $0 <= time } ?? 0
    }

    /// Where the line's fill stands, in days: at a day's point when the day begins, at the next one when it ends; the
    /// last day fills on to the ring after the last point (`days.count`), which it reaches as the finale begins.
    func position(at time: Double) -> Double {
        guard !dayStarts.isEmpty else { return 0 }
        let last = dayStarts.count - 1
        guard time < finale else { return Double(last + 1) }
        let day = self.day(at: time)
        let next = day < last ? dayStarts[day + 1] : finale
        let share = Self.ramp(time - dayStarts[day], over: max(next - dayStarts[day], 0.01))
        return Double(day) + share
    }

    /// How fully the shot covers the one before: the first comes out of the dark.
    func opacity(of index: Int, at time: Double) -> Double {
        let into = time - shots[index].start
        guard into >= 0 else { return 0 }
        return Self.ramp(into, over: index == 0 ? 1.0 : Seconds.fade)
    }

    /// How far the line has risen for the day's chapter (0 at the bottom, 1 in the middle).
    func lift(at time: Double) -> Double {
        let shot = shots[current(at: time)]
        guard shot.opensDay else { return 0 }
        let into = time - shot.start
        return Self.eased(Self.ramp(into, over: 0.5)) * (1 - Self.eased(Self.ramp(into - 1.5, over: 0.6)))
    }

    /// The line and its ground while the best photo stands alone: they leave and come back.
    func chrome(at time: Double) -> Double {
        let shot = shots[current(at: time)]
        guard shot.kind == .highlight else { return 1 }
        let into = time - shot.start
        return 1 - Self.ramp(into - 0.4, over: 0.6) * (1 - Self.ramp(into - (shot.length - 0.6), over: 0.5))
    }

    /// The title's words: in after a moment, out before the map comes.
    func titleOpacity(at time: Double) -> Double {
        min(Self.ramp(time - 0.5, over: 0.5), 1 - Self.ramp(time - (Seconds.opening - 0.6), over: 0.5))
    }

    static func ramp(_ value: Double, over seconds: Double) -> Double {
        min(1, max(0, value / seconds))
    }

    static func eased(_ value: Double) -> Double {
        value * value * (3 - 2 * value)
    }

    // MARK: - What VoiceOver says

    /// The title's announcement and the closing page's label (K5: the name first).
    var spokenTitle: String {
        "\(town), \(spokenWhen), \(days.count) Tage, \(total) Fotos"
    }

    /// The film element's value and each chapter's announcement: „Tag 2 von 4, Samstag, 18. Mai, mittags“.
    func spokenDay(at time: Double) -> String {
        let index = day(at: time)
        let day = days[index]
        var words = "Tag \(index + 1) von \(days.count), \(day.weekday), \(day.number). \(day.month)"
        if let hour = shots[current(at: time)].photos.first?.hour, shots[current(at: time)].kind != .opening,
           shots[current(at: time)].kind != .place {
            words += ", \(Self.timeOfDay(hour))"
        }
        return words
    }

    static func timeOfDay(_ hour: Int) -> String {
        switch hour {
        case 5..<10: "morgens"
        case 10..<12: "vormittags"
        case 12..<14: "mittags"
        case 14..<17: "nachmittags"
        case 17..<21: "abends"
        default: "nachts"
        }
    }

    /// The sun at the line's point for the photo's hour.
    static func sun(_ hour: Int) -> String {
        switch hour {
        case 5..<10: "sunrise.fill"
        case 10..<17: "sun.max.fill"
        case 17..<21: "sunset.fill"
        default: "moon.stars.fill"
        }
    }

    /// The photos the closing page shows of `day`: two of a day where three days or fewer show, else one; the best photo
    /// first where it is that day's.
    func tilePhotos(of day: Int) -> [Photo] {
        var photos = days[day].chosen
        if let best, let index = photos.firstIndex(where: { $0.name == best }) { photos.insert(photos.remove(at: index), at: 0) }
        return Array(photos.prefix(featured.count <= 3 ? 2 : 1))
    }
}

// MARK: - The draft's trips (test data with the free photos of `FilmProof/FOTOS.md`, not real trips)

extension DaysFilmDraft {
    static var photoNames: [String] {
        ["lissabon-morgen", "lissabon-balkon", "lissabon-bica", "lissabon-tram", "lissabon-abend", "lissabon-gasse", "pienza",
         "monticchiello", "san-quirico", "san-quirico-zypressen", "montalcino", "montalcino-strasse", "montepulciano", "asciano",
         "castellina", "siena", "siena-dom", "san-gimignano"]
    }

    private static func landscape(_ name: String, _ hour: Int) -> Photo { Photo(name: name, portrait: false, hour: hour) }
    private static func portrait(_ name: String, _ hour: Int) -> Photo { Photo(name: name, portrait: true, hour: hour) }

    /// Four days in Lisbon, May 2019, 41 photos; Sunday without photos. No photo stands out from the title photo, so no
    /// highlight (E30-42 (9): „überzeugt keiner, gibt es keinen“).
    static var lisbon: DaysFilmDraft {
        plan(town: "Lissabon", when: "17.–20. Mai 2019", spokenWhen: "17. bis 20. Mai 2019",
             center: GeoCoordinate(latitude: 38.7139, longitude: -9.1394),
             days: [Day(weekday: "Freitag", number: 17, month: "Mai", count: 7,
                        chosen: [landscape("lissabon-balkon", 16), landscape("lissabon-abend", 19)]),
                    Day(weekday: "Samstag", number: 18, month: "Mai", count: 21,
                        chosen: [landscape("lissabon-morgen", 8), portrait("lissabon-bica", 10)]),
                    Day(weekday: "Sonntag", number: 19, month: "Mai", count: 0, chosen: []),
                    Day(weekday: "Montag", number: 20, month: "Mai", count: 13, chosen: [landscape("lissabon-gasse", 19)])],
             cover: landscape("lissabon-tram", 13), best: nil)!
    }

    /// A weekend in Lisbon, two days, 26 photos (the closing page of a short trip: two photos a day).
    static var weekend: DaysFilmDraft {
        plan(town: "Lissabon", when: "18.–19. Mai 2019", spokenWhen: "18. bis 19. Mai 2019",
             center: GeoCoordinate(latitude: 38.7139, longitude: -9.1394),
             days: [Day(weekday: "Samstag", number: 18, month: "Mai", count: 15,
                        chosen: [landscape("lissabon-morgen", 8), portrait("lissabon-bica", 10)]),
                    Day(weekday: "Sonntag", number: 19, month: "Mai", count: 11,
                        chosen: [landscape("lissabon-balkon", 9), landscape("lissabon-abend", 18), landscape("lissabon-gasse", 19)])],
             cover: landscape("lissabon-tram", 13), best: nil)!
    }

    /// Fourteen days at a holiday home near Pienza, August 2025, 312 photos; two days without photos; the cypresses at
    /// sunrise as the best photo; a bright title photo (the words' ground over a light sky).
    static var valDOrcia: DaysFilmDraft {
        let counts = [18, 34, 9, 0, 41, 12, 6, 27, 0, 15, 52, 8, 21, 69]
        let names = ["Samstag", "Sonntag", "Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag"]
        let chosen: [Int: [Photo]] = [
            0: [landscape("monticchiello", 18)],
            1: [landscape("san-quirico", 6), landscape("san-quirico-zypressen", 8)],
            2: [landscape("asciano", 17)],
            4: [landscape("montalcino", 11), landscape("montalcino-strasse", 16)],
            5: [portrait("castellina", 12)],
            7: [portrait("siena", 10), landscape("siena-dom", 15)],
            10: [landscape("montepulciano", 19)],
            13: [landscape("san-gimignano", 18)],
        ]
        let days = counts.indices.map { index in
            Day(weekday: names[index % 7], number: 2 + index, month: "August", count: counts[index], chosen: chosen[index] ?? [])
        }
        return plan(town: "Pienza", when: "2.–15. August 2025", spokenWhen: "2. bis 15. August 2025",
                    center: GeoCoordinate(latitude: 43.0766, longitude: 11.6787), days: days,
                    cover: landscape("pienza", 17), best: "san-quirico-zypressen")!
    }

    /// The rules on trips of 1, 2, 4, 7, 14 and 30 days with three photos picked a day (two landscape, one portrait),
    /// as lines for the draft's notes (the build turns them into a Linux test, as the photo story's).
    static func rulesTable() -> [String] {
        let base = [5, 18, 0, 30, 9, 12, 41, 3, 0, 22]
        let month: [Int] = (0..<30).map { day -> Int in
            let count = base[day % 10]
            return count == 0 ? 0 : count + day
        }
        let patterns: [(length: Int, counts: [Int])] = [(1, [40]), (2, [24, 31]), (4, [7, 21, 0, 13]), (7, [12, 30, 8, 45, 0, 22, 17]),
                                                        (14, [18, 34, 9, 0, 41, 12, 6, 27, 0, 15, 52, 8, 21, 69]), (30, month)]
        return patterns.map { pattern -> String in
            let length = pattern.length, counts = pattern.counts
            let busiest = counts.indices.max { counts[$0] < counts[$1] } ?? 0
            let days = counts.enumerated().map { index, count in
                Day(weekday: "Tag", number: index + 1, month: "", count: count,
                    chosen: count == 0 ? [] : [landscape("q\(index)a", 9), landscape("q\(index)b", 13), portrait("q\(index)c", 18)])
            }
            guard let film = plan(town: "Probe", when: "", spokenWhen: "", center: GeoCoordinate(latitude: 0, longitude: 0), days: days,
                                  cover: landscape("titel", 12), best: "q\(busiest)a") else {
                return "\(length) Tag: kein Film nach Tagen, sondern „Ein Tag in deinem Leben“ (der Stadtfilm)"
            }
            let glimpses = film.shots.filter { $0.kind == .glimpse }.count
            let main = Set(film.shots.filter { $0.kind != .glimpse && $0.kind != .opening && $0.kind != .place }.map(\.day)).count
            let empty = counts.filter { $0 == 0 }.count
            let tiles = film.featured.count <= 3 ? "\(film.featured.count) Tage mit je 2 Fotos" : "\(film.featured.count) Tage mit je 1 Foto"
            return "\(length) Tage, \(counts.reduce(0, +)) Fotos: \(String(format: "%.1f", film.end)) s, \(main) Haupttage, "
                + "\(glimpses) \(glimpses == 1 ? "Streiflicht" : "Streiflichter"), \(empty) \(empty == 1 ? "Tag" : "Tage") ohne Fotos nur auf "
                + "der Linie, Kürzung \(film.level), am Ende \(tiles)"
        }
    }
}

// MARK: - The film

/// The film at one moment of its time (the draft's pictures draw it frame by frame; `DaysFilmPlayer` runs it on the
/// screen's clock for the recording).
struct DaysFilmDraftView: View {
    let film: DaysFilmDraft
    let time: Double
    let images: [String: UIImage]
    /// Without the words: the probe measures the ground under them.
    var hidesWords = false
    /// The calm film as with Reduce Motion (the draft's pictures: a test cannot set the system's switch).
    var calm = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || calm }
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // The window's safe area, read inside it; the film itself over the whole screen (a reader that ignores it).
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            GeometryReader { full in
                stage(size: full.size, insets: insets)
            }
            .ignoresSafeArea()
        }
        .background(Color.black)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("daysFilm")
    }

    private func stage(size: CGSize, insets: EdgeInsets) -> some View {
        let page = DaysFilmPageLayout.make(film, size: size, insets: insets, typeSize: typeSize)
        let titleHeight = DaysFilmPageLayout.titleHeight(film, width: size.width - 2 * Theme.Spacing.xl, typeSize: typeSize)
        let now = film.current(at: time)
        let lift = reduceMotion ? 0 : film.lift(at: time)
        let chrome = film.chrome(at: time)
        let toPage = DaysFilmDraft.eased(DaysFilmDraft.ramp(time - film.finale, over: 0.8))
        return ZStack(alignment: .topLeading) {
            FilmStyle.cover
            Group {
                if time < film.finale + 1 {
                    ForEach(max(0, now - 1)...now, id: \.self) { index in
                        DaysFilmShotView(film: film, shot: film.shots[index], into: time - film.shots[index].start, images: images,
                                         still: reduceMotion, size: size, insets: insets, flip: index % 2 == 1)
                            .opacity(film.opacity(of: index, at: time))
                    }
                    // The chapter: the photo steps back while the line stands in the middle (dark enough for the small
                    // weekday over a bright photo, K4).
                    Color.black.opacity((reduceMotion ? film.chapterGlow(at: time) : lift) * (contrast == .increased ? 0.8 : 0.68))
                }
                DaysFilmGround(height: size.height, insets: insets, title: time < DaysFilmDraft.Seconds.opening ? film.titleOpacity(at: time) : 0,
                               titleHeight: titleHeight, strong: contrast == .increased)
                    .opacity(chrome * (1 - toPage))
                if time >= film.finale {
                    DaysFilmPageGround(film: film, images: images)
                        .opacity(toPage)
                }
                DaysFilmLineStage(film: film, time: time, size: size, insets: insets, page: page, lift: lift, still: reduceMotion,
                                  hidesWords: hidesWords, images: images)
                    .opacity(chrome)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "Film: \(film.town)"))
            .accessibilityValue(Text(verbatim: film.spokenDay(at: time)))
            .accessibilityAdjustableAction { _ in }
            .accessibilityAction(.escape) {}
            .accessibilityAction(.magicTap) {}
            .accessibilityIdentifier("daysFilm.stage")
            if !hidesWords, time < DaysFilmDraft.Seconds.opening {
                DaysFilmTitle(film: film, time: time, insets: insets, size: size)
                    .opacity(film.titleOpacity(at: time))
            }
            if time >= film.end - 0.5 {
                DaysFilmPageWords(film: film, page: page, size: size, insets: insets, settled: time - film.end, hidesWords: hidesWords)
            }
            DaysFilmControls(pauses: time < film.finale)
                .padding(.top, insets.top)
        }
        .frame(width: size.width, height: size.height)
    }
}

extension DaysFilmDraft {
    /// With Reduce Motion the chapter only lights up: its words fade in and out where the line would have risen to.
    func chapterGlow(at time: Double) -> Double {
        let shot = shots[current(at: time)]
        guard shot.opensDay else { return 0 }
        let into = time - shot.start
        return Self.ramp(into - 0.2, over: 0.4) * (1 - Self.ramp(into - 1.6, over: 0.4))
    }
}

/// One shot's photos: the title photo and the moments fill the screen, a pair stands one above the other, the place
/// moment is the small map over the title photo's soft copy.
private struct DaysFilmShotView: View {
    let film: DaysFilmDraft
    let shot: DaysFilmDraft.Shot
    let into: Double
    let images: [String: UIImage]
    let still: Bool
    let size: CGSize
    let insets: EdgeInsets
    /// Every second shot moves the other way.
    let flip: Bool

    var body: some View {
        ZStack {
            switch shot.kind {
            case .place:
                DaysFilmSoftCopy(image: images[shot.photos[0].name], size: size)
                DaysFilmPlaceCard(film: film, into: into, still: still, size: size)
            case .pair where shot.photos.count == 2 && !still:
                pair
            default:
                if still {
                    DaysFilmWholePhoto(image: images[shot.photos[0].name], size: size)
                } else {
                    filling(shot.photos[0])
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .accessibilityHidden(true)
    }

    /// The photo as large as the screen: a portrait photo comes slowly closer, a landscape photo moves slowly across its
    /// cut (about 26 pt a second, a quarter of what it hides at most), the best photo a little more and longer.
    private func filling(_ photo: DaysFilmDraft.Photo) -> some View {
        let image = images[photo.name]
        let ratio = image.map { $0.size.width / max($0.size.height, 1) } ?? (photo.portrait ? 2.0 / 3 : 1.5)
        let filled = max(size.width / ratio, size.height) * ratio
        let hidden = max(0, filled - size.width)
        let share = DaysFilmDraft.ramp(into, over: shot.length + DaysFilmDraft.Seconds.fade)
        let travel = min(hidden * 0.25, CGFloat(26 * shot.length))
        let across = CGFloat(flip ? 0.5 - share : share - 0.5) * travel
        let closer = 1 + (shot.kind == .highlight ? 0.08 : 0.05) * share
        return Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .accessibilityIgnoresInvertColors()
                    .scaledToFill()
                    .frame(width: filled, height: filled / ratio)
                    .offset(x: photo.portrait ? 0 : across)
                    .scaleEffect(closer)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                FilmStyle.cover
            }
        }
    }

    /// Two landscape photos of the day, each whole: the first above on the left, the second under it on the right and a
    /// moment later, over the first one's soft copy.
    private var pair: some View {
        let width = size.width * 0.86
        let first = images[shot.photos[0].name], second = images[shot.photos[1].name]
        let height = { (image: UIImage?) in width / max(image.map { $0.size.width / max($0.size.height, 1) } ?? 1.5, 0.5) }
        let top = max(insets.top + 56, size.height * 0.12)
        let secondIn = DaysFilmDraft.eased(DaysFilmDraft.ramp(into - 0.5, over: 0.6))
        let closer = 1 + 0.03 * DaysFilmDraft.ramp(into, over: shot.length + DaysFilmDraft.Seconds.fade)
        return ZStack(alignment: .topLeading) {
            DaysFilmSoftCopy(image: first, size: size)
            photoCard(first, width: width, height: height(first))
                .offset(x: size.width * 0.04, y: top)
            photoCard(second, width: width, height: height(second))
                .offset(x: size.width * 0.10, y: top + height(first) - 22 + 16 * (1 - secondIn))
                .opacity(secondIn)
        }
        .scaleEffect(closer)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private func photoCard(_ image: UIImage?, width: CGFloat, height: CGFloat) -> some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().accessibilityIgnoresInvertColors().scaledToFill()
            } else {
                FilmStyle.cover
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 16, y: 6)
    }
}

/// A photo whole on a soft dark copy of itself (Reduce Motion: nothing moves, nothing is cut).
private struct DaysFilmWholePhoto: View {
    let image: UIImage?
    let size: CGSize

    var body: some View {
        ZStack {
            DaysFilmSoftCopy(image: image, size: size)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .accessibilityIgnoresInvertColors()
                    .scaledToFit()
                    .frame(maxWidth: size.width, maxHeight: size.height * 0.72)
                    .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
                    .position(x: size.width / 2, y: size.height * 0.44)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// The photo blurred and darkened over the whole screen: the ground of a pair, the map and a whole photo.
private struct DaysFilmSoftCopy: View {
    let image: UIImage?
    let size: CGSize

    var body: some View {
        if let image {
            Image(uiImage: image)
                .resizable()
                .accessibilityIgnoresInvertColors()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: 36)
                .overlay(Color.black.opacity(0.5))
                .clipped()
        } else {
            FilmStyle.cover
        }
    }
}

/// Where the trip was, without a word: the small offline map (the countries of the app's own map, no network) with the
/// town's point lighting up, as a card in the middle.
private struct DaysFilmPlaceCard: View {
    let film: DaysFilmDraft
    let into: Double
    let still: Bool
    let size: CGSize

    var body: some View {
        let side = min(size.width - 64, 340)
        let shown = DaysFilmDraft.ramp(into, over: 0.6)
        let pulse = still ? 0 : DaysFilmDraft.ramp(into - 0.6, over: 1.2)
        Canvas { context, canvas in
            draw(in: &context, side: Double(canvas.width), pulse: pulse)
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(FilmStyle.warmWhite.opacity(0.15), lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 24, y: 8)
        .scaleEffect(still ? 1 : 0.94 + 0.06 * DaysFilmDraft.eased(shown))
        .opacity(shown)
        .position(x: size.width / 2, y: size.height * 0.45)
    }

    private func draw(in context: inout GraphicsContext, side: Double, pulse: Double) {
        let window = LocatorWindow(center: film.center, widthKilometers: 1_300)
        let water = Color(white: 0.13), land = Color(red: 0.36, green: 0.33, blue: 0.29)
        context.fill(Path(CGRect(x: 0, y: 0, width: side, height: side)), with: .color(water))
        var borders = Path()
        for country in AtlasOutlines.shared.countries {
            var shape = Path()
            for ring in country.rings {
                for piece in window.pieces(ring, side: side) {
                    guard let first = piece.first else { continue }
                    shape.move(to: CGPoint(x: first.x, y: first.y))
                    for point in piece.dropFirst() { shape.addLine(to: CGPoint(x: point.x, y: point.y)) }
                    shape.closeSubpath()
                }
            }
            guard !shape.isEmpty else { continue }
            context.fill(shape, with: .color(land), style: FillStyle(eoFill: true))
            borders.addPath(shape)
        }
        context.stroke(borders, with: .color(Color(white: 0.55).opacity(0.5)), lineWidth: 0.6)
        let spot = window.point(film.center, side: side)
        let middle = CGPoint(x: spot.x, y: spot.y)
        if pulse > 0 {
            let radius = 8 + 26 * pulse
            context.stroke(Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius)),
                           with: .color(FilmStyle.warm.opacity(0.7 * (1 - pulse))), lineWidth: 2)
        }
        context.fill(Path(ellipseIn: CGRect(x: middle.x - 12, y: middle.y - 12, width: 24, height: 24)), with: .color(FilmStyle.warm.opacity(0.25)))
        context.fill(Path(ellipseIn: CGRect(x: middle.x - 7, y: middle.y - 7, width: 14, height: 14)), with: .color(FilmStyle.warmWhite))
        context.fill(Path(ellipseIn: CGRect(x: middle.x - 5, y: middle.y - 5, width: 10, height: 10)), with: .color(FilmStyle.warm))
    }
}

/// The dark ground at the bottom: always under the line (its dates are small: about 0.7 black under them over a white
/// photo), under the title's words as tall as they are (K4: at least 4.5 to 1 for the small warm line over a bright
/// photo; `DraftA159FilmProbe` measures it on the picture without the words). It fades in above over `fade` points.
private struct DaysFilmGround: View {
    let height: CGFloat
    let insets: EdgeInsets
    /// How much the title's words show (the tall ground with them).
    let title: Double
    /// The title's words' height at the screen's text size.
    let titleHeight: CGFloat
    let strong: Bool

    var body: some View {
        let line = insets.bottom + DaysFilmLine.bottomGap + DaysFilmLine.height + 8
        let words = insets.bottom + DaysFilmLine.bottomGap + DaysFilmLine.height + 26 + titleHeight + 16
        let solid = line + (words - line) * CGFloat(title)
        let fade: CGFloat = 90 + 70 * CGFloat(title)
        let dark = strong ? 0.85 : 0.72
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            LinearGradient(stops: [0, 0.156, 0.5, 0.844, 1].enumerated().map { index, share in
                Gradient.Stop(color: .black.opacity(dark * share), location: Double(index) / 4)
            }, startPoint: .top, endPoint: .bottom)
            .frame(height: fade)
            Color.black.opacity(dark)
                .frame(height: solid)
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}

/// The closing page's ground: the title photo, soft and dark.
private struct DaysFilmPageGround: View {
    let film: DaysFilmDraft
    let images: [String: UIImage]

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                FilmStyle.cover
                if let image = images[film.cover.name] {
                    Image(uiImage: image).resizable().accessibilityIgnoresInvertColors().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 40).opacity(0.3).clipped()
                }
            }
        }
    }
}

/// The trip's time, name and numbers low on the screen over the title photo (as the trip film's title card, its numbers
/// as `FilmFactsRow`; one place, so no „1 Ort“).
private struct DaysFilmTitle: View {
    let film: DaysFilmDraft
    let time: Double
    let insets: EdgeInsets
    let size: CGSize

    var body: some View {
        let counted = DaysFilmDraft.eased(DaysFilmDraft.ramp(time - 1.0, over: 1.2))
        DaysFilmTitleWords(film: film, counted: counted)
            .frame(width: size.width - 2 * Theme.Spacing.xl, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: film.spokenTitle))
            .accessibilityIdentifier("daysFilm.title")
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.bottom, insets.bottom + DaysFilmLine.bottomGap + DaysFilmLine.height + 26)
            .frame(width: size.width, height: size.height, alignment: .bottomLeading)
            .dynamicTypeSize(...FilmStyle.largestType)
            .allowsHitTesting(false)
    }
}

/// When, the name and the numbers: the title's and the closing page's words.
private struct DaysFilmTitleWords: View {
    let film: DaysFilmDraft
    /// How far the numbers have counted up (1: at their values).
    let counted: Double
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: film.when)
                    .font(.subheadline.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(1.2)
                    .foregroundStyle(FilmStyle.warm)
                Text(verbatim: film.town)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(FilmStyle.warmWhite)
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
            }
            HStack(alignment: .top, spacing: 22) {
                number(Int((Double(film.days.count) * counted).rounded()), film.days.count == 1 ? "Tag" : "Tage")
                number(Int((Double(film.total) * counted).rounded()), film.total == 1 ? "Foto" : "Fotos")
            }
        }
        .shadow(color: .black.opacity(0.45), radius: 6)
    }

    private func number(_ value: Int, _ word: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(value)")
                .font(.title.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(FilmStyle.warmWhite)
            Text(verbatim: word)
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(FilmStyle.warmWhite.opacity(contrast == .increased ? 1 : 0.8))
        }
        .fixedSize()
    }
}

/// The line of the days and everything that grows out of it: the chapter's date in the middle, and in the finale the
/// closing page's tiles out of the points.
private struct DaysFilmLineStage: View {
    let film: DaysFilmDraft
    let time: Double
    let size: CGSize
    let insets: EdgeInsets
    let page: DaysFilmPageLayout
    let lift: Double
    let still: Bool
    let hidesWords: Bool
    let images: [String: UIImage]
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let bottomY = size.height - insets.bottom - DaysFilmLine.bottomGap - DaysFilmLine.height + DaysFilmLine.pointY
        let middleY = size.height * 0.46
        let toPage = DaysFilmDraft.eased(DaysFilmDraft.ramp(time - film.finale, over: 0.8))
        let pageY = page.lineY ?? bottomY
        let lineY = time >= film.finale ? bottomY + (pageY - bottomY) * CGFloat(toPage) : bottomY + (middleY - bottomY) * CGFloat(lift)
        let day = film.day(at: time)
        let shot = film.shots[film.current(at: time)]
        let glimpsing: Bool = shot.kind == .glimpse
        let glimpse: Double = glimpsing ? DaysFilmDraft.ramp(time - shot.start, over: 0.4) * (1 - DaysFilmDraft.ramp(time - shot.end + 0.5, over: 0.5)) : 0
        let chapter = still ? film.chapterGlow(at: time) : lift
        let titled: Bool = shot.kind == .opening || shot.kind == .place || time >= film.finale
        let sun: String? = titled ? nil : shot.photos.first.map { DaysFilmDraft.sun($0.hour) }
        let featured: Set<Int> = time >= film.finale ? Set(film.featured) : []
        let line = DaysFilmLine(film: film, position: film.position(at: time), day: day, glow: max(chapter, glimpse), sun: sun,
                                featured: featured, large: CGFloat(lift), strong: contrast == .increased)
        ZStack(alignment: .topLeading) {
            line
                .frame(width: DaysFilmLine.width(size))
                .position(x: size.width / 2, y: lineY - DaysFilmLine.pointY + DaysFilmLine.height / 2)
                .opacity(DaysFilmDraft.ramp(time - 0.9, over: 0.6) * (page.lineY == nil ? 1 - toPage : 1))
            if chapter > 0, !hidesWords {
                DaysFilmChapterWords(day: film.days[day], x: DaysFilmLine.x(of: Double(day), film: film, size: size), size: size,
                                     lineY: still ? middleY : lineY)
                    .opacity(chapter)
            }
            if time >= film.finale {
                DaysFilmFinaleTiles(film: film, page: page, time: time, size: size, lineY: lineY, still: still, images: images)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }
}

/// The chapter's words at the risen line: the weekday small over the day's point, its date large under it.
private struct DaysFilmChapterWords: View {
    let day: DaysFilmDraft.Day
    let x: CGFloat
    let size: CGSize
    let lineY: CGFloat

    var body: some View {
        let half = DaysFilmMeasure.width("\(day.number)", size: 76) / 2 + 4
        let center = min(max(x, half + 20), size.width - half - 20)
        ZStack(alignment: .topLeading) {
            Text(verbatim: day.weekday)
                .font(.subheadline.weight(.semibold))
                .textCase(.uppercase)
                .tracking(1.4)
                .foregroundStyle(FilmStyle.warm)
                .fixedSize()
                .dynamicTypeSize(...FilmStyle.largestType)
                .position(x: min(max(x, 70), size.width - 70), y: lineY - 34)
            Text(verbatim: "\(day.number)")
                .font(.system(size: 76, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(FilmStyle.warmWhite)
                .fixedSize()
                .position(x: center, y: lineY + 62)
        }
        .shadow(color: .black.opacity(0.45), radius: 8)
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// The line of the days: a point a day, the fill growing steadily through each day, the reached points lit, the date
/// numbers under the points (from `fewLabelsFrom` days only the first, the current and the last), a ring after the last.
private struct DaysFilmLine: View {
    static let height: CGFloat = 44
    /// The points' middle, from the line's top: room for the sun above.
    static let pointY: CGFloat = 16
    static let bottomGap: CGFloat = 18
    static let ringGap: CGFloat = 16

    let film: DaysFilmDraft
    let position: Double
    let day: Int
    /// The current point lit up (a chapter or a glimpse).
    let glow: Double
    /// The sun over the current point.
    let sun: String?
    /// The finale: the days that grow into tiles stay large.
    let featured: Set<Int>
    /// The chapter's large point.
    let large: CGFloat
    let strong: Bool

    static func width(_ size: CGSize) -> CGFloat { size.width - 80 }

    /// The x of a position in days on the line, in the screen.
    @MainActor
    static func x(of position: Double, film: DaysFilmDraft, size: CGSize) -> CGFloat {
        40 + offset(position, count: film.days.count, width: width(size))
    }

    static func offset(_ position: Double, count: Int, width: CGFloat) -> CGFloat {
        let last = count - 1
        let step = count > 1 ? (width - ringGap) / CGFloat(last) : 0
        if position <= Double(last) { return step * CGFloat(position) }
        return step * CGFloat(last) + ringGap * CGFloat(min(position - Double(last), 1))
    }

    var body: some View {
        GeometryReader { proxy in
            let count = film.days.count
            let width = proxy.size.width
            let x: (Double) -> CGFloat = { Self.offset($0, count: count, width: width) }
            let fade = FilmStyle.warmWhite.opacity(strong ? 0.9 : 0.7)
            ZStack(alignment: .topLeading) {
                Capsule().fill(FilmStyle.warmWhite.opacity(strong ? 0.45 : 0.3))
                    .frame(width: x(Double(count)), height: 2)
                    .offset(y: Self.pointY - 1)
                Capsule().fill(FilmStyle.warm)
                    .frame(width: x(position), height: 2)
                    .offset(y: Self.pointY - 1)
                Circle().strokeBorder(position >= Double(count) ? FilmStyle.warm : fade, lineWidth: 1.5)
                    .frame(width: 9, height: 9)
                    .position(x: x(Double(count)), y: Self.pointY)
                ForEach(0..<count, id: \.self) { index in
                    point(index)
                        .position(x: x(Double(index)), y: Self.pointY)
                    if labelled(index, x: x) {
                        Text(verbatim: "\(film.days[index].number)")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(index <= day ? FilmStyle.warmWhite : fade)
                            .fixedSize()
                            .position(x: x(Double(index)), y: Self.pointY + 19)
                            .opacity(index == day ? 1 - Double(large) : 1)
                    }
                }
                if let sun {
                    Image(systemName: sun)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FilmStyle.warm)
                        .position(x: x(Double(day)), y: Self.pointY - 15)
                        .opacity(1 - Double(large))
                }
            }
        }
        .frame(height: Self.height)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }

    private func labelled(_ index: Int, x: (Double) -> CGFloat) -> Bool {
        let count = film.days.count
        guard count >= DaysFilmDraft.fewLabelsFrom else { return true }
        if index == day || featured.contains(index) { return true }
        guard index == 0 || index == count - 1 else { return false }
        return abs(x(Double(index)) - x(Double(day))) >= 26
    }

    @ViewBuilder private func point(_ index: Int) -> some View {
        let empty = film.days[index].count == 0
        if index == day, featured.isEmpty {
            let side = 13 + 13 * large
            ZStack {
                Circle().fill(FilmStyle.warm.opacity(0.35 * glow)).frame(width: side + 16 * glow, height: side + 16 * glow)
                Circle().fill(FilmStyle.warm)
                    .overlay(Circle().strokeBorder(FilmStyle.warmWhite, lineWidth: 2))
                    .frame(width: side, height: side)
            }
        } else if featured.contains(index) {
            Circle().fill(FilmStyle.warm).frame(width: 11, height: 11)
        } else if empty {
            Circle().fill(FilmStyle.warmWhite.opacity(strong ? 0.6 : 0.35)).frame(width: 4, height: 4)
        } else if Double(index) <= position {
            Circle().fill(FilmStyle.warm).frame(width: 8, height: 8)
        } else {
            Circle().strokeBorder(FilmStyle.warmWhite.opacity(strong ? 0.85 : 0.6), lineWidth: 1.5).frame(width: 9, height: 9)
        }
    }
}

/// The closing page's tiles: in the finale each grows out of its day's point on the line; with Reduce Motion they fade
/// in where they stand.
private struct DaysFilmFinaleTiles: View {
    let film: DaysFilmDraft
    let page: DaysFilmPageLayout
    let time: Double
    let size: CGSize
    let lineY: CGFloat
    let still: Bool
    let images: [String: UIImage]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(page.tiles.enumerated()), id: \.offset) { item in
                let tile = item.element
                let grown = DaysFilmDraft.eased(DaysFilmDraft.ramp(time - film.finale - 0.5 - 0.12 * Double(item.offset), over: 1.1))
                let from = CGRect(x: DaysFilmLine.x(of: Double(tile.day), film: film, size: size) - 6, y: lineY - 6, width: 12, height: 12)
                let frame = still ? tile.frame : Self.between(from, tile.frame, grown)
                DaysFilmTile(image: images[tile.photo.name], number: tile.labelled ? film.days[tile.day].number : nil,
                             size: frame.size, corner: still ? 10 : 6 + 4 * CGFloat(grown), labelShown: grown)
                    .offset(x: frame.minX, y: frame.minY)
                    .opacity(still ? grown : min(1, grown * 3))
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    static func between(_ from: CGRect, _ to: CGRect, _ share: Double) -> CGRect {
        let share = CGFloat(share)
        return CGRect(x: from.minX + (to.minX - from.minX) * share, y: from.minY + (to.minY - from.minY) * share,
                      width: from.width + (to.width - from.width) * share, height: from.height + (to.height - from.height) * share)
    }
}

/// A day's photo on the closing page, its date in the corner (as under its point; no „Tag N“).
private struct DaysFilmTile: View {
    let image: UIImage?
    let number: Int?
    let size: CGSize
    let corner: CGFloat
    let labelShown: Double

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let image {
                    Image(uiImage: image).resizable().accessibilityIgnoresInvertColors().scaledToFill()
                } else {
                    FilmStyle.cover
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            if let number, size.height > 40 {
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                Text(verbatim: "\(number)")
                    .font(.headline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(FilmStyle.warmWhite)
                    .padding(8)
                    .opacity(labelShown)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// The closing page's words and buttons over the tiles: when, the name and the numbers, then „Album ansehen“ over
/// „Nochmal“ and „Fertig“ (as the trip film's closing titles, `FilmEndCard`).
private struct DaysFilmPageWords: View {
    let film: DaysFilmDraft
    let page: DaysFilmPageLayout
    let size: CGSize
    let insets: EdgeInsets
    let settled: Double
    let hidesWords: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let words = DaysFilmDraft.ramp(settled + 0.5, over: 0.8)
        let buttons = DaysFilmDraft.ramp(settled - 0.8, over: 0.5)
        ZStack(alignment: .topLeading) {
            if !hidesWords {
                DaysFilmTitleWords(film: film, counted: 1)
                    .frame(width: size.width - 40, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: film.spokenTitle))
                    .accessibilityIdentifier("daysFilm.end")
                    .offset(x: 20, y: page.titleTop + FilmEndCard.rising(words))
                    .opacity(words)
            }
            VStack(spacing: Theme.Spacing.s) {
                album
                if typeSize.isAccessibilitySize {
                    VStack(spacing: Theme.Spacing.s) { again; done }
                } else {
                    HStack(spacing: Theme.Spacing.s) { again; done }
                }
            }
            .frame(width: size.width - 40)
            .padding(.bottom, insets.bottom + 16)
            .frame(width: size.width, height: size.height, alignment: .bottom)
            .opacity(buttons)
            .accessibilityHidden(buttons < 0.5)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .dynamicTypeSize(...FilmStyle.largestType)
    }

    private var album: some View {
        Button {} label: { Text(verbatim: "Album ansehen").foregroundStyle(.black).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
            .tint(FilmStyle.warmWhite)
            .accessibilityIdentifier("daysFilm.album")
    }

    private var again: some View {
        Button {} label: { Text(verbatim: "Nochmal").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
            .tint(FilmStyle.warmWhite)
            .accessibilityIdentifier("daysFilm.again")
    }

    private var done: some View {
        Button {} label: { Text(verbatim: "Fertig").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
            .tint(FilmStyle.warmWhite)
            .accessibilityIdentifier("daysFilm.done")
    }
}

/// Pause and close, top right all the time, as in the trip film (`FilmControls`, which is private to it): the same
/// sizes, the same place; pause goes when the points grow into the tiles.
private struct DaysFilmControls: View {
    let pauses: Bool
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 44

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if pauses { roundButton("pause.fill", label: "Anhalten", identifier: "daysFilm.pause") }
            roundButton("xmark", label: "Schließen", identifier: "daysFilm.close")
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func roundButton(_ symbol: String, label: String, identifier: String) -> some View {
        Button {} label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: side, height: side)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: Circle())
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - The closing page's layout

/// Where the closing page's parts stand, worked out before it shows: in the finale the line's points grow into its
/// tiles, so the tiles' places must be known while the film still plays. The words' heights come from the text styles
/// at the screen's text size (up to `FilmStyle.largestType`, as the trip film's closing titles); the tiles take the
/// room that is left (S1: never off the screen, fewer and larger photos from five days).
struct DaysFilmPageLayout {
    struct Tile {
        var frame: CGRect
        var day: Int
        var photo: DaysFilmDraft.Photo
        /// Only a day's first tile carries its date.
        var labelled: Bool
    }

    var titleTop: CGFloat
    var tiles: [Tile]
    /// The page's line of the days under the tiles; nil where the text is so large that it has no room.
    var lineY: CGFloat?

    @MainActor
    static func make(_ film: DaysFilmDraft, size: CGSize, insets: EdgeInsets, typeSize: DynamicTypeSize) -> DaysFilmPageLayout {
        let side: CGFloat = 20, gap: CGFloat = 10
        let width = size.width - 2 * side
        let type = min(typeSize, FilmStyle.largestType)
        let button = max(50, DaysFilmMeasure.lineHeight(.body, type) + 28)
        let stacked = type.isAccessibilitySize
        let buttons = button * (stacked ? 3 : 2) + Theme.Spacing.s * (stacked ? 2 : 1)
        let buttonsTop = size.height - insets.bottom - 16 - buttons
        let title = titleHeight(film, width: width, typeSize: type)
        let top = insets.top + Theme.Spacing.s + 44 + 12
        let rows = film.featured.count <= 3 ? film.featured.count : 2
        let tileWidth = (width - gap) / 2
        func grid(bottom: CGFloat) -> (height: CGFloat, top: CGFloat) {
            let room = bottom - (top + title + 20)
            let tall = min(tileWidth * (rows == 2 && film.featured.count == 4 ? 1.0 : 0.8), (room - CGFloat(rows - 1) * gap) / CGFloat(rows))
            let height = max(64, tall)
            return (height, bottom - CGFloat(rows) * height - CGFloat(rows - 1) * gap)
        }
        // With the line under the tiles (its points and dates need about 44 pt); without it where the title would
        // otherwise reach up under the film's buttons.
        var lineY: CGFloat? = buttonsTop - 22 - DaysFilmLine.height + DaysFilmLine.pointY
        var laid = grid(bottom: buttonsTop - 22 - DaysFilmLine.height - 14)
        if laid.top - 20 - title < top {
            lineY = nil
            laid = grid(bottom: buttonsTop - 20)
        }
        var tiles: [Tile] = []
        for (row, day) in film.featured.enumerated() {
            let photos = film.tilePhotos(of: day)
            if film.featured.count <= 3 {
                let y = laid.top + CGFloat(row) * (laid.height + gap)
                if photos.count >= 2 {
                    tiles.append(Tile(frame: CGRect(x: side, y: y, width: tileWidth, height: laid.height), day: day, photo: photos[0], labelled: true))
                    tiles.append(Tile(frame: CGRect(x: side + tileWidth + gap, y: y, width: tileWidth, height: laid.height), day: day,
                                      photo: photos[1], labelled: false))
                } else if let photo = photos.first {
                    tiles.append(Tile(frame: CGRect(x: side, y: y, width: width, height: laid.height), day: day, photo: photo, labelled: true))
                }
            } else if let photo = photos.first {
                let y = laid.top + CGFloat(row / 2) * (laid.height + gap)
                let x = side + CGFloat(row % 2) * (tileWidth + gap)
                tiles.append(Tile(frame: CGRect(x: x, y: y, width: tileWidth, height: laid.height), day: day, photo: photo, labelled: true))
            }
        }
        return DaysFilmPageLayout(titleTop: laid.top - 20 - title, tiles: tiles, lineY: lineY)
    }

    /// The height of when, the name and the numbers (`DaysFilmTitleWords`) at a text size, up to the film's largest.
    @MainActor
    static func titleHeight(_ film: DaysFilmDraft, width: CGFloat, typeSize: DynamicTypeSize) -> CGFloat {
        let type = min(typeSize, FilmStyle.largestType)
        let nameLines: CGFloat = DaysFilmMeasure.width(film.town, style: .largeTitle, type, bold: true) > width ? 2 : 1
        return DaysFilmMeasure.lineHeight(.subheadline, type) + 6 + DaysFilmMeasure.lineHeight(.largeTitle, type) * nameLines
            + Theme.Spacing.l + DaysFilmMeasure.lineHeight(.title1, type) + 2 + DaysFilmMeasure.lineHeight(.caption1, type)
    }
}

/// Text heights and widths of the text styles at a text size (the closing page is worked out, not laid out).
@MainActor
enum DaysFilmMeasure {
    static func font(_ style: UIFont.TextStyle, _ size: DynamicTypeSize) -> UIFont {
        UIFont.preferredFont(forTextStyle: style, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size)))
    }

    static func lineHeight(_ style: UIFont.TextStyle, _ size: DynamicTypeSize) -> CGFloat {
        font(style, size).lineHeight
    }

    static func width(_ text: String, style: UIFont.TextStyle, _ size: DynamicTypeSize, bold: Bool) -> CGFloat {
        let base = font(style, size)
        let shown = bold ? UIFont.systemFont(ofSize: base.pointSize, weight: .bold) : base
        return (text as NSString).size(withAttributes: [.font: shown]).width
    }

    static func width(_ text: String, size: CGFloat) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: .bold)
        return (text as NSString).size(withAttributes: [.font: font]).width
    }
}

// MARK: - Playing it (the recording)

/// The film on the screen's clock, for the Mac proof's recording (`FilmProofTests.testTageFilm`): at the proof's pace
/// (`FilmPlayer.proofSpeed`), each frame's time handed to `onFrame` (the clock strip at the top edge).
struct DaysFilmPlayer: View {
    let film: DaysFilmDraft
    let images: [String: UIImage]
    var onFrame: (@MainActor (Double) -> Void)?
    @State private var started: Date?

    var body: some View {
        TimelineView(.animation) { context in
            let time = started.map { context.date.timeIntervalSince($0) * Self.pace } ?? 0
            DaysFilmDraftView(film: film, time: time, images: images)
                .onChange(of: time) { _, now in onFrame?(now) }
        }
        .onAppear { started = .now }
    }

    /// As `CityDayFilmView.pace`: `proofSpeed` exists only in the test build (TestFlight run 49062033169).
    private static var pace: Double {
        #if DEBUG
        FilmPlayer.proofSpeed
        #else
        1
        #endif
    }
}
