import MapKit
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The film of one day in one town (`CityDayFilm`, film review 4.12.2026, probe 1 „Ein Tag in deinem Leben“; only in the
/// film demo, the app's films stay as they are until Fuchs decides). Each photo stands whole, edge to edge, on a soft and
/// dark copy of itself, so nothing of it is cut away and the words have their own ground below it; the town's map, drawn
/// and muted, without Apple's points of interest, shows where the day's photos were taken, each spot once and joined by
/// nothing; the page of the day gathers three photos with the day's numbers and the film's buttons.
struct CityDayFilmView: View {
    let town: String
    let film: CityDayFilm
    /// The photos the film shows, by their number in the day (`CityDayFilm.shown`).
    let images: [Int: UIImage]
    var onClose: () -> Void = {}
    var onAgain: () -> Void = {}
    /// Each frame's film time (the Mac proof's clock in the picture, `FilmPlayer.proofSpeed`).
    var onFrame: (@MainActor (Double) -> Void)?
    @State private var started: Date?

    var body: some View {
        // The window's safe area, read by a reader inside it and handed down; only the stage covers the whole screen. A
        // reader that ignores the safe area reads it as none (Mac runs 47419826198 and 48962588107: the page's town stood
        // under the clock and the island), as `FilmOpeningCard` reads it inside.
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            TimelineView(.animation) { context in
                let t = started.map { context.date.timeIntervalSince($0) * Self.pace } ?? 0
                CityDayStage(town: town, film: film, frame: film.frame(at: t), time: t, images: images, insets: insets, onClose: onClose,
                             onAgain: onAgain)
                    .onChange(of: t) { _, now in onFrame?(now) }
            }
            .background(Color.black)
            .ignoresSafeArea()
        }
        .onAppear { started = .now }
    }

    /// The film's pace: in the test build the Mac proof's (`FilmPlayer.proofSpeed`), in the app the screen's.
    /// `proofSpeed` exists only in the test build: read here without `#if DEBUG`, the app built for the iPhone did not
    /// build (TestFlight run 49062033169, 13.12.2026; `ReleaseBuildSourceTests`).
    private static var pace: Double {
        #if DEBUG
        FilmPlayer.proofSpeed
        #else
        1
        #endif
    }
}

private struct CityDayStage: View {
    let town: String
    let film: CityDayFilm
    let frame: CityDayFilm.Frame
    let time: Double
    let images: [Int: UIImage]
    /// The window's safe area (`CityDayFilmView`).
    let insets: EdgeInsets
    let onClose: () -> Void
    let onAgain: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                // The map lies under the first photo from the start, so its tiles are there when it shows (never grey).
                if let region = film.region, let start = film.mapStart, time < mapGone {
                    CityDayMap(points: film.points, start: start, end: region, settled: frame.mapSettled)
                }
                Color.black.opacity(1 - frame.map)
                ForEach(frame.photos, id: \.photo) { layer in
                    CityDayPhoto(image: images[layer.photo])
                        .opacity(layer.opacity)
                        .offset(y: layer.rise * proxy.size.height)
                }
                CityDayWords(town: town, date: CityDayTexts.date(film), frame: frame, below: insets.bottom)
                if frame.page > 0 {
                    CityDayPage(town: town, film: film, settled: frame.pageSettled, images: images, insets: insets, onClose: onClose,
                                onAgain: onAgain)
                        .opacity(frame.page)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    /// A second after its scene the map is no longer needed under the photos.
    private var mapGone: Double {
        (film.scenes.first { $0.scene == .map }?.end ?? 0) + 1
    }
}

/// A photo whole and edge to edge, a little above the middle, on a soft dark copy of itself.
private struct CityDayPhoto: View {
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
                        .frame(maxWidth: proxy.size.width, maxHeight: proxy.size.height * 0.72)
                        .shadow(color: .black.opacity(0.35), radius: 18, y: 6)
                        .position(x: proxy.size.width / 2, y: proxy.size.height * 0.44)
                } else {
                    FilmStyle.cover
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The town and the date over the first photo and the map, then each moment's word of the time of day, low on the screen.
private struct CityDayWords: View {
    let town: String
    let date: String
    let frame: CityDayFilm.Frame
    /// The screen's safe area at the bottom: the words stand above it.
    let below: CGFloat
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // A soft dark ground under the words, edge to edge (over the light map most of all).
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .top, endPoint: .bottom)
                .frame(height: 280 + below)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .opacity(max(frame.title, frame.wordsOpacity))
            ZStack(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: town)
                        .font(.system(size: size, weight: .semibold))
                    Text(verbatim: date)
                        .font(.title3)
                }
                .opacity(frame.title)
                if let word = frame.words {
                    Text(verbatim: CityDayTexts.word(word))
                        .font(.title2.weight(.medium))
                        .opacity(frame.wordsOpacity)
                }
            }
            .foregroundStyle(FilmStyle.warmWhite)
            .shadow(color: .black.opacity(0.55), radius: 6)
            .lineLimit(2)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 24)
            .padding(.bottom, below + 56)
            .accessibilityElement(children: .combine)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .allowsHitTesting(false)
    }
}

/// The page of the day: the town and the date, three photos in the day's order (morning and midday side by side, the
/// evening wide below), the day's real numbers, „Nochmal“ and „Fertig“.
private struct CityDayPage: View {
    let town: String
    let film: CityDayFilm
    let settled: Double
    let images: [Int: UIImage]
    /// The window's safe area (`CityDayFilmView`).
    let insets: EdgeInsets
    let onClose: () -> Void
    let onAgain: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 34

    private var photos: [Int] {
        for timed in film.scenes {
            if case .page(let photos) = timed.scene { return photos }
        }
        return []
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - 40, gap: CGFloat = 12
            ZStack {
                FilmStyle.cover
                if let last = photos.last.flatMap({ images[$0] }) {
                    Image(uiImage: last).resizable().accessibilityIgnoresInvertColors().scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .blur(radius: 40).opacity(0.35).clipped()
                }
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: town).font(.system(size: size, weight: .semibold))
                        Text(verbatim: CityDayTexts.date(film)).font(.title3)
                    }
                    .foregroundStyle(FilmStyle.warmWhite)
                    .accessibilityElement(children: .combine)
                    Spacer(minLength: 20)
                    VStack(spacing: gap) {
                        HStack(spacing: gap) {
                            ForEach(Array(photos.prefix(2).enumerated()), id: \.offset) { item in
                                pagePhoto(item.element, number: item.offset, width: (width - gap) / 2, height: (width - gap) / 2 * 0.78)
                            }
                        }
                        if photos.count > 2 {
                            pagePhoto(photos[2], number: 2, width: width, height: width * 0.62)
                        }
                    }
                    Spacer(minLength: 20)
                    Text(verbatim: CityDayTexts.numbers(film))
                        .font(.headline)
                        .foregroundStyle(FilmStyle.warmWhite.opacity(0.9))
                    Spacer(minLength: 20)
                    HStack(spacing: gap) {
                        Button(action: onAgain) { Text("Nochmal").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
                            .tint(FilmStyle.warmWhite)
                        Button(action: onClose) { Text("Fertig").foregroundStyle(.black).frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large)
                            .tint(FilmStyle.warmWhite)
                    }
                    .opacity(Self.ramp(settled, from: 0.5))
                }
                .padding(.horizontal, 20)
                .padding(.top, insets.top + 28)
                .padding(.bottom, insets.bottom + 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .ignoresSafeArea()
    }

    /// One photo of the page, cut to its frame; it settles from a little larger and fainter, one after the other.
    private func pagePhoto(_ photo: Int, number: Int, width: CGFloat, height: CGFloat) -> some View {
        let own = Self.ramp(settled, from: Double(number) * 0.15, over: 0.7)
        return Group {
            if let image = images[photo] {
                Image(uiImage: image).resizable().accessibilityIgnoresInvertColors().scaledToFill()
            } else {
                FilmStyle.cover
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        .scaleEffect(1.06 - 0.06 * own)
        .opacity(0.35 + 0.65 * own)
        .accessibilityHidden(true)
    }

    private static func ramp(_ value: Double, from start: Double, over seconds: Double = 0.5) -> Double {
        min(1, max(0, (value - start) / seconds))
    }
}

/// The town's map: drawn, muted, light, without Apple's points of interest; a warm dot where photos of the day were
/// taken, each spot once and joined by nothing; from a little wider to the region of the points (`CityDayFilm.mapStart`).
private struct CityDayMap: UIViewRepresentable {
    let points: [GeoCoordinate]
    let start: CityDayFilm.Region
    let end: CityDayFilm.Region
    let settled: Double

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        let drawn = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        drawn.pointOfInterestFilter = .excludingAll
        map.preferredConfiguration = drawn
        map.overrideUserInterfaceStyle = .light
        map.isUserInteractionEnabled = false
        map.showsCompass = false
        map.showsScale = false
        map.register(CityDayDot.self, forAnnotationViewWithReuseIdentifier: CityDayDot.identifier)
        map.delegate = context.coordinator
        map.addAnnotations(points.map { point in
            let dot = MKPointAnnotation()
            dot.coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            return dot
        })
        map.setRegion(region(settled), animated: false)
        context.coordinator.shown = settled
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        guard context.coordinator.shown != settled else { return }
        context.coordinator.shown = settled
        map.setRegion(region(settled), animated: false)
    }

    func makeCoordinator() -> CityDayMapCoordinator { CityDayMapCoordinator() }

    /// The way from `start` to `end`: the same middle, the spans shrinking evenly for the eye (geometrically).
    private func region(_ share: Double) -> MKCoordinateRegion {
        let latitude = start.latitudeSpan * pow(end.latitudeSpan / start.latitudeSpan, share)
        let longitude = start.longitudeSpan * pow(end.longitudeSpan / start.longitudeSpan, share)
        return MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: end.center.latitude, longitude: end.center.longitude),
                                  span: MKCoordinateSpan(latitudeDelta: latitude, longitudeDelta: longitude))
    }
}

@MainActor final class CityDayMapCoordinator: NSObject {
    var shown = -1.0
}

extension CityDayMapCoordinator: @preconcurrency MKMapViewDelegate {
    func mapView(_ mapView: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        mapView.dequeueReusableAnnotationView(withIdentifier: CityDayDot.identifier, for: annotation)
    }
}

/// A warm dot with a white ring where photos of the day were taken.
final class CityDayDot: MKAnnotationView {
    static let identifier = "cityday.dot"
    static let side: CGFloat = 14

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        backgroundColor = FilmStyle.hotLine
        layer.cornerRadius = Self.side / 2
        layer.borderColor = UIColor.white.cgColor
        layer.borderWidth = 2.5
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.3
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        isAccessibilityElement = false
        canShowCallout = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// What the city film says (German only in the demo, like the film's other probe texts).
@MainActor enum CityDayTexts {
    static func word(_ part: CityDayFilm.Daypart) -> String {
        switch part {
        case .morning: "morgens"
        case .midday: "mittags"
        case .evening: "abends"
        }
    }

    /// The day's date: on the photo's own clock where it is known (read in UTC), else as the iPhone's calendar reads it.
    static func date(_ film: CityDayFilm) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.setLocalizedDateFormatFromTemplate("EEEEdMMMMyyyy")
        if let clock = film.firstClock {
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            return formatter.string(from: clock)
        }
        return formatter.string(from: film.day)
    }

    /// „41 Fotos · 8:40 bis 21:18 Uhr“: the day's photos, all of them, and its hours where its clocks are known.
    static func numbers(_ film: CityDayFilm) -> String {
        let photos = FilmTexts.photos(film.count)
        guard let first = film.firstClock, let last = film.lastClock else { return photos }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "de_DE")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "H:mm"
        return "\(photos) · \(formatter.string(from: first)) bis \(formatter.string(from: last)) Uhr"
    }
}
