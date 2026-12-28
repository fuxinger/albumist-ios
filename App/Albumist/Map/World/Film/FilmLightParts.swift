import CoreGraphics

// What the light line is made of besides itself (`FilmLightView.show`).

struct FilmLightRun {
    var bright: [[CGPoint]]
    var faint: [[CGPoint]]
    var head: CGPoint?
    var light: Double
    var size = 1.0
    var isCometWake = false
}

struct FilmLightDots {
    var solid: [CGPoint] = []
    var fading: [CGPoint] = []
    var fadingOpacity = 0.0

    mutating func add(_ point: CGPoint, opacity: Double) {
        if opacity >= 0.999 {
            solid.append(point)
        } else {
            fading.append(point)
            fadingOpacity = max(fadingOpacity, opacity)
        }
    }
}

struct FilmFoot {
    var point: CGPoint
    var strength: Double
}

struct FilmLightRing {
    var center: CGPoint
    var radius: Double
    var opacity: Double
}
