import SwiftUI
import AlbumistCore
import AlbumistMap

/// Several countries one only changed planes in, each with its question.
struct PassportTransferList: View {
    var passport: Passport
    var act: (PassportAction) -> Void

    var body: some View {
        List {
            Section {
                ForEach(passport.openTransfers, id: \.self) { code in
                    PassportRow { act(.question(code)) } label: { Text(verbatim: PassportStyle.countryName(code)) }
                }
            } footer: {
                Text("Hier bist du nur umgestiegen. Das zählt nicht als bereistes Land, außer du möchtest es.")
            }
        }
        .onPageGround()
        .navigationTitle("Umstiege")
    }
}

/// A country that does not count by itself counts when the user says so, and stops counting the same way: one with a change of planes
/// (P4-R5, Fuchs 17.12.2026), with few photos or only from the water („Warst du hier?“, E30-173, E30-174). With its photos: they tell.
struct PassportQuestion: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var code: String
    var passport: Passport
    var act: (PassportAction) -> Void
    @State private var viewing: PhotoViewer.Start?
    @Namespace private var zoom

    var body: some View {
        let name = PassportStyle.countryName(code), country = passport.country(code), counts = country?.isTapped == true
        let open = (passport.asked + passport.declined).first { $0.code == code }, trips = passport.trips(askedIn: code)
        List {
            Section {
                if country?.isStopover == true {
                    Text("Dieses Land zählt mit, obwohl du dort nur umgestiegen bist.")
                } else if counts {
                    Text("Dieses Land zählt mit, weil du hier warst.")
                } else if let open {
                    PassportWords.why(open)
                }
                photos
            }
            if !trips.isEmpty { Section { PassportTripRows(trips: PassportTrip.make(trips, model: model), act: act) } }
            Section {
                if counts {
                    PassportRow { act(.country(code)) } label: { Text("Seite im Pass öffnen") }
                    answer(nil, Text("Nicht mehr mitzählen"), "passport.transfer.off")
                } else {
                    answer(true, Text("\(name) mitzählen"), "passport.transfer.on").fontWeight(.semibold)
                    if open?.isDeclined == false { answer(false, Text("Nein, nicht mitzählen"), "passport.transfer.no") }
                }
            } footer: {
                if !counts { Text("Du kannst das hier jederzeit rückgängig machen.") }
            }
        }
        .onPageGround()
        .navigationTitle(Text(verbatim: name))
        .fullScreenCover(item: $viewing) { start in
            PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)
                .navigationTransition(.zoom(sourceID: start.id, in: zoom))
        }
    }

    private func answer(_ wasThere: Bool?, _ words: Text, _ identifier: String) -> some View {
        Button {
            act(.answer(code, wasThere: wasThere))
            dismiss()
        } label: {
            words.frame(maxWidth: .infinity)
        }
        .accessibilityIdentifier(identifier)
    }

    /// The photos it is about, the newest first, in one row to scroll.
    @ViewBuilder
    private var photos: some View {
        let shown = model.countryPhotos(code).years.flatMap(\.photos), all = shown.map(\.id)
        if !shown.isEmpty {
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Spacing.s) {
                    ForEach(shown, id: \.id) { facts in
                        Button {
                            viewing = PhotoViewer.Start(id: facts.id, ids: all)
                        } label: {
                            AssetThumbnail(id: facts.id, side: 88, place: PhotoSpeech.place(of: facts))
                                .frame(width: 88, height: 88)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
                                .matchedTransitionSource(id: facts.id, in: zoom)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(AssetThumbnail.spokenDate(facts.asset.creationDate, facts: facts)))
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
            }
            .scrollIndicators(.hidden)
            .frame(height: 88)
            .listRowInsets(EdgeInsets(top: Theme.Spacing.s, leading: 0, bottom: Theme.Spacing.m, trailing: 0))
        }
    }
}
