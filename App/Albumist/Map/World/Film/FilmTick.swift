import QuartzCore

/// Weak display-link proxy (`DisplayLinkTarget`).
@MainActor final class FilmTick: NSObject {
    weak var player: FilmPlayer?

    init(player: FilmPlayer) {
        self.player = player
        super.init()
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let player else {
            link.invalidate()
            return
        }
        player.tick(link)
    }
}
