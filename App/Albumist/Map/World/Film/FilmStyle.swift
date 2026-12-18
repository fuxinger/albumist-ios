import SwiftUI
import UIKit

/// The film's colours, solar atmosphere palette, and editorial `New York` (`.serif`) typography helpers (`Sprint B`).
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
    static let paperLineUI = UIColor(red: 0.95, green: 0.92, blue: 0.86, alpha: 1)
    static let veilTone = 0.35
    static let veilInk = Color(red: 0.24, green: 0.18, blue: 0.12)
    static let veilToneIncreased = 0.18
    static let veilInkIncreased = Color(red: 0.13, green: 0.09, blue: 0.05)
    static let paperLine = Color(red: 0.80, green: 0.42, blue: 0.10)
    static let paperLineIncreased = Color(red: 0.58, green: 0.27, blue: 0.04)
    static let largestType = DynamicTypeSize.accessibility5
    static let controlsClearance: CGFloat = 72

    // Solar live-grading tones (pure `srcOver` alpha compositing, no backdrop readback).
    static let solarDaySky = UIColor(red: 0.20, green: 0.31, blue: 0.48, alpha: 1)
    static let solarGolden = UIColor(red: 0.96, green: 0.56, blue: 0.22, alpha: 1)
    static let solarTwilight = UIColor(red: 0.06, green: 0.10, blue: 0.24, alpha: 1)

    /// Editorial `New York` serif font for place names and trip titles in `.journey`.
    static func editorialFont(size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static func editorialTitle(_ style: Font.TextStyle = .largeTitle, weight: Font.Weight = .bold) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    nonisolated static func editorialUIFont(size: CGFloat, weight: UIFont.Weight = .semibold) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}
