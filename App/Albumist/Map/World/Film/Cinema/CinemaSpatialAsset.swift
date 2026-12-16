import Foundation
import CoreGraphics
import AlbumistMap

/// Ergebnis der Spatial-Vorverarbeitung für ein einzelnes PoC-Foto.
/// Alle schweren Texturen liegen komprimiert auf Disk; während der Metal-Wiedergabe
/// lädt `CinemaMetalStage` nur den aktuellen und nächsten Stopp ins VRAM.
struct CinemaSpatialAsset: Codable, Sendable {
    let stopIndex: Int
    let slot: CinemaPhotoSlot
    let imageName: String
    let width: Int
    let height: Int

    /// Dateinamen relativ zum Asset-Cache-Verzeichnis.
    let fgColorFile: String        // RGBA8 PNG (Vordergrund mit weich gefedertem Alpha)
    let bgColorFile: String        // RGBA8 PNG (Push-Pull-inpainteter Hintergrund)
    let fgDepthFile: String        // 16-Bit Graustufen PNG (normierte inverse Tiefe, 0=fern, 65535=nah)
    let bgDepthFile: String        // 16-Bit Graustufen PNG (inpaintete Hintergrund-Tiefe)

    /// Qualitäts- & Regie-Metadaten für `SpatialPortal.metal` und `CinemaTimeline`.
    let horizonAngleDegrees: Double
    let attentionFocusX: Double     // 0..1 (links..rechts)
    let attentionFocusY: Double     // 0..1 (oben..unten)
    /// Polaritäts-Check (untere Bildhälfte minus obere): sollte bei Landschaften positiv sein (> 0).
    let bottomMinusTopDepth: Double
    let edgeJumpRatio: Double       // Anteil Pixel mit steilem Tiefensprung
    let disocclusionPercent: Double
    let foregroundPercent: Double
    let parallaxSafetyScore: Double // [0.35 .. 1.0], drosselt Parallaxe bei feinen Kanten
    let extractedLight: CinemaLightProfile
    let prepMilliseconds: Double
}

/// Aggregierter Diagnose-Bericht für `poc-cinema-spatial-diagnostics.json` (ohne private Pfade/Orte).
struct CinemaSpatialBatchReport: Codable, Sendable {
    let modelName: String
    let totalPrepMilliseconds: Double
    let footprintBeforePrepMB: Double
    let peakFootprintDuringPrepMB: Double
    let footprintAfterModelUnloadMB: Double
    let assets: [CinemaSpatialAsset]
}

/// Präzise Messung des tatsächlichen iOS-/macOS-Speicherverbrauchs (`phys_footprint`,
/// exakt die Kennzahl, gegen die iOS Jetsam prüft). Über `PrototypeMemory`: Swift 6 lässt `mach_task_self_`
/// nur in einer Datei zu, die allein `@preconcurrency import Darwin` importiert (siehe dort); -1, wenn der Kernel nicht antwortet.
enum CinemaMemoryProbe {
    static func physicalFootprintMB() -> Double {
        PrototypeMemory.footprintMB() ?? -1
    }
}
