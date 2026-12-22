import MapKit
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

final class FilmStopAnnotation: NSObject, MKAnnotation {
    let index: Int
    let coordinate: CLLocationCoordinate2D

    init(index: Int, coordinate: GeoCoordinate) {
        self.index = index
        self.coordinate = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }
}

final class FilmPenAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
}

final class FilmFocusAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate = CLLocationCoordinate2D()
}

final class FilmHouseAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
    }
}

/// How a place's marker looks: the dot, the round photo, the photo on its stem. On Apple's map (`FilmStopView`) and in a flight
/// on the pictures of the ground over it (`FilmGroundMarks`).
final class FilmStopMark: UIView {
    private let dot = UIView()
    private let photo = UIImageView()
    private let stem = UIView()

    init() {
        let side = FilmPictures.roundSide
        super.init(frame: CGRect(x: 0, y: 0, width: side, height: side))
        isUserInteractionEnabled = false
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

    func show(_ marker: FilmMarker, photo image: UIImage?) {
        dot.isHidden = marker.kind != .dot
        dot.alpha = 1
        photo.isHidden = marker.kind != .photo
        photo.alpha = 1
        photo.image = image
        stem.isHidden = true
        alpha = CGFloat(marker.opacity)
    }

    func show(
        _ marker: FilmMarker,
        photo image: UIImage?,
        standing: FilmStand,
        away: Bool = false,
        stemShows: Double = 1,
        editorialPrint: Bool = false,
        constellationNode: Double = 0
    ) {
        let nodeShare = min(max(constellationNode, 0), 1)
        let showDot = marker.kind == .dot || nodeShare > 0.01
        dot.isHidden = !showDot
        dot.alpha = marker.kind == .dot ? 1 : CGFloat(nodeShare)

        let photoAlpha = away ? stemShows : (1 - nodeShare)
        photo.isHidden = marker.kind != .photo || photoAlpha <= 0.01
        photo.alpha = CGFloat(photoAlpha)
        photo.image = image
        alpha = CGFloat(marker.opacity)

        let place = CGPoint(x: bounds.midX, y: bounds.midY)
        let side = CGFloat(standing.side)
        photo.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        photo.center = CGPoint(x: place.x + CGFloat(standing.x), y: place.y + CGFloat(standing.y))
        if editorialPrint, marker.lift > 0.05 {
            let t = CGFloat(min(max(marker.lift, 0), 1))
            photo.layer.cornerRadius = (side / 2) * (1 - t) + min(8, side / 2) * t
            photo.layer.borderWidth = 2 + 0.5 * t
            photo.layer.borderColor = FilmStyle.paperLineUI.cgColor
        } else {
            photo.layer.cornerRadius = side / 2
            photo.layer.borderWidth = 2
            photo.layer.borderColor = FilmStyle.warmWhiteLine.cgColor
        }

        let length = CGFloat(standing.rise) - side / 2
        let stemVisible = marker.kind != .dot && marker.lift > 0 && length >= 1 && photoAlpha > 0.01
        stem.isHidden = !stemVisible
        stem.alpha = CGFloat(photoAlpha)
        stem.transform = .identity
        stem.bounds = CGRect(x: 0, y: 0, width: Self.stemWidth, height: max(length, 0))
        let lean = CGFloat(standing.lean)
        stem.center = CGPoint(x: place.x + sin(lean) * length / 2, y: place.y - cos(lean) * length / 2)
        stem.transform = CGAffineTransform(rotationAngle: lean)
    }

    var photoFrame: CGRect { photo.frame }
    var footPoint: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    static let stemWidth: CGFloat = 1.5
}

final class FilmStopView: MKAnnotationView {
    static let reuse = "film.stop"
    let mark = FilmStopMark()

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = mark.bounds
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        addSubview(mark)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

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

/// How the home looks, on the map and on the pictures of the ground, as `FilmStopMark` does.
final class FilmHouseMark: UIView {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 22, height: 22))
        isUserInteractionEnabled = false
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

final class FilmHouseView: MKAnnotationView {
    static let reuse = "film.house"
    let mark = FilmHouseMark()

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = mark.bounds
        displayPriority = .required
        collisionMode = .none
        canShowCallout = false
        isEnabled = false
        addSubview(mark)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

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
