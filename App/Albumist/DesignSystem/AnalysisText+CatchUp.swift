import Foundation
import AlbumistEngine

/// The analysis card's line while a run that goes on catches up (Z122), beside the card's other
/// texts in `AnalysisText` (Presentation.swift, at SwiftLint's length limit).
extension AnalysisText {
    /// "Vorher kurz: Reisen werden erkannt · 12.000 von 38.234 Fotos": the step a run that goes on
    /// checks again before it is back where it stopped, with that step's own count
    /// (`AnalysisCardState.rechecking`).
    static func rechecking(_ position: AnalysisCardState.Position) -> String {
        let line = String(localized: "Vorher kurz: \(position.step.labelText)")
        return position.hasCount ? line + " · " + count(position) : line
    }
}
