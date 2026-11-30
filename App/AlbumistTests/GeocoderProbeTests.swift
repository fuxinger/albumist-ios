import CoreLocation
import Foundation
import MapKit
import ObjectiveC
import Testing

/// Mac proof for A79 (Fuchs 30.11.2026, E30-12: newest stable technology): does MapKit's
/// `MKReverseGeocodingRequest` give the place fields Albumist names trips and keys places with
/// (`PlaceComponents`), as `CLGeocoder` (deprecated since iOS 26) does? It prints, per public
/// landmark, both answers side by side, and the properties the SDK's `MKAddressRepresentations`,
/// `MKAddress` and `MKMapItem` have at run time, so fields a newer SDK adds show up too.
///
/// A probe, not a gate: it never fails on what the services answer, and it runs only in the
/// "Mac proof" workflow (`only_testing: AlbumistTests/GeocoderProbeTests`, marker `GEOCODER_`).
/// Removed again before the A79 pull request is ready; its result goes to the PR and BEFUNDE.
/// Only public landmarks: the repository is public.
@Suite("Geocoder probe (A79)", .serialized)
struct GeocoderProbeTests {
    struct Landmark {
        let name: String
        let latitude: Double
        let longitude: Double
        /// The `CLPlacemark` field this place tests.
        let field: String
    }

    static let landmarks = [
        Landmark(name: "Gardasee (Seemitte)", latitude: 45.60, longitude: 10.65, field: "inlandWater"),
        Landmark(name: "Florenz Dom", latitude: 43.7731, longitude: 11.2560, field: "administrativeArea Toskana"),
        Landmark(name: "Berlin Kreuzberg", latitude: 52.4986, longitude: 13.4030, field: "subLocality"),
        Landmark(name: "Marrakesch Djemaa el Fna", latitude: 31.6258, longitude: -7.9891, field: "composite region"),
        Landmark(name: "Atlantik", latitude: 40.0, longitude: -40.0, field: "ocean"),
        Landmark(name: "Muenchen Marienplatz", latitude: 48.1374, longitude: 11.5755, field: "administrativeArea Bayern"),
        Landmark(name: "Paris Eiffelturm", latitude: 48.8584, longitude: 2.2945, field: "areasOfInterest"),
        Landmark(name: "Tokio Shibuya", latitude: 35.6595, longitude: 139.7005, field: "timeZone, non-Latin")
    ]

    static let german = Locale(identifier: "de_DE")

    @Test func runtimeProperties() {
        for type in [MKAddressRepresentations.self, MKAddress.self, MKMapItem.self] as [AnyClass] {
            print("GEOCODER_PROPERTIES \(NSStringFromClass(type)): \(Self.properties(of: type).joined(separator: ", "))")
        }
    }

    @Test(arguments: GeocoderProbeTests.landmarks.indices)
    func bothGeocoders(_ index: Int) async {
        let place = Self.landmarks[index]
        let location = CLLocation(latitude: place.latitude, longitude: place.longitude)
        print("GEOCODER_PLACE \(place.name) (\(place.field))")
        let clock = ContinuousClock()
        let oldStart = clock.now
        do {
            let marks = try await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: Self.german)
            let p = marks.first
            print("GEOCODER_OLD \(clock.now - oldStart) country=\(p?.isoCountryCode ?? "-")/\(p?.country ?? "-") "
                  + "admin=\(p?.administrativeArea ?? "-") subAdmin=\(p?.subAdministrativeArea ?? "-") "
                  + "locality=\(p?.locality ?? "-") subLocality=\(p?.subLocality ?? "-") "
                  + "aoi=\(p?.areasOfInterest?.first ?? "-") water=\(p?.inlandWater ?? "-") ocean=\(p?.ocean ?? "-") "
                  + "tz=\(p?.timeZone?.identifier ?? "-")")
        } catch {
            print("GEOCODER_OLD error \(error)")
        }
        let newStart = clock.now
        guard let request = MKReverseGeocodingRequest(location: location) else {
            print("GEOCODER_NEW no request")
            return
        }
        request.preferredLocale = Self.german
        do {
            let items = try await request.mapItems
            let item = items.first
            let a = item?.addressRepresentations
            print("GEOCODER_NEW \(clock.now - newStart) items=\(items.count) name=\(item?.name ?? "-") "
                  + "region=\(a?.regionCode ?? "-")/\(a?.regionName ?? "-") city=\(a?.cityName ?? "-") "
                  + "cityWithContext=\(a?.cityWithContext ?? "-") "
                  + "short=\(item?.address?.shortAddress ?? "-") full=\(item?.address?.fullAddress ?? "-") "
                  + "tz=\(item?.timeZone?.identifier ?? "-") poi=\(item?.pointOfInterestCategory?.rawValue ?? "-")")
            if let a { print("GEOCODER_NEW_VALUES \(Self.values(of: a))") }
        } catch {
            print("GEOCODER_NEW error \(error)")
        }
    }

    /// The Objective-C properties of a class and its MapKit superclasses, as the SDK on this Mac has them.
    static func properties(of type: AnyClass) -> [String] {
        var names: [String] = []
        var current: AnyClass? = type
        while let cls = current, cls != NSObject.self {
            var count: UInt32 = 0
            if let list = class_copyPropertyList(cls, &count) {
                for i in 0..<Int(count) { names.append(String(cString: property_getName(list[i]))) }
                free(list)
            }
            current = class_getSuperclass(cls)
        }
        return names.sorted()
    }

    /// Every string-valued property of the address representations, so a field the SDK adds is seen with its value.
    static func values(of object: NSObject) -> String {
        let skipped: Set = ["hash", "superclass", "description", "debugDescription"]
        return properties(of: type(of: object)).filter { !skipped.contains($0) }.compactMap { name in
            guard let value = object.value(forKey: name) as? String else { return nil }
            return "\(name)=\(value)"
        }.joined(separator: " ")
    }
}
