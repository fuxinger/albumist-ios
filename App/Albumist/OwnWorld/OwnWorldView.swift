#if ALBUMIST_OWNER
import UIKit
import WebKit

/// The page over the whole screen: no touch reaches it, it neither scrolls nor zooms, and VoiceOver passes it by like Apple's map.
final class OwnWorldView: UIView {
    init(web: WKWebView, size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        accessibilityIgnoresInvertColors = true
        backgroundColor = .black
        web.backgroundColor = .black
        web.underPageBackgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(web)
        web.frame = bounds
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// The film's markers lie on it instead of on Apple's map.
    func carry(_ marks: UIView) {
        if marks.superview !== self { addSubview(marks) }
        if marks.frame != bounds { marks.frame = bounds }
    }
}
#endif
