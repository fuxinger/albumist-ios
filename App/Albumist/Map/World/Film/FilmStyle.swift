import SwiftUI
import UIKit

/// The film's colours (the second film, "Viel besser", 2.12.2026): a warm line and warm white type over the photos.
@MainActor
enum FilmStyle {
    static let warmLine = UIColor(red: 1.0, green: 0.80, blue: 0.52, alpha: 1)
    static let warm = Color(red: 1.0, green: 0.80, blue: 0.52)
    static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)
    static let warmWhiteLine = UIColor(red: 1.0, green: 0.95, blue: 0.88, alpha: 1)
    /// The combined film's line core on the light drawn map (film review 4.12.2026, „warm-dunkler Kern, Ziel ≥ 3:1 zum
    /// Grund“): burnt sienna, about 5.9 to 1 against the muted map's light ground (relative luminance 0.78), 3.2 to 1
    /// still on a ground of 0.40; with Increase Contrast darker.
    static let darkCore = UIColor(red: 0.55, green: 0.24, blue: 0.05, alpha: 1)
    static let darkCoreIncreased = UIColor(red: 0.40, green: 0.15, blue: 0.02, alpha: 1)
    /// The light the camera rides to the first stop (Fuchs 4.12.2026: „spektakulärer“): a hot orange around a white core,
    /// so it reads on the light drawn map, over its warm buildings and on the paper (the first recording's warm light all
    /// but vanished there, Mac run 47332832496).
    static let hotLine = UIColor(red: 1.0, green: 0.50, blue: 0.10, alpha: 1)
    static let hot = Color(red: 1.0, green: 0.50, blue: 0.10)
    /// Under the map while it draws its first picture.
    static let cover = Color(white: 0.07)
    /// A time jump's veil (Fable's idea 3: „hell statt dunkel“): warm, muted paper rather than pure white (Fable,
    /// Schritt 7: „sonst blendet er abends auf dem Sofa“), the next stop's photo showing through it at `veilTone`, and
    /// the line in it in a dark warm brown (at least 4.5:1 even over a black photo).
    static let paper = Color(red: 0.95, green: 0.92, blue: 0.86)
    static let veilTone = 0.35
    static let veilInk = Color(red: 0.24, green: 0.18, blue: 0.12)
    /// With Increase Contrast: less of the photo, darker words.
    static let veilToneIncreased = 0.18
    static let veilInkIncreased = Color(red: 0.13, green: 0.09, blue: 0.05)
    /// Beginning A's route on the paper (Fable's idea 7, `FilmOpeningCard`): a burnt amber that reads on the paper (3:1),
    /// where the map's warm light line (`warmLine`) would not; darker with Increase Contrast.
    static let paperLine = Color(red: 0.80, green: 0.42, blue: 0.10)
    static let paperLineIncreased = Color(red: 0.58, green: 0.27, blue: 0.04)
    /// The title card and the closing titles grow with the text up to this size: both still fit under the film's buttons
    /// on the smallest iPhone (second check 2.12.2026, N1: at the second size the closing titles were taller than it).
    static let largestType = DynamicTypeSize.accessibility1
    /// How far the film's buttons reach down, at most (`FilmControls`: 8 pt, then 44 pt grown to about 60): words below.
    static let controlsClearance: CGFloat = 72
}
