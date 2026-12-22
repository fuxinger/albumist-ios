import SwiftUI
import AlbumistMap

/// The country's stamp, small, on the photo of the trip that brought it into the passport (draft 3 of E30-109): only that trip has
/// it. A tap opens the passport at the country's page. On its own disc of paper, so it is read on any photo, light and dark.
struct TripStamp: View {
    var country: Passport.Country
    var action: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let side: CGFloat = typeSize.isAccessibilitySize ? 64 : 50, stamp = PassportStamp(country: country.code)
        // As large as the disc holds, the wide stamps and the round ones alike.
        let scale = side * 0.86 / max(stamp.size.width, stamp.size.height)
        Button(action: action) {
            StampView(country: country, scale: scale)
                .frame(width: side, height: side)
                .background(PassportStyle.paper, in: Circle())
                .compositingGroup()
                .overlay { Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.3), radius: 3.5, y: 2)
                .environment(\.colorScheme, .light)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(PassportStyle.countryName(country.code)) im Reisepass, erster Besuch \(month)"))
        .accessibilityHint(Text("Öffnet die Seite des Landes"))
        .accessibilityIdentifier("startPage.trip.stamp")
    }

    private var month: String { country.firstMonth.formatted(.dateTime.month(.wide).year()) }
}
