import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// "Dein Reisepass ist da" and "Neues Land!" over the start page (draft 2, kept in draft 3, E30-109): the passport on a stage of the
/// user's own photo, blurred and dark, and at the end its way to the tile. What happens when: `PassportMomentShow`.
struct PassportMomentView: View {
    @State private var show: PassportMomentShow
    /// The new country's trip plays as a film (nil: no button for it), and whether it waits for the full version.
    var filmIsLocked: Bool?
    /// Where the closed passport lies on its tile, on screen; nil while none is there.
    var tile: () -> PassportLanding?
    var onClose: (PassportMomentShow.Answer) -> Void
    @State private var target: PassportLanding?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.dynamicTypeSize) private var typeSize
    @AccessibilityFocusState private var readsWords: Bool

    init(show: PassportMomentShow, filmIsLocked: Bool?, tile: @escaping () -> PassportLanding?, onClose: @escaping (PassportMomentShow.Answer) -> Void) {
        _show = State(initialValue: show)
        (self.filmIsLocked, self.tile, self.onClose) = (filmIsLocked, tile, onClose)
    }

    var body: some View {
        GeometryReader { space in
            let whole = space.size, layout = Layout(screen: whole, isLargestText: typeSize.isAccessibilitySize)
            ZStack(alignment: .top) {
                PassportStage(countries: show.stamped, shown: show.stage).opacity(show.isDark ? 1 : 0)
                book(layout)
                words(layout, bottom: space.safeAreaInsets.bottom)
                    .padding(.top, layout.wordsTop)
                    .frame(height: whole.height, alignment: .top)
            }
            .frame(width: whole.width, height: whole.height)
            .contentShape(Rectangle())
            .onTapGesture { show.skip() }
            .task {
                guard let answer = await show.run() else { return }
                // A tile off the screen (a page that did not scroll) is no place to fly to.
                target = answer == .film ? nil : tile().flatMap { CGRect(origin: .zero, size: whole).contains($0.rect) ? $0 : nil }
                await show.close(ontoTile: target != nil)
                guard !Task.isCancelled else { return }
                onClose(answer)
            }
        }
        // Outside the reader, which then covers the whole screen and still knows its safe area.
        .ignoresSafeArea()
        .sensoryFeedback(trigger: show.impacts) { _, _ in .impact(weight: show.country == nil ? .light : .heavy, intensity: 0.9) }
        .accessibilityAction(.escape) { show.answer(.done) }
        .environment(\.layoutDirection, .leftToRight)
        .onChange(of: show.hasWords) { _, are in if are { readsWords = true } }
    }

    /// Where everything stands: the book a little above the middle, as large as it may be over the words.
    struct Layout: Equatable {
        static let closed = CGSize(width: 186, height: 260.4)
        var middle: CGPoint
        var near: CGFloat
        var wordsTop: CGFloat

        init(screen: CGSize, isLargestText: Bool) {
            near = min((isLargestText ? 0.4 : 0.53) * screen.height / Self.closed.height, (screen.width - 56) / Self.closed.width)
            middle = CGPoint(x: screen.width / 2, y: screen.height * (isLargestText ? 0.3 : 0.392))
            wordsTop = middle.y + near * Self.closed.height / 2 + max(10, screen.height * 0.03)
        }
    }

    // MARK: The book

    private func book(_ layout: Layout) -> some View {
        let page = PassportStyle.page, small = Layout.closed.width / page.width, place = show.place
        let isOnTile = place == .tile, rect = target?.rect ?? CGRect(origin: layout.middle, size: .zero)
        let scale = switch place {
        case .below: small * 0.92
        case .closed, .open: small
        case .near: small * layout.near
        case .tile: rect.width / page.width
        }
        let middle = switch place {
        case .below: CGPoint(x: layout.middle.x, y: layout.middle.y + 30)
        case .closed, .near: layout.middle
        // The spine in the middle of the screen, a page on either side.
        case .open: CGPoint(x: layout.middle.x + Layout.closed.width / 2, y: layout.middle.y)
        case .tile: CGPoint(x: rect.midX, y: rect.midY)
        }
        return PassportMomentBook(show: show, corner: isOnTile ? page.width * 0.1 : 15)
            .rotation3DEffect(.degrees(isOnTile ? target?.back ?? 0 : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.1)
            .rotationEffect(.degrees(isOnTile ? target?.turn ?? 0 : 0))
            .scaleEffect(scale)
            .position(middle)
            .opacity(show.bookOpacity)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: The words

    private func words(_ layout: Layout, bottom: CGFloat) -> some View {
        ZStack(alignment: .top) {
            if let line = show.line {
                (Text(verbatim: PassportStyle.countryName(line.code)).fontWeight(.semibold)
                    + Text(verbatim: " \(String(line.firstDay.year))").foregroundStyle(.white.opacity(0.8)))
                    .font(.title2).monospacedDigit().lineLimit(2).minimumScaleFactor(0.7)
                    .contentTransition(.opacity)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
            VStack(spacing: Theme.Spacing.m) {
                if show.hasWords { headline.transition(.opacity) }
                Spacer(minLength: 0)
                if show.hasButtons {
                    buttons.transition(.opacity)
                } else if show.canSkip {
                    Button { show.skip() } label: {
                        Text("Überspringen").font(.subheadline.weight(.medium)).padding(.horizontal, 18).frame(minHeight: 44)
                            .background(.white.opacity(contrast == .increased ? 0.3 : 0.16), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("passport.moment.skip")
                    .transition(.opacity)
                }
            }
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 480)
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.bottom, max(bottom, Theme.Spacing.m) + Theme.Spacing.s)
        .frame(maxWidth: .infinity)
    }

    private var headline: some View {
        VStack(spacing: 2) {
            (show.country == nil ? Text("Dein Reisepass ist da") : Text("Neues Land"))
                .font(.footnote.weight(.semibold)).tracking(1.5).textCase(.uppercase).foregroundStyle(.white.opacity(0.85))
            if let country = show.country {
                Text("Dein \(PassportWords.ordinal(country.number)) Land").font(.largeTitle.weight(.bold))
                Text(verbatim: PassportStyle.countryName(country.code)).font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
            } else {
                Text("\(show.passport.countries.count) Länder").font(.largeTitle.weight(.bold)).monospacedDigit()
                if let since = show.passport.overview().sinceYear {
                    Text("seit \(String(since)), aus deinen Fotos").font(.title3.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
                }
            }
        }
        .minimumScaleFactor(0.6)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($readsWords)
        .accessibilityIdentifier("passport.moment.words")
    }

    private var buttons: some View {
        VStack(spacing: Theme.Spacing.xs) {
            if let filmIsLocked {
                Button { show.answer(.film) } label: {
                    Label { Text("Film abspielen") } icon: { FilmPlayGlyph(locked: filmIsLocked) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("passport.moment.film")
            }
            Button { show.answer(.done) } label: {
                (filmIsLocked == nil ? Text("Weiter") : Text("Fertig")).font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("passport.moment.done")
        }
    }
}

/// The passport of a moment, in the points of its page: the page on the right, and the cover, whose back is the overview.
private struct PassportMomentBook: View {
    var show: PassportMomentShow
    var corner: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let page = PassportStyle.page, passport = show.passport
        let shape = UnevenRoundedRectangle(topLeadingRadius: corner / 2, bottomLeadingRadius: corner / 2, bottomTrailingRadius: corner,
                                           topTrailingRadius: corner)
        ZStack(alignment: .topLeading) {
            shape.fill(PassportStyle.edge)
                .padding(EdgeInsets(top: 10, leading: 20, bottom: -14, trailing: -14))
                .shadow(color: .black.opacity(0.34), radius: 28, x: 8, y: 24)
            PassportPageView(page: show.country.map { .country($0.code) } ?? .stamps(0), passport: passport, isShared: show.country == nil)
                .clipShape(PassportBookShape.page)
            // The window in the cover shows the new country once its stamp is dry.
            PassportCover(newest: newest, since: passport.overview().sinceYear)
                .frame(width: page.width, height: page.height)
                .clipShape(shape)
                .modifier(LeafTurn(angle: show.cover, size: page, isDark: scheme == .dark,
                                   back: PassportPageView(page: .overview, passport: passport, isShared: true, isLeft: true)))
        }
        .frame(width: page.width, height: page.height)
        .environment(\.passportPrinting, show.printing)
    }

    private var newest: Passport.Country? {
        guard let country = show.country, show.printing.stamp(country.code) != .dry else { return show.passport.countries.last }
        return show.passport.countries.last { $0.code != country.code }
    }
}

/// The user's photos of the stamped countries behind the book, blurred and dark: a mood, not a picture.
private struct PassportStage: View {
    var countries: [Passport.Country]
    var shown: String?
    @State private var photos: [String: UIImage] = [:]
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            Color(red: 0.063, green: 0.071, blue: 0.078)
            // The colour gives the size; the photos fill it without making it larger.
            ForEach(countries) { country in
                Color.clear
                    .overlay {
                        if let photo = photos[country.code] {
                            Image(uiImage: photo).resizable().scaledToFill().accessibilityIgnoresInvertColors()
                        }
                    }
                    .opacity(country.code == shown && photos[country.code] != nil ? 1 : 0)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.42), location: 0), .init(color: .black.opacity(0.3), location: 0.3),
                                   .init(color: .black.opacity(0.4), location: 0.58), .init(color: .black.opacity(0.72), location: 0.76),
                                   .init(color: .black.opacity(0.78), location: 1)], startPoint: .top, endPoint: .bottom)
            if contrast == .increased { Color.black.opacity(0.45) }
        }
        .clipped()
        .accessibilityHidden(true)
        .task {
            for country in countries {
                guard let id = country.cover, let photo = await PassportPictures.stage(for: id) else { continue }
                withAnimation(.easeInOut(duration: 0.5)) { photos[country.code] = photo }
            }
        }
    }
}
