#if ALBUMIST_OWNER
import AlbumistSunWidget
import SwiftUI
import UIKit
import WidgetKit

/// The sun widget in its layers, back to front: the photo in the light of the hour, the sun with the date, the land before it, the words. A tap
/// changes the light to the evening's and lets the sun sink behind the land, all in one movement of less than two seconds (Apple's limit).
struct SunWidgetView: View {
    let entry: SunEntry
    @Environment(\.accessibilityReduceMotion) private var isCalm
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.redactionReasons) private var redaction

    private var now: SunWidgetTimeline.Entry { entry.now }

    var body: some View {
        let points = entry.size.points, stage = CGSize(width: points.width, height: points.height)
        // All places are worked out for one shape; an iPhone whose widget has a slightly different one cuts a little off at two edges.
        let grow = max(entry.room.width / stage.width, entry.room.height / stage.height)
        ZStack {
            ZStack(alignment: .topLeading) {
                if let scene = now.scene {
                    SunScene(scene: scene, now: now, size: entry.size, words: entry.words, isCalm: isCalm)
                } else {
                    SunUnprepared(now: now, size: entry.size, words: entry.words)
                }
            }
            .frame(width: stage.width, height: stage.height, alignment: .topLeading)
            .scaleEffect(grow)
            .frame(width: entry.room.width, height: entry.room.height)
            .clipped()
            SunWords(lines: entry.words.lines(now, size: entry.size), isSunk: now.isSunk, size: entry.size, isStrong: contrast == .increased)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            tap
        }
        .frame(width: entry.room.width, height: entry.room.height)
        .containerBackground(for: .widget) { Color(red: 0.13, green: 0.12, blue: 0.13) }
    }

    /// The pictures lie free, and a clear layer over all of it takes the tap: pictures inside a button turned grey (Mac trial 52217863028).
    /// Without a trip a tap opens Albumist, as iOS does by itself.
    @ViewBuilder private var tap: some View {
        let clear = Color.white.opacity(0.001).contentShape(Rectangle())
        // What iOS covers on the locked iPhone is not read out either.
        let spoken = Text(verbatim: entry.words.spoken(now, size: entry.size, hidesAppointment: redaction.contains(.privacy)))
        let hint = Text(verbatim: entry.words.hint(now))
        if entry.size.showsPhotos, now.isSunk, let film = now.scene?.trip.flatMap(SunWidgetLink.film(of:)) {
            Link(destination: film) { clear }.accessibilityLabel(spoken).accessibilityHint(hint)
        } else if entry.size.showsPhotos, now.scene?.trip != nil {
            SunSets(size: entry.size) { clear }
                .accessibilityLabel(spoken)
                .accessibilityHint(hint)
        } else {
            clear.accessibilityElement().accessibilityLabel(spoken).accessibilityHint(hint)
        }
    }
}

/// How the sun sets and comes back. A curve each for across and down: together they are the arc of a real sunset.
private enum SunMoves {
    static let across = Animation.easeOut(duration: 1.8), down = Animation.easeInOut(duration: 1.8)
    static let light = Animation.easeInOut(duration: 1.7)
    /// The date goes at once, the sign to play comes when the sun is nearly down.
    static func date(_ isSunk: Bool) -> Animation { isSunk ? .easeOut(duration: 0.5) : .easeIn(duration: 0.6).delay(1.1) }
    static func play(_ isSunk: Bool) -> Animation { isSunk ? .easeOut(duration: 0.5).delay(1.3) : .easeOut(duration: 0.3) }
    static let calm = Animation.easeInOut(duration: 0.8)
    /// How much is left of what has faded: nothing the eye sees. At 0 iOS seems to leave a picture out of the new state altogether, and then it
    /// went at once instead of fading (his iPhone, 28 December 2026, Z744).
    static let gone = 0.01
}

/// Everything of a prepared photo, on the stage its places are worked out for.
private struct SunScene: View {
    let scene: SunWidgetPlan.Scene
    let now: SunWidgetTimeline.Entry
    let size: SunWidgetSize
    let words: SunWidgetWords
    let isCalm: Bool

    private var day: SunWidgetPlan.Picture { scene.pictures[now.picture] }
    private var evening: SunWidgetPlan.Picture { scene.pictures[now.sunkPicture] }

    var body: some View {
        let light = isCalm ? SunMoves.calm : SunMoves.light
        SunLayer(scene: scene, layer: "back", number: now.picture, box: nil, size: size)
        if now.isSunk {
            SunLayer(scene: scene, layer: "back", number: now.sunkPicture, box: nil, size: size).transition(.opacity.animation(light))
        }
        disc
        // Stays when the sun has set: until the evening's land is there, it alone hides the sun. That one covers it then, on every side.
        SunLayer(scene: scene, layer: "front", number: now.picture, box: day.front, size: size)
        if now.isSunk {
            SunLayer(scene: scene, layer: "front", number: now.sunkPicture, box: evening.front, size: size).transition(.opacity.animation(light))
        }
    }

    /// The sun with what it carries, moved as one: its middle lies in the corner of the stage and is brought to its place from there. With
    /// „Bewegung reduzieren“ nothing travels: one sun fades where it stands, the other comes where it sets.
    @ViewBuilder private var disc: some View {
        let place = now.isSunk ? evening : day, points = size.points
        if isCalm {
            ZStack(alignment: .topLeading) { byDay }.offset(x: day.x * points.width, y: day.y * points.height)
            ZStack(alignment: .topLeading) { byEvening }.offset(x: evening.x * points.width, y: evening.y * points.height)
        } else {
            ZStack(alignment: .topLeading) {
                byDay
                byEvening
            }
            .offset(x: place.x * points.width)
            .animation(SunMoves.across, value: now.isSunk)
            .offset(y: place.y * points.height)
            .animation(SunMoves.down, value: now.isSunk)
        }
    }

    @ViewBuilder private var byDay: some View {
        if isCalm {
            sun(day, now.picture).opacity(now.isSunk ? SunMoves.gone : 1).animation(SunMoves.calm, value: now.isSunk)
        } else {
            // On the way down the evening's sun comes over it, so that there is a sun at every moment; a little smaller it does not look out.
            sun(day, now.picture).scaleEffect(now.isSunk ? 0.92 : 1, anchor: .topLeading).animation(SunMoves.light, value: now.isSunk)
        }
        SunDate(date: now.date, words: words, radius: size.radius, ink: day.isNight ? ink(day, now.picture) : nil)
            .opacity(now.isSunk ? SunMoves.gone : 1)
            .animation(isCalm ? SunMoves.calm : SunMoves.date(now.isSunk), value: now.isSunk)
    }

    @ViewBuilder private var byEvening: some View {
        if scene.trip != nil {
            sun(evening, now.sunkPicture).opacity(now.isSunk ? 1 : SunMoves.gone).animation(isCalm ? SunMoves.calm : SunMoves.light, value: now.isSunk)
            SunPlay(radius: size.radius, ink: evening.isNight ? ink(evening, now.sunkPicture) : nil)
                .opacity(now.isSunk ? 1 : SunMoves.gone)
                .animation(isCalm ? SunMoves.calm : SunMoves.play(now.isSunk), value: now.isSunk)
        }
    }

    private func sun(_ picture: SunWidgetPlan.Picture, _ number: Int) -> some View {
        SunLayer(scene: scene, layer: "sun", number: number, box: around(picture), size: size)
    }

    /// Where the moon is lit and what stands on it is dark, as large as the moon's own layer.
    private func ink(_ picture: SunWidgetPlan.Picture, _ number: Int) -> SunLayer {
        SunLayer(scene: scene, layer: "ink", number: number, box: around(picture), size: size)
    }

    /// The sun's layer seen from the sun's middle.
    private func around(_ picture: SunWidgetPlan.Picture) -> SunWidgetPlan.Box {
        .init(x: picture.sun.x - picture.x, y: picture.sun.y - picture.y, width: picture.sun.width, height: picture.sun.height)
    }
}

/// One picture Albumist prepared, where it belongs on the stage; without a `box` it fills it. In its own colours on a tinted or clear Home
/// Screen too.
private struct SunLayer: View {
    let scene: SunWidgetPlan.Scene
    let layer: String
    let number: Int
    let box: SunWidgetPlan.Box?
    let size: SunWidgetSize

    var body: some View {
        let points = size.points, box = box ?? .init(x: 0, y: 0, width: 1, height: 1)
        if let image = read() {
            Image(uiImage: image)
                .resizable()
                .widgetAccentedRenderingMode(.fullColor)
                .accessibilityIgnoresInvertColors()
                .frame(width: box.width * points.width, height: box.height * points.height)
                .offset(x: box.x * points.width, y: box.y * points.height)
                .id("\(scene.name) \(number) \(layer)")
        }
    }

    /// Read for every drawing; the last one after a tap is the time the report names.
    private func read() -> UIImage? {
        guard let file = SunWidgetStore.folder?.file(layer, of: number, in: scene.name), let image = UIImage(contentsOfFile: file.path) else { return nil }
        SunWidgetStore.change { $0.drew(size, at: .now, memory: SunWidgetStore.memory()) }
        return image
    }
}

/// What stands on the moon: dark where it is lit and light where it is not (`SunWidgetMoon.ink`).
private struct OnMoon<Sign: View>: View {
    let ink: SunLayer
    @ViewBuilder let sign: (Color) -> Sign

    var body: some View {
        ZStack(alignment: .topLeading) {
            sign(Color(red: 0.86, green: 0.89, blue: 0.96))
            sign(Color(red: 0.05, green: 0.08, blue: 0.18)).mask(alignment: .topLeading) { ink }
        }
    }
}

/// Weekday and day in the middle of the sun, which lies in the corner of its surroundings.
private struct SunDate: View {
    let date: Date
    let words: SunWidgetWords
    let radius: Double
    let ink: SunLayer?

    var body: some View {
        if let ink {
            OnMoon(ink: ink) { figures($0) }
        } else {
            figures(Color(red: 0.30, green: 0.15, blue: 0.05))
        }
    }

    private func figures(_ color: Color) -> some View {
        VStack(spacing: -radius * 0.06) {
            Text(verbatim: words.weekday(date)).font(.system(size: radius * 0.27, weight: .bold))
            Text(verbatim: words.day(date)).font(.system(size: radius, weight: .bold))
        }
        .foregroundStyle(color)
        .lineLimit(1)
        .dynamicTypeSize(.large)
        .frame(width: radius * 2, height: radius * 2)
        .offset(x: -radius, y: -radius * 1.03)
    }
}

/// The sign to play on the half of the sun that still shows.
private struct SunPlay: View {
    let radius: Double
    let ink: SunLayer?

    var body: some View {
        if let ink {
            OnMoon(ink: ink) { sign($0) }
        } else {
            sign(Color(red: 0.35, green: 0.10, blue: 0.02))
        }
    }

    private func sign(_ color: Color) -> some View {
        Image(systemName: "play.fill")
            .font(.system(size: radius * 0.5))
            .foregroundStyle(color)
            .frame(width: radius, height: radius)
            .offset(x: -radius * 0.48, y: -radius * 0.90)
    }
}

/// The two lines at the foot.
private struct SunWords: View {
    let lines: SunWidgetWords.Lines
    let isSunk: Bool
    let size: SunWidgetSize
    let isStrong: Bool
    /// Grows with the iPhone's type size.
    @ScaledMetric private var grown = 1.0

    var body: some View {
        VStack(alignment: size == .small ? .center : .leading, spacing: 1) {
            // Its own line for every text, so that the old one fades and the new one comes, instead of one running into the other.
            Text(verbatim: lines.first)
                .font(.system(size: first * grown, weight: isSunk ? .bold : .semibold))
                .privacySensitive(lines.isPrivate)
                .id(lines.first)
                .transition(.opacity.animation(.easeInOut(duration: 0.6)))
            if let second = lines.second {
                Text(verbatim: second)
                    .font(.system(size: (size == .large ? 14.5 : 13.5) * grown, weight: .medium))
                    .opacity(isStrong ? 1 : 0.9)
                    .id(second)
                    .transition(.opacity.animation(.easeInOut(duration: 0.6)))
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(isStrong ? 0.9 : 0.45), radius: isStrong ? 2 : 3)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, size == .large ? 22 : size == .medium ? 20 : 10)
        .padding(.bottom, size == .large ? 16 : 13)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: size == .small ? .bottom : .bottomLeading)
        .background(alignment: .bottom) {
            if isStrong {
                LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom).frame(height: size == .large ? 96 : 74)
            }
        }
        .accessibilityHidden(true)
    }

    private var first: Double {
        switch size {
        case .small: 13.5
        case .medium: isSunk ? 22 : 17
        case .large: isSunk ? 28 : 18
        }
    }
}

/// Before Albumist has prepared a photo: a plain evening sky, drawn here, and the date all the same.
private struct SunUnprepared: View {
    let now: SunWidgetTimeline.Entry
    let size: SunWidgetSize
    let words: SunWidgetWords

    var body: some View {
        let points = size.points
        let sky = [Color(red: 0.36, green: 0.36, blue: 0.52), Color(red: 0.93, green: 0.58, blue: 0.36), Color(red: 0.30, green: 0.18, blue: 0.20)]
        LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
            .frame(width: points.width, height: points.height)
        ZStack(alignment: .topLeading) {
            Circle()
                .fill(Color(red: 1, green: 0.93, blue: 0.72))
                .frame(width: size.radius * 2, height: size.radius * 2)
                .offset(x: -size.radius, y: -size.radius)
            SunDate(date: now.date, words: words, radius: size.radius, ink: nil)
        }
        .offset(x: points.width / 2, y: points.height * 0.42)
    }
}
#endif
