import SwiftUI
import AlbumistCore

/// Over the tabs while the first analysis shows the journey (`AppModel.timeJourney`): nothing under it answers or is read out meanwhile.
struct JourneyOverTheApp: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .accessibilityHidden(model.timeJourney != nil)
            .overlay {
                if let show = model.timeJourney { TimeJourneyView(show: show).id(show.id) }
            }
    }
}

/// Where the last photo of the journey lands: on the photo of the first trip found (`TimeJourneyShow.firstCard`). On the whole shelf
/// (`CardShelf`), whose first card stands at its left margin: a card in it measured itself only on the second shelf of the app, never on the
/// first one, which is the one every new user sees (Mac run 51539492875).
struct JourneyLandingPlace: ViewModifier {
    /// The shelf „Schon gefunden“ of the first analysis.
    var isOn: Bool
    /// The card's share of the shelf, and width by height of its photo, which lies at the card's upper edge.
    var share: CGFloat
    var aspect: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var place = Place()

    /// What the shelf measured last: no view draws anew for it while the page scrolls.
    private final class Place { var photo: CGRect? }

    func body(content: Content) -> some View {
        let share = share, aspect = aspect, isLargest = typeSize.isAccessibilitySize, margin = Theme.Spacing.l
        content
            .onGeometryChange(for: CGRect.self) { space in
                let shelf = space.frame(in: .global)
                let width = isLargest ? shelf.width - 2 * margin : CardShelfMetrics.cardWidth(shelf: shelf.width, margin: margin, share: share)
                return CGRect(x: shelf.minX + margin, y: shelf.minY, width: width, height: width / aspect)
            } action: { photo in
                place.photo = photo
                tell()
            }
            // The next run may bring the journey over a page that stands there already, and the analysis may end under it.
            .onChange(of: model.timeJourney?.id) { tell() }
            .onChange(of: isOn) { tell() }
            .onDisappear { model.timeJourney?.firstCard(nil, on: ObjectIdentifier(place)) }
    }

    private func tell() { model.timeJourney?.firstCard(isOn ? place.photo : nil, on: ObjectIdentifier(place)) }
}

/// Only for one Mac proof: what the card itself says (see above).
struct JourneyCardNote: ViewModifier {
    var isFirst: Bool
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let isFirst = isFirst
        content.onGeometryChange(for: CGRect?.self) { isFirst ? $0.frame(in: .global) : nil } action: { card in
            model.timeJourney?.cardNotes.append("\(card.map { "\($0)" } ?? "not first")")
        }
    }
}

/// „Deine Zeitreise“ in the settings: once the analysis went through and there is one.
struct JourneySettingsSection: View {
    @Environment(AppModel.self) private var model
    @State private var show: TimeJourneyShow?
    /// None of its photos is on this iPhone right now.
    @State private var hasNoPhotos = false

    var body: some View {
        Section {
            if model.hasJourney {
                Button {
                    hasNoPhotos = false
                    let again = TimeJourneyShow(.again)
                    again.onEnd = { [weak again] in
                        hasNoPhotos = again?.foundNothing == true
                        var still = Transaction()
                        still.disablesAnimations = true
                        withTransaction(still) { show = nil }
                    }
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) { show = again }
                } label: {
                    Label("Zeitreise ansehen", systemImage: "play.circle")
                }
                .accessibilityIdentifier("settings.journey")
            }
        } footer: {
            if model.hasJourney {
                if hasNoPhotos {
                    Text("Die Fotos dafür liegen gerade nur in iCloud.")
                } else {
                    Text("Ein Flug durch deine Reisejahre.")
                }
            }
        }
        .task { await model.findJourneyAgain() }
        .fullScreenCover(item: $show) { show in
            TimeJourneyView(show: show)
                .preferredColorScheme(.dark)
                .presentationBackground(.clear)
                .task { await model.fillJourney(show) }
        }
    }
}
