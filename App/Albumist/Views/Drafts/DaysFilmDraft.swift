import SwiftUI
import UIKit

/// Draft of point 10 of the app review A159 (Fuchs 17.12.2026, E30-90: „Auch eine Reise an einem Ort bekommt einen Film,
/// nach Tagen statt Stationen“; carries out E30-21 „alle Reisen als Film (auch Städtereisen)“). Today such a trip gets no
/// film, only its photos one after another (`TripFilm.minimumFilmStations`, „Geschichte statt Film“). Only for the draft's
/// pictures (`DraftA159Probe`); the app's films stay as they are until Fuchs has seen it (Bau B4 builds it after that).
/// German only, as the film's probes.
///
/// The film goes by the trip's days instead of its stops, in the look of the city film probe (`CityDayFilmView`, probe 1
/// „Ein Tag in deinem Leben“): each photo whole on a soft dark copy of itself; the trip's first photo with its name and
/// time; then each day as a chapter („Tag 2“ under its weekday and date, over the day's first photo) and its best
/// moments, with the time of day only where the photo's own clock says so; at the bottom the line of the days instead
/// of the line of the stops, lit up to the day shown; at the end a photo of each day, the numbers, „Nochmal“, „Fertig“.
struct DaysFilmDraft: Sendable {
    struct Day: Sendable {
        var weekday: String
        var date: String
        /// Under its point on the line of the days.
        var short: String
    }

    enum Words: Sendable {
        /// The trip's time and name (the first photo).
        case opening
        /// „Tag 2“ under the weekday and the date (the day's first photo).
        case chapter
        /// A time of day („abends“), only where the photo's own clock says so.
        case time(String)
    }

    struct Shot: Sendable {
        /// The photo, by its number in the images.
        var photo: Int
        /// Its day, from 0.
        var day: Int
        /// When it begins, in seconds of the film.
        var start: Double
        var words: Words
    }

    var town: String
    var when: String
    var days: [Day]
    var shots: [Shot]
    /// When the closing page begins.
    var end: Double
    /// All photos of the trip (the closing numbers).
    var photos: Int
    /// The photo of each day on the closing page.
    var dayPhotos: [Int]

    /// How long one photo takes to come in over the one before.
    static let fade = 0.7

    /// The shot shown at `time`: the last one begun.
    func current(at time: Double) -> Int {
        shots.lastIndex { $0.start <= time } ?? 0
    }

    /// How long a shot stays: until the next one begins, the last until the closing page.
    func length(of index: Int) -> Double {
        (index + 1 < shots.count ? shots[index + 1].start : end) - shots[index].start
    }

    /// How fully the shot covers the screen: the first comes out of the dark, each later one over the one before.
    func opacity(of index: Int, at time: Double) -> Double {
        let shot = shots[index]
        let into = time - shot.start
        guard into >= 0 else { return 0 }
        return Self.ramp(into, over: index == 0 ? 1.0 : Self.fade)
    }

    /// A slow move closer while the shot stays (none with Reduce Motion).
    func zoom(of index: Int, at time: Double) -> Double {
        let into = time - shots[index].start
        return 1 + 0.04 * min(1, max(0, into / (length(of: index) + Self.fade)))
    }

    /// The words of the shot: in after a moment, out before the next shot comes.
    func wordsOpacity(of index: Int, at time: Double) -> Double {
        let shot = shots[index]
        let into = time - shot.start
        let stay: Double
        switch shot.words {
        case .opening: stay = length(of: index) - 0.5
        case .chapter: stay = min(2.6, length(of: index) - 0.5)
        case .time: stay = length(of: index) - 0.7
        }
        let begin = shot.words.isOpening ? 0.5 : 0.45
        return min(Self.ramp(into - begin, over: 0.5), 1 - Self.ramp(into - stay, over: 0.45))
    }

    static func ramp(_ value: Double, over seconds: Double) -> Double {
        min(1, max(0, value / seconds))
    }

    /// The draft's trip: four days in Lisbon, May 2019, 41 photos; the six free photos of the city film probe
    /// (`FilmProofTests.lisbonPhotos`: morning, balcony, bica, tram, evening, lane). Test data, not a real trip.
    static let lisbon = DaysFilmDraft(
        town: "Lissabon",
        when: "17.–20. Mai 2019",
        days: [Day(weekday: "Freitag", date: "17. Mai", short: "Fr"), Day(weekday: "Samstag", date: "18. Mai", short: "Sa"),
               Day(weekday: "Sonntag", date: "19. Mai", short: "So"), Day(weekday: "Montag", date: "20. Mai", short: "Mo")],
        shots: [Shot(photo: 0, day: 0, start: 0, words: .opening),
                Shot(photo: 1, day: 0, start: 3.6, words: .chapter),
                Shot(photo: 2, day: 1, start: 7.4, words: .chapter),
                Shot(photo: 3, day: 1, start: 11.0, words: .time("mittags")),
                Shot(photo: 5, day: 2, start: 14.4, words: .chapter),
                Shot(photo: 4, day: 3, start: 18.2, words: .chapter)],
        end: 22.0,
        photos: 41,
        dayPhotos: [1, 2, 5, 4])
}

extension DaysFilmDraft.Words {
    var isOpening: Bool {
        if case .opening = self { return true }
        return false
    }
}

/// The film at one moment of its time (the draft's pictures draw it frame by frame; the app would drive `time` with the
/// screen's clock, as `CityDayFilmView` does).
struct DaysFilmDraftView: View {
    let film: DaysFilmDraft
    let time: Double
    let images: [Int: UIImage]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The window's safe area, read by a reader inside it and handed down (as `CityDayFilmView`).
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            ZStack {
                FilmStyle.cover
                if time < film.end + 1 {
                    let now = film.current(at: time)
                    ForEach(max(0, now - 1)...now, id: \.self) { index in
                        DaysFilmPhoto(image: images[film.shots[index].photo])
                            .scaleEffect(reduceMotion ? 1 : film.zoom(of: index, at: time))
                            .opacity(film.opacity(of: index, at: time))
                    }
                    DaysFilmWords(film: film, shot: now, time: time, insets: insets)
                    DaysFilmLine(film: film, day: film.shots[now].day, shown: DaysFilmDraft.ramp(time - 0.9, over: 0.6))
                        .padding(.horizontal, 40)
                        .padding(.bottom, insets.bottom + 22)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                if time >= film.end {
                    DaysFilmPage(film: film, settled: time - film.end, images: images, insets: insets)
                        .opacity(DaysFilmDraft.ramp(time - film.end, over: 0.8))
                }
            }
            .ignoresSafeArea()
        }
        .background(Color.black)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("daysFilm")
    }
}

/// A photo whole and edge to edge, a little above the middle, on a soft dark copy of itself (as `CityDayPhoto`).
private struct DaysFilmPhoto: View {
    let image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .accessibilityIgnoresInvertColors()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 36)
                        .overlay(Color.black.opacity(0.5))
                        .clipped()
                    Image(uiImage: image)
                        .resizable()
                        .accessibilityIgnoresInvertColors()
                        .scaledToFit()
                        .frame(maxWidth: proxy.size.width, maxHeight: proxy.size.height * 0.7)
                        .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
                        .position(x: proxy.size.width / 2, y: proxy.size.height * 0.42)
                } else {
                    FilmStyle.cover
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The words low on the screen, above the line of the days: the trip's time and name, a day's chapter, or a time of day.
private struct DaysFilmWords: View {
    let film: DaysFilmDraft
    let shot: Int
    let time: Double
    let insets: EdgeInsets

    var body: some View {
        let current = film.shots[shot]
        ZStack(alignment: .bottomLeading) {
            // A soft dark ground under the words and the line, edge to edge.
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom)
                .frame(height: 320 + insets.bottom)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            Group {
                switch current.words {
                case .opening:
                    lines(above: film.when, name: film.town)
                case .chapter:
                    lines(above: "\(film.days[current.day].weekday), \(film.days[current.day].date)", name: "Tag \(current.day + 1)")
                case .time(let word):
                    Text(verbatim: word)
                        .font(.title2.weight(.medium))
                        .foregroundStyle(FilmStyle.warmWhite)
                }
            }
            .shadow(color: .black.opacity(0.5), radius: 6)
            .opacity(film.wordsOpacity(of: shot, at: time))
            .padding(.horizontal, 24)
            .padding(.bottom, insets.bottom + 22 + DaysFilmLine.height + 28)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .dynamicTypeSize(...FilmStyle.largestType)
        .allowsHitTesting(false)
    }

    /// As the film's titles (`FilmTitleLines`): the small warm line above, the large name under it.
    private func lines(above: String, name: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: above)
                .font(.subheadline.weight(.semibold))
                .textCase(.uppercase)
                .tracking(1.2)
                .foregroundStyle(FilmStyle.warm)
            Text(verbatim: name)
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(FilmStyle.warmWhite)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
    }
}

/// The line of the days instead of the line of the stops: a point per day, lit up to the day shown, its weekday under it.
private struct DaysFilmLine: View {
    static let height: CGFloat = 40
    let film: DaysFilmDraft
    let day: Int
    let shown: Double

    var body: some View {
        GeometryReader { proxy in
            let count = film.days.count
            let step = count > 1 ? proxy.size.width / CGFloat(count - 1) : 0
            let middle = proxy.size.width / 2
            let x: (Int) -> CGFloat = { index in count > 1 ? step * CGFloat(index) : middle }
            ZStack(alignment: .topLeading) {
                Capsule().fill(FilmStyle.warmWhite.opacity(0.3))
                    .frame(width: count > 1 ? proxy.size.width : 0, height: 2)
                    .offset(y: 7)
                Capsule().fill(FilmStyle.warm)
                    .frame(width: step * CGFloat(day), height: 2)
                    .offset(y: 7)
                ForEach(0..<count, id: \.self) { index in
                    point(index)
                        .position(x: x(index), y: 8)
                    Text(verbatim: film.days[index].short)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(index <= day ? FilmStyle.warmWhite : FilmStyle.warmWhite.opacity(0.5))
                        .position(x: x(index), y: 30)
                }
            }
        }
        .frame(height: Self.height)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .opacity(shown)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func point(_ index: Int) -> some View {
        if index == day {
            Circle().fill(FilmStyle.warm)
                .overlay(Circle().strokeBorder(FilmStyle.warmWhite, lineWidth: 2))
                .frame(width: 16, height: 16)
        } else if index < day {
            Circle().fill(FilmStyle.warm).frame(width: 9, height: 9)
        } else {
            Circle().strokeBorder(FilmStyle.warmWhite.opacity(0.6), lineWidth: 1.5).frame(width: 10, height: 10)
        }
    }
}

/// The closing page: the trip's time and name, a photo of each day with its number, the numbers, „Nochmal“ and
/// „Fertig“ (as the city film's page and the film's closing titles, `FilmEndCard`).
private struct DaysFilmPage: View {
    let film: DaysFilmDraft
    let settled: Double
    let images: [Int: UIImage]
    let insets: EdgeInsets

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - 40, gap: CGFloat = 10
            let tileWidth = (width - gap) / 2
            let rows = CGFloat((film.dayPhotos.count + 1) / 2)
            let tileHeight = min(tileWidth * 0.8, max(80, (proxy.size.height - insets.top - insets.bottom - 400) / rows))
            ZStack {
                FilmStyle.cover
                if let last = film.dayPhotos.last.flatMap({ images[$0] }) {
                    Image(uiImage: last).resizable().accessibilityIgnoresInvertColors().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 40).opacity(0.35).clipped()
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: film.when)
                            .font(.subheadline.weight(.semibold)).textCase(.uppercase).tracking(1.2)
                            .foregroundStyle(FilmStyle.warm)
                        Text(verbatim: film.town)
                            .font(.largeTitle.weight(.bold))
                            .foregroundStyle(FilmStyle.warmWhite)
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 16)
                    LazyVGrid(columns: [GridItem(.fixed(tileWidth), spacing: gap), GridItem(.fixed(tileWidth), spacing: gap)],
                              alignment: .leading, spacing: gap) {
                        ForEach(Array(film.dayPhotos.enumerated()), id: \.offset) { item in
                            tile(item.element, day: item.offset, width: tileWidth, height: tileHeight)
                        }
                    }
                    Spacer(minLength: 16)
                    HStack(alignment: .top, spacing: 28) {
                        number(film.days.count, "Tage")
                        number(film.photos, "Fotos")
                    }
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 16)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.Spacing.s) { again; done }
                        VStack(spacing: Theme.Spacing.s) { again; done }
                    }
                    .opacity(DaysFilmDraft.ramp(settled - 1.6, over: 0.5))
                }
                .padding(.horizontal, 20)
                .padding(.top, insets.top + 24)
                .padding(.bottom, insets.bottom + 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .dynamicTypeSize(...FilmStyle.largestType)
    }

    /// A day's photo, cut to its tile, with its number; they settle one after the other.
    private func tile(_ photo: Int, day: Int, width: CGFloat, height: CGFloat) -> some View {
        let own = DaysFilmDraft.ramp(settled - Double(day) * 0.15, over: 0.7)
        return ZStack(alignment: .bottomLeading) {
            Group {
                if let image = images[photo] {
                    Image(uiImage: image).resizable().accessibilityIgnoresInvertColors().scaledToFill()
                } else {
                    FilmStyle.cover
                }
            }
            .frame(width: width, height: height)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            Text(verbatim: "Tag \(day + 1)")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(FilmStyle.warmWhite)
                .padding(8)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        .scaleEffect(1.05 - 0.05 * own)
        .opacity(0.35 + 0.65 * own)
        .accessibilityHidden(true)
    }

    private func number(_ value: Int, _ word: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(value)")
                .font(.title.weight(.bold))
                .foregroundStyle(FilmStyle.warmWhite)
            Text(verbatim: word)
                .font(.footnote)
                .foregroundStyle(FilmStyle.warmWhite.opacity(0.85))
        }
    }

    private var again: some View {
        Button {} label: { Text(verbatim: "Nochmal").frame(maxWidth: .infinity) }
            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
            .tint(FilmStyle.warmWhite)
    }

    private var done: some View {
        Button {} label: { Text(verbatim: "Fertig").foregroundStyle(.black).frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
            .tint(FilmStyle.warmWhite)
    }
}
