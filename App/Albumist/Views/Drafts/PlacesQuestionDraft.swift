import SwiftUI
import UIKit

/// Draft of point 3 of the app review A159 (Fuchs 17.12.2026, E30-90, changes E30-20): Albumist starts without the
/// question „Wie genau sollen deine Orte sein?“, on the safe way (countries and regions, nothing leaves the iPhone); the
/// question comes with the first trip, as a picture: the trip as it is now beside the same trip with its places and its
/// film, one sentence on what goes to Apple's map service, and the two answers. Only for the draft's pictures
/// (`DraftA159Probe`): nothing in the app sets `PlacesQuestionDraft.shown`, so the start page never shows it. German only,
/// as the film's probes (the words are the draft's, not yet in the catalog).
///
/// Before the choice the iPhone knows the trip's region and where its photos were taken, not its towns (they come from
/// Apple's map service, which is the question): so the right picture shows the trip's places as points of its route and
/// counts them, without names.
@MainActor
enum PlacesQuestionDraft {
    /// The trip the card shows; set by the probe only.
    static var shown: Example?
    /// The card after „Mit Städten“: the towns are looked up.
    static var working = false

    struct Example {
        var cover: UIImage?
        /// The trip's name as the iPhone knows it without Apple's map service (its region).
        var region: String
        /// The trip's time.
        var when: String
        /// Where its places are, from 0 to 1 across and down the picture (worked out on the iPhone from the photos'
        /// coordinates), in the trip's order.
        var route: [CGPoint]
    }
}

/// The card's place on the start page: under „Dein Zuhause?“, above everything else.
struct PlacesQuestionDraftSlot: View {
    var body: some View {
        if let example = PlacesQuestionDraft.shown {
            PlacesQuestionDraftCard(example: example, working: PlacesQuestionDraft.working)
        }
    }
}

/// „Deine Reisen mit Städten und Film?“: two pictures of the same trip side by side, each with its answer under it.
struct PlacesQuestionDraftCard: View {
    let example: PlacesQuestionDraft.Example
    let working: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Card {
            Label {
                Text(verbatim: "Deine Reisen mit Städten und Film?")
            } icon: {
                IconTile(systemName: "map.fill", tint: Theme.accent)
            }
            .font(.headline)
            .labelStyle(WholeWordsLabelStyle(alignment: .leading))
            .accessibilityAddTraits(.isHeader)
            if working {
                workingRows
            } else {
                choices
                // What leaves the iPhone, in the text's own colour and readable size (A144, D-65).
                Text(verbatim: "Dafür gehen die Aufnahmeorte deiner Fotos an Apples Kartendienst, nie ein Foto.")
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: "Jederzeit änderbar in den Einstellungen unter „Datenschutz“.")
                    .font(.footnote)
                    .foregroundStyle(.noteText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("placesQuestion.card")
    }

    /// Side by side; one under the other at the accessibility sizes, the trip as it is first.
    private var choices: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Spacing.l))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.m))
        return layout {
            choice(online: false)
            choice(online: true)
        }
    }

    private func choice(online: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            PlacesChoicePicture(example: example, online: online)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: online ? "\(example.route.count) Orte" : example.region)
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: online ? "\(example.when) · Film" : example.when)
                    .font(.footnote)
                    .foregroundStyle(.noteText)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Button {} label: {
                Text(verbatim: online ? "Mit Städten" : "Ohne Städte")
            }
            .buttonStyle(CardActionButtonStyle())
            .environment(\.cardActionFillsWidth, true)
            .accessibilityIdentifier(online ? "placesQuestion.online" : "placesQuestion.keep")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// After „Mit Städten“: the card stays until the towns are there, then goes; the trips take their towns' names.
    private var workingRows: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            ProgressView(value: 0.35)
                .tint(Theme.accent)
            Text(verbatim: "Städte werden gesucht. Deine Fotos bleiben auf dem iPhone.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// One of the two pictures: the trip's photo; with towns also its places joined as a route and the film's ▶.
private struct PlacesChoicePicture: View {
    let example: PlacesQuestionDraft.Example
    let online: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.tile + 4, style: .continuous)
        Color.gray.opacity(0.25)
            .aspectRatio(4 / 3, contentMode: .fit)
            .overlay {
                if let cover = example.cover {
                    Image(uiImage: cover)
                        .resizable()
                        .accessibilityIgnoresInvertColors()
                        .scaledToFill()
                }
            }
            .overlay {
                if online { route }
            }
            .overlay(alignment: .topTrailing) {
                if online { play }
            }
            .clipShape(shape)
            .accessibilityHidden(true)
    }

    /// The places where the trip's photos were taken, joined in the trip's order, over a soft dark ground.
    private var route: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let points = example.route.map { CGPoint(x: 0.12 * size.width + $0.x * 0.76 * size.width,
                                                     y: 0.30 * size.height + $0.y * 0.58 * size.height) }
            ZStack {
                LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                }
                .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                ForEach(points.indices, id: \.self) { index in
                    Circle()
                        .fill(Color(red: 1.0, green: 0.80, blue: 0.52))
                        .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                        .frame(width: 11, height: 11)
                        .position(points[index])
                }
            }
        }
    }

    private var play: some View {
        Image(systemName: "play.fill")
            .font(.caption.weight(.bold))
            .foregroundStyle(.black)
            .frame(width: 30, height: 30)
            .background(.white, in: Circle())
            .padding(Theme.Spacing.s)
    }
}
