import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AlbumistCore
import AlbumistMap

/// „Als Bild teilen“: the open page or the stamps as a picture. Never on it: home, names of places and trips, a photo, Apple's map
/// (draft 3; docs/PRIVACY.md). Always the light page, also when the iPhone is dark, so everybody gets the same picture.
struct PassportShareView: View {
    var passport: Passport
    var page: Passport.Page
    var year: Int?
    @State private var showsStamps = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The open page, when there is something on it to show; else the stamps.
    private var own: Passport.Page? {
        switch page {
        case .overview, .map: page
        case .country: page
        case .stamps, .next: nil
        }
    }

    private var shared: Passport.Page {
        if let own, !showsStamps { return own }
        if case .stamps = page { return page }
        return .stamps(0)
    }

    var body: some View {
        let picture = PassportShareImage(passport: passport, page: shared, year: year)
        VStack(spacing: Theme.Spacing.l) {
            if let own {
                Picker("Bild", selection: $showsStamps) {
                    Text(verbatim: name(own)).tag(false)
                    Text("Stempelseite").tag(true)
                }
                .pickerStyle(.segmented)
            }
            GeometryReader { space in
                let card = PassportShareCard.size, scale = min(space.size.width / card.width, space.size.height / card.height)
                PassportShareCard(passport: passport, page: shared, year: year)
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: card.width * scale, height: card.height * scale, alignment: .topLeading)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Vorschau des Teilen-Bilds"))
                    .accessibilityValue(Text(verbatim: "\(name(shared)): " + passport.spokenShare(shared, year: year, words: PassportStyle.words)))
                    .accessibilityAddTraits(.isImage)
                    .shadow(color: .black.opacity(0.15), radius: 12, y: 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text("Ohne Ortsnamen, ohne Fotos und ohne dein Zuhause. Geteilt wird genau dieses Bild.")
                .font(.footnote).foregroundStyle(.noteText).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            ShareLink(item: picture, preview: SharePreview(Text("Mein Reisepass"), image: Image(systemName: "book.closed.fill"))) {
                Label("Teilen", systemImage: "square.and.arrow.up").onFillLabel().frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.fill)
            .controlSize(.large)
            .accessibilityIdentifier("passport.share.go")
        }
        .padding(Theme.Spacing.l)
        .background(Theme.background)
        .navigationTitle("Als Bild teilen")
    }

    private func name(_ page: Passport.Page) -> String {
        guard let year, page == .overview || page == .map else { return PassportWords.title(page) }
        return "\(PassportWords.title(page)) \(year)"
    }
}

/// The picture itself: the page on the desk, under it whose passport it is.
struct PassportShareCard: View {
    var passport: Passport
    var page: Passport.Page
    var year: Int?
    static let size = CGSize(width: 405, height: 576)

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [PassportStyle.deskCentre, PassportStyle.deskEdge], startPoint: .top, endPoint: .bottom)
            PassportPageView(page: page, passport: passport, year: year, showsEurope: false, isShared: true)
                .clipShape(PassportBookShape.page)
                .shadow(color: .black.opacity(0.28), radius: 14, y: 10)
                .padding(.top, 30)
            Text("Mein Reisepass · Albumist")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(PassportStyle.deskNote)
                .padding(.top, 532)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
    }
}

/// Rendered only when the user shares.
struct PassportShareImage: Transferable {
    var passport: Passport
    var page: Passport.Page
    var year: Int?

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { try await $0.pngData() }
    }

    @MainActor
    func pngData(scale: CGFloat = 3) async throws -> Data {
        // What a page loads while it stands on screen has to be there before it is drawn once.
        let geography = PassportGeography.shared
        await geography.load(from: nil, countries: passport.countries.map(\.code))
        await geography.makeGlobe(over: passport.overview(year: year).countryCodes, home: nil)
        let renderer = ImageRenderer(content: PassportShareCard(passport: passport, page: page, year: year))
        renderer.scale = scale // 405 × 576 pt × 3 = 1215 × 1728 px
        renderer.isOpaque = true
        let png = MainThreadWatch.shared.section("passport picture") { renderer.uiImage?.pngData() }
        guard let png else { throw CocoaError(.fileWriteUnknown) }
        return png
    }
}
