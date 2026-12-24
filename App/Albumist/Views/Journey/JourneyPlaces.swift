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

/// Where the last photo of the journey lands: on the photo of the first trip found (`TimeJourneyShow.firstCard`).
struct JourneyLandingPlace: ViewModifier {
    /// The first card of the shelf.
    var isFirst: Bool
    /// Width by height of its photo, which lies at the card's upper edge.
    var aspect: CGFloat
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        let isFirst = isFirst, aspect = aspect
        content
            .onGeometryChange(for: CGRect?.self) { space in
                guard isFirst else { return nil }
                let card = space.frame(in: .global)
                return CGRect(x: card.minX, y: card.minY, width: card.width, height: card.width / aspect)
            } action: { photo in
                if let photo { model.timeJourney?.firstCard = photo }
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
