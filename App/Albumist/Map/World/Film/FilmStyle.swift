import SwiftUI
import UIKit

/// The film's colours (the second film, "Viel besser", 2.12.2026): a warm line and warm white type over the photos.
/// Dynamic Type grows across all accessibility sizes without an artificial cap (`A7`, decision 5).
@MainActor
enum FilmStyle {
    static let warmLine = UIColor(red: 1.0, green: 0.80, blue: 0.52, alpha: 1)
    static let warm = Color(red: 1.0, green: 0.80, blue: 0.52)
    static let warmWhite = Color(red: 1.0, green: 0.95, blue: 0.88)
    static let warmWhiteLine = UIColor(red: 1.0, green: 0.95, blue: 0.88, alpha: 1)
    static let darkCore = UIColor(red: 0.55, green: 0.24, blue: 0.05, alpha: 1)
    static let darkCoreIncreased = UIColor(red: 0.40, green: 0.15, blue: 0.02, alpha: 1)
    static let hotLine = UIColor(red: 1.0, green: 0.50, blue: 0.10, alpha: 1)
    static let hot = Color(red: 1.0, green: 0.50, blue: 0.10)
    static let cover = Color(white: 0.07)
    static let paper = Color(red: 0.95, green: 0.92, blue: 0.86)
    static let veilTone = 0.35
    static let veilInk = Color(red: 0.24, green: 0.18, blue: 0.12)
    static let veilToneIncreased = 0.18
    static let veilInkIncreased = Color(red: 0.13, green: 0.09, blue: 0.05)
    static let paperLine = Color(red: 0.80, green: 0.42, blue: 0.10)
    static let paperLineIncreased = Color(red: 0.58, green: 0.27, blue: 0.04)
    static let controlsClearance: CGFloat = 72
}
