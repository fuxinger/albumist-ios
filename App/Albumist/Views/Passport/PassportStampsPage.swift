import SwiftUI
import AlbumistCore
import AlbumistMap

/// Up to eight stamps in two loose columns, a little crooked, after them the pale ones that ask „Warst du hier?“
/// (E30-173), and room for the next one.
struct PassportStampsPage: View {
    var passport: Passport
    var index: Int
    var isShared: Bool
    var act: (PassportAction) -> Void

    @Environment(\.passportPrinting) private var printing

    var body: some View {
        let stamps = printing?.page ?? passport.stamps(on: index), count = printing?.count ?? passport.countries.count
        let asked = isShared || printing != nil ? [] : passport.asked(on: index), taken = stamps.count + asked.count
        ZStack(alignment: .topLeading) {
            PassportPageHead(title: Text("Stempel"), side: stamps.isEmpty || isShared && printing == nil ? nil : Text("\(count) Stempel"))
            ForEach(Array(stamps.enumerated()), id: \.element.id) { place, country in
                let spot = PassportStamp(country: country.code).spot(place), scale = CGFloat(spot.scale)
                Group {
                    if isShared {
                        StampView(country: country, scale: scale).modifier(StampLanding(code: country.code))
                    } else {
                        Button { act(.country(country.code)) } label: { StampView(country: country, scale: scale).contentShape(Rectangle()) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(PassportWords.stamp(country))
                            .accessibilityHint(Text("Öffnet die Seite des Landes"))
                    }
                }
                .position(x: spot.x, y: spot.y)
            }
            ForEach(Array(asked.enumerated()), id: \.element.id) { place, country in
                let spot = PassportStamp(country: country.code).spot(stamps.count + place)
                PassportAskedStamp(country: country, scale: CGFloat(spot.scale), act: act).position(x: spot.x, y: spot.y)
            }
            if taken < Passport.stampsPerPage, !isShared {
                let spot = Self.next.spot(taken)
                next.scaleEffect(spot.scale).position(x: spot.x, y: spot.y)
                if taken == 0, index == 0 {
                    Text("Deine erste Reise ins Ausland stempelt hier, mit Monat und Jahr.")
                        .font(.system(size: 15)).lineSpacing(3).multilineTextAlignment(.center).foregroundStyle(PassportStyle.note)
                        .onPage(x: 34, y: 232, width: 277, alignment: .top)
                }
            }
        }
    }

    /// The dashed ring has the round stamp's size.
    private static let next = PassportStamp(form: .circle, ink: .petrol, tilt: 0)

    private var next: some View {
        ZStack {
            Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.6, dash: [5, 6])).frame(width: 116, height: 116)
            Text("DEIN NÄCHSTES", comment: "Empty stamp in the passport: your next one, two short words")
                .font(.system(size: 11.5, weight: .bold)).tracking(1.4).multilineTextAlignment(.center).frame(width: 88)
        }
        .foregroundStyle(PassportStyle.note)
        .rotationEffect(.degrees(-3))
        .accessibilityHidden(true)
    }
}

/// „Warst du hier?“ on the pale stamp of a country with few photos, only from the water or with a change of planes (E30-173, E30-174): a
/// tap says yes and presses it. Held, or as VoiceOver's actions, its photos and the no.
private struct PassportAskedStamp: View {
    var country: TravelCount.OpenCountry
    var scale: CGFloat
    var act: (PassportAction) -> Void

    var body: some View {
        let name = PassportStyle.countryName(country.code)
        Button { act(.answer(country.code, wasThere: true)) } label: {
            ZStack {
                StampView(asked: country, scale: scale)
                VStack(spacing: 0) {
                    Text(verbatim: PassportStyle.shortCountryName(country.code)).font(.system(size: 13, weight: .semibold))
                    Text("Warst du hier?").font(.system(size: 11.5, weight: .medium))
                }
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(PassportStyle.petrol)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(PassportStyle.paper, in: RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(PassportStyle.petrol.opacity(0.3), lineWidth: 0.8) }
                .frame(maxWidth: 126)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { act(.answer(country.code, wasThere: true)) } label: { Label("Ja, mitzählen", systemImage: "checkmark") }
            Button { act(.answer(country.code, wasThere: false)) } label: { Label("Nein, nicht mitzählen", systemImage: "xmark") }
            Button { act(.question(country.code)) } label: { Label("Fotos ansehen", systemImage: "photo.on.rectangle") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(name). Warst du hier?"))
        .accessibilityHint(Text("Zählt das Land mit"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { act(.answer(country.code, wasThere: true)) }
        .accessibilityAction(named: Text("Nein, nicht mitzählen")) { act(.answer(country.code, wasThere: false)) }
        .accessibilityAction(named: Text("Fotos ansehen")) { act(.question(country.code)) }
        .accessibilityIdentifier("passport.asked")
    }
}

/// What a tap on the open page does, on the table under it.
struct PassportHint: View {
    var text: Text

    var body: some View {
        text.font(.subheadline).foregroundStyle(PassportStyle.deskNote).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
}
