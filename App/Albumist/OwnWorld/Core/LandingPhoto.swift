#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// What a photo's own file says about how it was taken (A272). Whatever is missing or cannot be trusted stays empty: the film then ends softly.
struct LandingPhoto: Hashable, Sendable {
    var latitude: Double?
    var longitude: Double?
    /// Metres the place may be wrong by.
    var accuracy: Double?
    /// Metres above the sea.
    var altitude: Double?
    /// The direction by the compass, in degrees from the true north.
    var compass: Double?
    /// How the phone was held, in its own axes.
    var gravity: [Double]?
    /// The focal length as on 35 mm film.
    var lens: Double?
    /// The camera on the side of the screen: it looks the other way.
    var isFront = false
    /// By the satellites' clock; the camera's own does not always say in which zone it ran.
    var taken: Date?
    /// The upright photo as it is shown.
    var width: Int
    var height: Int
    /// Just as large as when it was taken; a cropped or straightened photo no longer fits its lens.
    var isWhole = false

    /// - Parameters:
    ///   - properties: as ImageIO reads them from the photo's original file (`CGImageSourceCopyPropertiesAtIndex`), with its names.
    ///   - width: the photo's size as the library shows it, with the person's own changes.
    init(properties: [String: Any], width: Int, height: Int) {
        (self.width, self.height) = (width, height)
        func part(_ name: String) -> [String: Any] { properties[name] as? [String: Any] ?? [:] }
        func number(_ value: Any?) -> Double? {
            let number = (value as? Double) ?? (value as? Int).map(Double.init) ?? (value as? NSNumber)?.doubleValue
            return number.flatMap { $0.isFinite ? $0 : nil }
        }
        let place = part("{GPS}"), camera = part("{Exif}"), apple = part("{MakerApple}")
        if let north = number(place["Latitude"]), let east = number(place["Longitude"]), abs(north) <= 90, abs(east) <= 180 {
            latitude = place["LatitudeRef"] as? String == "S" ? -abs(north) : north
            longitude = place["LongitudeRef"] as? String == "W" ? -abs(east) : east
        }
        accuracy = number(place["HPositioningError"]).flatMap { $0 > 0 ? $0 : nil }
        altitude = number(place["Altitude"]).map { number(place["AltitudeRef"]) == 1 ? -abs($0) : $0 }
        taken = Self.date(place["DateStamp"] as? String, place["TimeStamp"] as? String)
        // A compass that means the magnetic north can be off by 20 degrees.
        if place["ImgDirectionRef"] as? String == "T" { compass = number(place["ImgDirection"]).flatMap { (0...360).contains($0) ? $0 : nil } }
        gravity = (apple["8"] as? [Any]).flatMap { values in
            let numbers = values.compactMap(number)
            return numbers.count == 3 && values.count == 3 ? numbers : nil
        }
        lens = number(camera["FocalLenIn35mmFilm"]).flatMap { $0 > 0 ? $0 : nil }
        isFront = (camera["LensModel"] as? String)?.localizedStandardContains("front") ?? false
        let taken = [number(camera["PixelXDimension"]), number(camera["PixelYDimension"])].compactMap { $0 }
        isWhole = taken.sorted() == [Double(width), Double(height)].sorted()
    }

    /// The sun is well below the horizon: what stands dark before a dark sky is not to be told apart. Unknown is not night, the sky then decides.
    var isNight: Bool {
        guard let latitude, let longitude, let taken else { return false }
        return FilmSolar.position(at: GeoCoordinate(latitude: latitude, longitude: longitude), taken: taken).elevation < -6
    }

    /// „2026:05:04“ and „09:31:22.05“, both in Greenwich's time.
    private static func date(_ day: String?, _ time: String?) -> Date? {
        guard let day, let time else { return nil }
        let days = day.split(separator: ":").compactMap { Int($0) }, times = time.split(separator: ":").compactMap { Double($0) }
        guard days.count == 3, times.count == 3, let zone = TimeZone(identifier: "GMT") else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let start = DateComponents(year: days[0], month: days[1], day: days[2])
        guard start.isValidDate(in: calendar), let midnight = calendar.date(from: start) else { return nil }
        return midnight.addingTimeInterval(times[0] * 3_600 + times[1] * 60 + times[2])
    }

    /// The iPhone's own shapes: 4:3 and 16:9. In any other the long side no longer carries the lens's full width.
    var isPlain: Bool {
        let shape = Double(max(width, height)) / Double(max(1, min(width, height)))
        return isWhole && (abs(shape - 4.0 / 3) < 0.01 || abs(shape - 16.0 / 9) < 0.02)
    }

    var camera: LandingCamera? {
        isFront || !isPlain ? nil : LandingCamera(gravity: gravity, lens: lens, tall: height >= width)
    }
}
#endif
