import Foundation

/// When an iPhone plays the trip film with everything in it: the album around it and the photos that swing. Too hot or, for the album, too
/// short of memory it leaves them out. Saving its battery it does not (Z570, Fuchs 24.12.2026, at 15 % in the Low Power Mode: „Hä? Ich sehe
/// einen alte Film Version?“): who taps "Film abspielen" wants this film, and iOS itself then slows the screen down.
public enum FilmPower {
    /// The least memory iOS still leaves the app for the album, in bytes.
    public static let leastMemory = 700 * 1_048_576

    /// What stands in the way of the album, in the diagnostics report's words; nil: nothing. `heat`: `ProcessInfo.ThermalState`'s number
    /// (nominal 0, fair 1, serious 2, critical 3). `left`: what iOS still leaves the app, 0 where it does not say (the simulator).
    public static func albumObstacle(heat: Int, left: Int) -> String? {
        guard isCool(heat) else { return "warm" }
        return left == 0 || left > leastMemory ? nil : "memory"
    }

    /// Whether a photo may swing.
    public static func isCool(_ heat: Int) -> Bool { heat < 2 }
}
