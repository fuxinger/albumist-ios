import MapKit
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// The markers of the trip film's map (`FilmMap`): each stop's dot that becomes its small round photo after its visit,
/// in today's film the pen at the end of the line while a leg grows (`FilmGroundLine`), and the house at home. The new
/// film's light line and the point of light at its end lie over the map (`FilmLightView`).
final class FilmStopAnnotation: NSObject, MKAnnotation {
    let index: Int
    let coordinate: CLLocationCoordinate2D

    init(index: Int, coordinate: GeoCoordinate) {
        self.index = index
        self.coordinate = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

/// The end of today's line while it grows (`FilmGroundLine`, main's pen).
final class FilmPenAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
}

/// The point the film's camera looks at, moved every frame (`FilmMap.focusBelow`).
final class FilmFocusAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
}

final class FilmHouseAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
    }
}

/// A stop on the map: a small warm dot before its visit, its photo small and round after it. At the end it springs up
/// on a fine stem, leaning where it would cover another place (Fable's idea 9, `FilmMarker.lift`, `TripFlight.leans`);
/// the soft shadow at its foot lies over the light line (`FilmLightView`, `footImage`).
final class FilmStopView: MKAnnotationView {
    static let reuse = "film.stop"
    private let dot = UIView()
    private let photo = UIImageView()
    private let stem = UIView()

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        let side = FilmPictures.roundSide
        frame = CGRect(x: 0, y: 0, width: side, height: side)
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        dot.frame = CGRect(x: (side - 12) / 2, y: (side - 12) / 2, width: 12, height: 12)
        dot.backgroundColor = FilmStyle.warmLine
        dot.layer.cornerRadius = 6
        dot.layer.borderWidth = 2
        dot.layer.borderColor = FilmStyle.warmWhiteLine.cgColor
        photo.frame = bounds
        photo.contentMode = .scaleAspectFill
        photo.clipsToBounds = true
        photo.layer.cornerRadius = side / 2
        photo.layer.borderWidth = 2
        photo.layer.borderColor = FilmStyle.warmWhiteLine.cgColor
        photo.backgroundColor = UIColor(white: 0.2, alpha: 1)
        // The stop's photo in its own colours with Smart Invert (A144, D-66).
        photo.accessibilityIgnoresInvertColors = true
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        stem.backgroundColor = FilmStyle.warmWhiteLine
        stem.isHidden = true
        addSubview(dot)
        addSubview(stem)
        addSubview(photo)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Today's film (E30-42, main's marker): the dot before its visit, its photo small and round in its place after it.
    func show(_ marker: FilmMarker, photo image: UIImage?) {
        dot.isHidden = marker.kind != .dot
        photo.isHidden = marker.kind != .photo
        photo.image = image
        alpha = CGFloat(marker.opacity)
    }

    /// The new film's marker. `standing`: how wide the photo is, where its middle stands from its place and how its stem
    /// leans (`TripFlight.standing`). `away`: the photo has left its stem for the row above the closing titles (Fable's
    /// version 2, `FilmLineupLayer`), which shows it from there; its stem goes with it, or fades as strongly as `stemShows`
    /// (the combined film fades it with the photo, `TripFlight.lineupFades`).
    func show(_ marker: FilmMarker, photo image: UIImage?, standing: FilmStand, away: Bool = false, stemShows: Double = 1) {
        dot.isHidden = marker.kind != .dot
        photo.isHidden = marker.kind != .photo || away
        photo.image = image
        alpha = CGFloat(marker.opacity)
        // Fable's idea 9: from its place up onto a fine stem, from its foot to the photo's edge.
        let place = CGPoint(x: bounds.midX, y: bounds.midY)
        let side = CGFloat(standing.side)
        photo.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        photo.center = CGPoint(x: place.x + CGFloat(standing.x), y: place.y + CGFloat(standing.y))
        photo.layer.cornerRadius = side / 2
        let length = CGFloat(standing.rise) - side / 2
        stem.isHidden = marker.kind != .photo || marker.lift <= 0 || length < 1 || (away && stemShows <= 0)
        stem.alpha = CGFloat(away ? stemShows : 1)
        stem.transform = .identity
        stem.bounds = CGRect(x: 0, y: 0, width: Self.stemWidth, height: max(length, 0))
        let lean = CGFloat(standing.lean)
        stem.center = CGPoint(x: place.x + sin(lean) * length / 2, y: place.y - cos(lean) * length / 2)
        stem.transform = CGAffineTransform(rotationAngle: lean)
    }

    /// Where the photo is, in this view's points.
    var photoFrame: CGRect { photo.frame }
    /// Where its foot is (its place), in this view's points.
    var footPoint: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    static let stemWidth: CGFloat = 1.5

    /// The soft shadow at the foot of the stem: a flat dark ellipse fading out to its edge. It lies over the light line,
    /// whose glow hid it on the satellite map (blind critique 3.12.2026, finding 3), as the stem's shadow on the ground.
    static let footImage: UIImage = {
        let size = CGSize(width: 22, height: 8)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            cg.scaleBy(x: 1, y: size.height / size.width)
            let colors = [UIColor.black.withAlphaComponent(0.5).cgColor, UIColor.black.withAlphaComponent(0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) else { return }
            let center = CGPoint(x: size.width / 2, y: size.width / 2)
            cg.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: size.width / 2, options: [])
        }
    }()
}

/// The end of today's line while it grows: a small warm light (main's pen, `FilmGroundLine`).
final class FilmPenView: MKAnnotationView {
    static let reuse = "film.pen"

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 10, height: 10)
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        backgroundColor = FilmStyle.warmWhiteLine
        layer.cornerRadius = 5
        layer.shadowColor = FilmStyle.warmLine.cgColor
        layer.shadowOpacity = 0.9
        layer.shadowRadius = 6
        layer.shadowOffset = .zero
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// Home, where the film starts and ends: only in views 300 to 3,000 km wide (`MapHome.showsHouse`).
final class FilmHouseView: MKAnnotationView {
    static let reuse = "film.house"

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 22, height: 22)
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        backgroundColor = FilmStyle.warmWhiteLine
        layer.cornerRadius = 11
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.4
        layer.shadowRadius = 3
        layer.shadowOffset = CGSize(width: 0, height: 1)
        let symbol = UIImageView(image: UIImage(systemName: "house.fill",
                                                withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)))
        symbol.tintColor = UIColor.black.withAlphaComponent(0.8)
        symbol.contentMode = .center
        symbol.frame = bounds
        addSubview(symbol)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

/// An invisible marker on the point the film's camera looks at: the map lifts it onto its ground like every marker, and
/// where it draws it the app reads every frame (`FilmMap.focusBelow`). Nothing to see, nothing to hear.
final class FilmFocusView: MKAnnotationView {
    static let reuse = "film.focus"

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 2, height: 2)
        backgroundColor = .clear
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}
