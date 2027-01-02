#if ALBUMIST_OWNER
import Observation
import SwiftUI
import UIKit

/// The start page's picture in SwiftUI's hands (A299): the floor with the photos lies under everything on the page, the silk over everything. Both are
/// made once the graphics chip's programs are there, and both the first opening and the page itself draw on them, one after the other.
@MainActor @Observable
final class VoyageCanvas {
    private(set) var silk: SilkView?
    private(set) var machine: SilkMachine?
    /// This iPhone cannot draw it: the page shows plain photos.
    private(set) var isMissing = false

    func begins() async {
        guard silk == nil, !isMissing else { return }
        guard let made = await SilkMachine.shared.value else { return isMissing = true }
        guard silk == nil else { return }
        (machine, silk) = (made, SilkView(made, over: SilkFloor(made)))
    }
}

/// The photos' layer.
struct VoyageFloorView: UIViewRepresentable {
    let silk: SilkView

    func makeUIView(context: Context) -> UIView { silk.floor ?? UIView() }
    func updateUIView(_ view: UIView, context: Context) {}
}

/// The silk's layer.
struct VoyageSilkView: UIViewRepresentable {
    let silk: SilkView

    func makeUIView(context: Context) -> UIView { silk }
    func updateUIView(_ view: UIView, context: Context) {}
}

/// Silk that lies still: on the first day, under the title of the settings.
struct VoyageStillSilk: UIViewRepresentable {
    /// What is seen on a page of this size.
    var picture: @MainActor (CGSize) -> VoyagePicture

    func makeUIView(context: Context) -> SilkRoom {
        let room = SilkRoom()
        room.fills { [weak room] view, _ in room?.laysOut = { [weak view] in view?.show(SilkScene(picture: picture($0))) } }
        return room
    }

    func updateUIView(_ room: SilkRoom, context: Context) {
        guard let view = room.silk else { return }
        room.laysOut = { [weak view] in view?.show(SilkScene(picture: picture($0))) }
    }
}

/// Holds a silk's view of its own once the graphics chip's programs are there.
@MainActor
final class SilkRoom: UIView {
    private(set) weak var silk: SilkView?
    var laysOut: ((CGSize) -> Void)? {
        didSet {
            laidOut = .zero
            setNeedsLayout()
        }
    }
    private var laidOut = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func fills(_ ready: @escaping @MainActor (SilkView, SilkMachine) -> Void) {
        Task { [weak self] in
            guard let machine = await SilkMachine.shared.value, let self else { return }
            let view = SilkView(machine)
            view.frame = bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(view)
            silk = view
            ready(view, machine)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let laysOut, bounds.width > 0, bounds.height > 0, bounds.size != laidOut else { return }
        laidOut = bounds.size
        laysOut(bounds.size)
    }
}
#endif
