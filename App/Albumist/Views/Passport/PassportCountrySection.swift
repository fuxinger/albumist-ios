import SwiftUI
import AlbumistCore
import AlbumistMap

/// Under the page of a country: its trips as on the start page, then all its photos by year, narrowed to one place by a tap
/// (D-33, D-38: the page of a country opens here, no second screen). For a country counted though one only changed planes there:
/// the trip that led through it. For each the user counted with a tap, wholly or in part: the way to take it back.
struct PassportCountrySection: View {
    @Environment(AppModel.self) private var model
    var country: Passport.Country
    var passport: Passport
    var travel: StartTravel
    var act: (PassportAction) -> Void
    var onPlay: (AlbumistID) -> Void
    /// The country whose yes was just taken back.
    @State private var takenBack: String?

    var body: some View {
        if country.isStopover {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text("Auf dieser Reise bist du hier umgestiegen").font(.headline).foregroundStyle(PassportStyle.ink)
                ForEach(PassportTrip.make(passport.trips(askedIn: country.code), model: model)) { trip in
                    Button { act(.trip(trip.id)) } label: {
                        PassportTripRow(trip: trip).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(trip.proposal == nil)
                }
                undo
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.top, Theme.Spacing.l)
        } else {
            VStack(alignment: .leading, spacing: 26) {
                if !country.tripIDs.isEmpty {
                    PassportTripsSection(title: country.tripIDs.count == 1 ? Text("Deine Reise") : Text("Deine Reisen"),
                                         trips: PassportTrip.make(country.tripIDs.compactMap(passport.trip), model: model), travel: travel,
                                         onOpen: { act(.trip($0)) }, onPlay: onPlay)
                }
                if country.isTapped {
                    undo.padding(.horizontal, Theme.Spacing.l)
                } else if country.hasAnswer {
                    // It counts by a trip now; the yes still counts the photos from before it (Z790).
                    Button {
                        takenBack = country.code
                        act(.answer(country.code, wasThere: nil))
                    } label: {
                        Text("Antwort „Ja“ rückgängig machen").frame(minHeight: 44)
                    }
                    .foregroundStyle(PassportStyle.petrol)
                    .padding(.horizontal, Theme.Spacing.l)
                    .accessibilityHint(Text("Dann zählen hier nur noch Reisen mit genug Fotos."))
                    .accessibilityIdentifier("passport.answer.undo")
                } else if takenBack == country.code {
                    // The passport does not ask about a country that a trip counts: this is the only way back.
                    Button { act(.answer(country.code, wasThere: true)) } label: {
                        Text("Fotos ohne Reise wieder mitzählen").frame(minHeight: 44)
                    }
                    .foregroundStyle(PassportStyle.petrol)
                    .padding(.horizontal, Theme.Spacing.l)
                    .accessibilityIdentifier("passport.answer.again")
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    let photos = model.countryPhotos(country.code)
                    PassportSectionTitle(title: Text("Alle Fotos"), side: Text(photos.photoCount.formatted()))
                    PassportPhotos(photos: photos)
                }
            }
            .padding(.top, 14)
        }
    }

    private var undo: some View {
        Button { act(.question(country.code)) } label: {
            Text("\(PassportStyle.countryName(country.code)) nicht mehr mitzählen").frame(minHeight: 44)
        }
        .foregroundStyle(PassportStyle.petrol)
        .accessibilityIdentifier("passport.transfer.undo")
    }
}

struct PassportTripsSection: View {
    var title: Text
    var trips: [PassportTrip]
    var travel: StartTravel
    var onOpen: (AlbumistID) -> Void
    var onPlay: (AlbumistID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            PassportSectionTitle(title: title)
            PassportTripShelf(trips: trips, travel: travel, onOpen: onOpen, onPlay: onPlay)
        }
        .padding(.top, 14)
    }
}

struct PassportSectionTitle: View {
    var title: Text
    var side: Text?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        layout {
            title.font(.title2.weight(.bold)).frame(maxWidth: .infinity, alignment: .leading)
            side?.font(.body).monospacedDigit().foregroundStyle(PassportStyle.deskNote)
        }
        .foregroundStyle(PassportStyle.ink)
        .padding(.horizontal, Theme.Spacing.l)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Photos by year, edge to edge, three beside each other; above them the places as chips where there is a choice.
struct PassportPhotos: View {
    var photos: CountryPhotos
    /// One place alone, without chips.
    var only: CountryPhotos.Part?
    @State private var part: CountryPhotos.Part = .all
    @State private var viewing: PhotoViewer.Start?
    @Namespace private var zoom
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let parts = only == nil ? photos.parts : []
        let years = photos.years(of: only ?? (parts.contains(part) ? part : .all))
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if !parts.isEmpty { chips(parts) }
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                let all = years.flatMap { $0.photos.map(\.id) }
                ForEach(years) { group in
                    Section {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                            ForEach(group.photos, id: \.id) { cell($0, all: all) }
                        }
                    } header: {
                        header(group)
                    }
                }
            }
        }
        .fullScreenCover(item: $viewing) { start in
            PhotoViewer(ids: start.ids, current: start.id, showsInfo: true)
                .navigationTransition(.zoom(sourceID: start.id, in: zoom))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("passport.photos")
    }

    private func header(_ group: CountryPhotos.YearGroup) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return layout {
            (group.year.map { Text(verbatim: String($0)) } ?? Text("Ohne Datum")).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
            Text("\(group.photos.count) \(group.photos.count.formatted()) Fotos").font(.subheadline).monospacedDigit().foregroundStyle(PassportStyle.deskNote)
        }
        .foregroundStyle(PassportStyle.ink)
        .padding(.horizontal, Theme.Spacing.l)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func cell(_ facts: AssetFacts, all: [AssetID]) -> some View {
        Button {
            viewing = PhotoViewer.Start(id: facts.id, ids: all)
        } label: {
            // The square comes from the column, the photo fills it.
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { AssetThumbnail(id: facts.id, side: 134, place: PhotoSpeech.place(of: facts)) }
                .clipped()
                .matchedTransitionSource(id: facts.id, in: zoom)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(AssetThumbnail.spokenDate(facts.asset.creationDate, facts: facts)))
    }

    // MARK: The places

    private func chips(_ parts: [CountryPhotos.Part]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                ForEach(parts, id: \.self) { value in
                    let isOn = value == (parts.contains(part) ? part : .all)
                    Button { part = value } label: {
                        name(value).font(.subheadline.weight(isOn ? .semibold : .regular)).lineLimit(1)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(isOn ? PassportStyle.paper : PassportStyle.ink)
                            .background(isOn ? PassportStyle.petrol : PassportStyle.ink.opacity(0.09), in: Capsule())
                            .minimumHitTarget()
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Nach Ort filtern"))
    }

    private func name(_ part: CountryPhotos.Part) -> Text {
        switch part {
        case .all: Text("Alle")
        case .place(let name): Text(verbatim: name)
        case .withoutPlace: Text("Ohne Ort")
        }
    }
}

/// The photos of one place, from „Orte“ behind the number: the trips that went there, then every photo.
struct PassportPlaceView: View {
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?
    var country: String
    var place: String

    var body: some View {
        let photos = model.countryPhotos(country), number = photos.places.first { $0.name == place }?.count ?? 0
        let passport = Passport(count: model.travelCount)
        let trips = passport.trips().filter { $0.towns.keys.contains(TravelCount.Town(country: country, name: place)) }
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                Text(verbatim: [String(localized: "\(number) \(number.formatted()) Fotos"), PassportStyle.countryName(country)].joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(PassportStyle.deskNote)
                    .padding(.horizontal, Theme.Spacing.l)
                    .accessibilityIdentifier("passport.place")
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    ForEach(PassportTrip.make(trips, model: model)) { trip in
                        Button {
                            guard let proposal = trip.proposal else { return }
                            Navigator.push(.proposal(ProposalRef(proposal)), on: navigator)
                        } label: {
                            HStack {
                                PassportTripRow(trip: trip).frame(maxWidth: .infinity, alignment: .leading)
                                if trip.proposal != nil {
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(trip.proposal == nil)
                    }
                }
                .padding(.horizontal, Theme.Spacing.l)
                PassportPhotos(photos: photos, only: .place(place))
            }
            .padding(.bottom, Theme.Spacing.xl)
        }
        .background(PassportStyle.deskCentre)
        .navigationTitle(Text(verbatim: place))
        .navigationBarTitleDisplayMode(.large)
        .overlay {
            if number == 0 {
                ContentUnavailableView("Keine Fotos", systemImage: "photo.on.rectangle", description: Text("Für diesen Ort gibt es gerade keine Fotos."))
            }
        }
    }
}
