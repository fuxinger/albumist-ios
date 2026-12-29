import Foundation

/// The way from the widget into the app: which trip's film a tap on the sunken sun plays.
public enum SunWidgetLink {
    static let scheme = "albumist-widget"
    /// The widget's name for iOS: Albumist asks by it which sizes are in use and to draw them anew.
    public static let kind = "AlbumistSun"

    public static func film(of trip: SunWidgetPlan.Trip) -> URL? {
        var parts = URLComponents()
        (parts.scheme, parts.host) = (scheme, "film")
        parts.queryItems = [URLQueryItem(name: "trip", value: trip.id), URLQueryItem(name: "day", value: String(trip.firstDay))]
        return parts.url
    }

    /// The trip a link names; nil: another link.
    public static func film(_ url: URL) -> (trip: String, firstDay: Int)? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), parts.scheme == scheme, parts.host == "film",
              let trip = parts.queryItems?.first(where: { $0.name == "trip" })?.value, !trip.isEmpty,
              let day = parts.queryItems?.first(where: { $0.name == "day" })?.value.flatMap({ Int($0) }) else { return nil }
        return (trip, day)
    }
}
