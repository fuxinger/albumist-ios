import Metal
import QuartzCore
import UIKit

/// What the album is drawn on, over Apple's map: clear where the clouds have opened.
@MainActor
final class TravelBookCanvas: UIView {
    override static var layerClass: AnyClass { CAMetalLayer.self }

    /// The simulator has no other layer either.
    var metal: CAMetalLayer { layer as? CAMetalLayer ?? CAMetalLayer() }
    /// Points of the picture for a point of the screen: as sharp as the screen, less where the iPhone cannot keep up.
    private var sharpness = 3.0
    static let least = 1.5

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        let layer = metal
        layer.device = MTLCreateSystemDefaultDevice()
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = true
        layer.isOpaque = false
        layer.maximumDrawableCount = 3
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        resize()
    }

    private func resize() {
        let scale = min(traitCollection.displayScale, sharpness)
        metal.contentsScale = scale
        let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if size.width > 0, size.height > 0, metal.drawableSize != size { metal.drawableSize = size }
    }

    /// The last pictures took too long: fewer points.
    func coarser(_ pace: TravelBookPace) {
        pace.startAgain()
        let now = min(traitCollection.displayScale, sharpness)
        guard now > Self.least else { return }
        sharpness = max(now * 0.75, Self.least)
        resize()
    }

    func empty() { metal.contents = nil }
}
