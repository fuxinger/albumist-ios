import SwiftUI
import AlbumistCore
import AlbumistMap

/// A place of a trip as its film counts it: „3 Orte“ are these three.
struct TripPlace: Equatable {
    var name: String
    /// Into `TripGeometry.places`, as `indices`.
    var main: Int
    var indices: [Int]
}

extension AppModel {
    /// The places of a trip in its order. None before the map's data is there, or without it: then no line names a number of places either.
    func tripPlaces(_ trip: AlbumistID) -> [TripPlace] {
        guard let map = travel.map?.trip(trip) else { return [] }
        return (travel.places[trip] ?? []).map {
            TripPlace(name: WorldMapText.placeName(map, $0.mainPlaceIndex), main: $0.mainPlaceIndex, indices: $0.placeIndices)
        }
    }

    /// The photos taken at one of its places. A photo without a location is at none of them.
    func photos(of trip: AlbumistID, at place: TripPlace) -> Set<AssetID> {
        guard let map = travel.map, let known = map.trip(trip) else { return [] }
        return Set(map.photos(known).photos(ofPlaces: place.indices))
    }
}

/// The places above a trip's photos, in the trip's order: a tap shows the photos of one alone, a second tap or „Alle“ all of them again. On the
/// trip's card on the globe (E30-133) and on its page (E30-223).
struct TripPlaceChips: View {
    var places: [TripPlace]
    /// The chosen one in `places`; nil: all photos.
    var chosen: Int?
    var identifier: String
    var choose: @MainActor (Int?) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Spacing.s) {
                chip(Text("Alle"), isOn: chosen == nil) { choose(nil) }
                ForEach(places.indices, id: \.self) { index in
                    chip(Text(verbatim: places[index].name), isOn: chosen == index) { choose(chosen == index ? nil : index) }
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
        }
        .scrollIndicators(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Nach Ort filtern"))
        .accessibilityIdentifier(identifier)
    }

    private func chip(_ name: Text, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            name.font(.subheadline.weight(isOn ? .semibold : .regular)).lineLimit(1)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .foregroundStyle(isOn ? Theme.onFill : Color.primary)
                .background(isOn ? Theme.fill : Color(uiColor: .tertiarySystemFill), in: Capsule())
                .minimumHitTarget()
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
