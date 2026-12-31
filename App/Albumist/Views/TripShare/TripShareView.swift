import SwiftUI
import AlbumistCore
import AlbumistMap

/// „Als Bild teilen“ (A68): the picture of one trip as it will be shared, the photos offered for it, and „Teilen“. From the trip's page and from
/// the end of its film. The sheet says it when a trip has no picture, so the button never goes without a word.
struct TripShareSheet: View {
    var trip: AlbumistID
    @State private var share: TripShare
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    init(trip: AlbumistID, share: TripShare? = nil) {
        self.trip = trip
        _share = State(initialValue: share ?? TripShare())
    }

    var body: some View {
        NavigationRoot {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
                .navigationTitle("Als Bild teilen")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { dismiss() } label: { Image(systemName: "xmark") }
                            .accessibilityLabel(Text("Schließen"))
                            .accessibilityIdentifier("tripShare.close")
                    }
                }
        }
        .task { await share.load(trip, in: model) }
    }

    @ViewBuilder
    private var content: some View {
        switch share.state {
        case .loading: ProgressView().controlSize(.large).accessibilityLabel(Text("Bild wird geladen")).accessibilityIdentifier("tripShare.loading")
        case .refused(let why): TripShareRefusal(why: why)
        case .ready(let page): TripSharePreview(share: share, page: page)
        }
    }
}

/// The share sign on a trip's page.
struct TripShareButton: View {
    var action: () -> Void

    var body: some View {
        Button("Als Bild teilen", systemImage: "square.and.arrow.up", action: action)
            .labelStyle(.iconOnly)
            .accessibilityIdentifier("tripShare.open")
    }
}

/// Why this trip has no picture.
private struct TripShareRefusal: View {
    var why: TripPicture.Refusal

    var body: some View {
        ContentUnavailableView {
            Label("Von dieser Reise gibt es kein Bild", systemImage: "house")
                .accessibilityIdentifier("tripShare.none")
        } description: {
            switch why {
            case .nearHome: Text("Sie war nah an deinem Zuhause. So kann niemand daran erkennen, wo du wohnst.")
            case .placeUnknown: Text("Albumist weiß nicht genau, wo sie war. So kann niemand daran erkennen, wo du wohnst.")
            }
        }
    }
}

/// The preview, the row of photos, the note and „Teilen“. At the accessibility text sizes the preview keeps the sheet's width and scrolls with the
/// rest, only „Teilen“ stays at the bottom.
private struct TripSharePreview: View {
    var share: TripShare
    var page: TripSharePage
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: Theme.Spacing.l) {
                        TripShareStage(share: share, page: page, drawn: reduceMotion ? 1 : share.drawn, canMove: false)
                            .aspectRatio(TripShareCard.size.width / TripShareCard.size.height, contentMode: .fit)
                            .padding(.horizontal, Theme.Spacing.s)
                        TripSharePhotoRow(share: share, page: page)
                        note
                    }
                    .padding(Theme.Spacing.l)
                }
                .safeAreaInset(edge: .bottom) { shareBar }
            } else {
                VStack(spacing: Theme.Spacing.l) {
                    TripShareStage(share: share, page: page, drawn: reduceMotion ? 1 : share.drawn, canMove: true)
                    TripSharePhotoRow(share: share, page: page)
                    note
                    button
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.top, Theme.Spacing.s)
                .padding(.bottom, Theme.Spacing.l)
            }
        }
        .onAppear {
            // Once: not again after a look at all photos.
            guard share.drawn == 0 else { return }
            withAnimation(.easeInOut(duration: 1.4).delay(0.25)) { share.drawn = 1 }
        }
    }

    private var note: some View {
        let isRoute = if case .route = share.picture?.way { true } else { false }
        return Group {
            if !share.knowsHome {
                Text("Geteilt wird genau dieses Bild.")
            } else if isRoute {
                Text("Die Route zeigt nur Städte, nie dein Zuhause. Geteilt wird genau dieses Bild.")
            } else {
                Text("Dein Zuhause steht nie drauf. Geteilt wird genau dieses Bild.")
            }
        }
        .font(.footnote).foregroundStyle(.noteText).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("tripShare.note")
    }

    private var shareBar: some View {
        button
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.s)
            .background(Theme.background)
            .pinnedBar()
    }

    private var button: some View {
        ShareLink(item: image, preview: SharePreview(Text(verbatim: page.title.lines.joined(separator: " ")), image: Image("AppIconImage"))) {
            Label("Teilen", systemImage: "square.and.arrow.up").onFillLabel().frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.fill)
        .controlSize(.large)
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("tripShare.go")
    }

    private var image: TripShareImage {
        var measured = TripPictureMeasurement(share.picture?.way ?? .none, drawing: share.photo == nil ? page.alone : page.underPhoto)
        if let photo = share.photo {
            measured.photo = share.picture?.photos.contains(photo.id) == true ? .offered : .chosen
            measured.pixels = Int(max(photo.image.size.width, photo.image.size.height) * photo.image.scale)
        }
        return TripShareImage(page: page, photo: share.photo, measured: measured)
    }
}

/// The picture as large as there is room, its photo moved with the finger.
private struct TripShareStage: View {
    var share: TripShare
    var page: TripSharePage
    var drawn: Double
    var canMove: Bool
    /// Where the photo lay when the finger came down.
    @State private var start: TripPicturePhoto?

    var body: some View {
        GeometryReader { space in
            let card = TripShareCard.size, scale = max(0.01, min(space.size.width / card.width, space.size.height / card.height))
            TripShareCard(page: page, photo: share.photo, drawn: drawn)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: card.width * scale, height: card.height * scale, alignment: .topLeading)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
                // Before the sheet's own drag, which would close it.
                .highPriorityGesture(moving(scale), isEnabled: canMove && share.photo != nil)
                .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Bild: \(page.spoken)"))
                .accessibilityAddTraits(.isImage)
                .accessibilityActions { moves }
                .accessibilityIdentifier("tripShare.preview")
        }
    }

    private func moving(_ scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { drag in
                guard let from = start ?? share.photo?.crop else { return }
                start = from
                share.move(from: from, x: drag.translation.width / scale, y: drag.translation.height / scale)
            }
            .onEnded { _ in start = nil }
    }

    /// The same for VoiceOver and Switch Control, a sixth of the picture at a time.
    @ViewBuilder
    private var moves: some View {
        if let crop = share.photo?.crop {
            if crop.canMoveUpAndDown {
                Button("Foto nach oben schieben") { share.move(from: crop, x: 0, y: -65) }
                Button("Foto nach unten schieben") { share.move(from: crop, x: 0, y: 65) }
            }
            if crop.canMoveSideways {
                Button("Foto nach links schieben") { share.move(from: crop, x: -65, y: 0) }
                Button("Foto nach rechts schieben") { share.move(from: crop, x: 65, y: 0) }
            }
        }
    }
}

/// "Ohne Foto", up to four photos, "Alle Fotos".
private struct TripSharePhotoRow: View {
    var share: TripShare
    var page: TripSharePage

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            tile(chosen: share.choice == .noPhoto, caption: Text("Ohne Foto")) { share.choose(.noPhoto) } content: {
                let scale = TripShareTile.size.width / TripShareCard.size.width
                TripShareCard(page: page).scaleEffect(scale, anchor: .topLeading)
                    .frame(width: TripShareTile.size.width, height: TripShareTile.size.height, alignment: .topLeading)
            }
            .accessibilityLabel(Text("Ohne Foto"))
            .accessibilityIdentifier("tripShare.noPhoto")
            ForEach(Array(share.suggestions.enumerated()), id: \.element) { index, id in
                Spacer(minLength: 0)
                tile(chosen: share.choice == .photo(id)) { share.choose(.photo(id)) } content: {
                    if let photo = share.photo(of: id) {
                        Image(uiImage: photo.image).resizable().accessibilityIgnoresInvertColors().scaledToFill()
                    }
                }
                .accessibilityLabel(Text("Foto \(index + 1) von \(share.suggestions.count)"))
                .accessibilityIdentifier("tripShare.photo")
            }
            if share.isLooking {
                ForEach(share.suggestions.count..<max(TripShare.offered, share.suggestions.count), id: \.self) { _ in
                    Spacer(minLength: 0)
                    ThumbnailGround().frame(width: TripShareTile.size.width, height: TripShareTile.size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(5)
                        .accessibilityHidden(true)
                }
            }
            if !share.days.isEmpty {
                Spacer(minLength: 0)
                NavigationLink { TripSharePhotosView(share: share) } label: {
                    Image(systemName: "square.grid.2x2.fill").font(.system(size: 18)).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(uiColor: .tertiarySystemFill))
                        .modifier(TripShareTile(isChosen: false))
                }
                .modifier(TripShareCaption(words: Text("Alle Fotos")))
                .accessibilityLabel(Text("Alle Fotos"))
                .accessibilityIdentifier("tripShare.all")
            }
        }
        .frame(maxWidth: 420)
        .sensoryFeedback(.selection, trigger: share.choice)
    }

    private func tile(chosen: Bool, caption: Text? = nil, action: @escaping () -> Void, @ViewBuilder content: () -> some View) -> some View {
        Button(action: action) { content().modifier(TripShareTile(isChosen: chosen)) }
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .modifier(TripShareCaption(words: caption))
    }
}

/// One tile of the row, with a ring round the chosen one.
private struct TripShareTile: ViewModifier {
    static let size = CGSize(width: 45, height: 60)
    var isChosen: Bool

    func body(content: Content) -> some View {
        content
            .frame(width: Self.size.width, height: Self.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .padding(5)
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2.5).opacity(isChosen ? 1 : 0)
            }
            .contentShape(Rectangle())
    }
}

/// The words under a tile, wider than it; at the accessibility sizes VoiceOver and the picture on it say them.
private struct TripShareCaption: ViewModifier {
    var words: Text?
    /// A line of words and a little room.
    @ScaledMetric(relativeTo: .caption) private var room = 19
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .buttonStyle(.plain)
            .padding(.bottom, typeSize.isAccessibilitySize ? 0 : room)
            .overlay(alignment: .bottom) {
                if let words, !typeSize.isAccessibilitySize {
                    words.font(.caption).foregroundStyle(.noteText).fixedSize().accessibilityHidden(true)
                }
            }
    }
}
