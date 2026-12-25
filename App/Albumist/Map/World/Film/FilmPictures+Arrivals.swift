import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// A stop's card never opens empty (`FilmPhotoArrivals`, Z569): until its photo is worked out for the film, it is kept as Photos gave it.
extension FilmPictures {
    func came(_ image: UIImage, stop: Int, id: AssetID?) {
        arrivals.came(stop, at: CACurrentMediaTime())
        asItCame[stop] = (image, id)
    }

    /// The card of `stop` begins to show; whether there is a photo for it. One that is not worked out yet shows as it came, its middle
    /// filling the card, without depth, and stays like that.
    func opens(_ stop: Int) -> FilmPhotoArrivals.Shown {
        let shown = arrivals.opens(stop, at: CACurrentMediaTime())
        guard shown == .asItCame, large[stop] == nil, let photo = asItCame.removeValue(forKey: stop) else { return shown }
        large[stop] = photo.image
        focus[stop] = .center
        if let id = photo.id { leadAssetID[stop] = id }
        // Its own soft colours around it while it grows (`FilmBackdropLayer`).
        Task { [weak self] in
            let soft = await Task.detached(priority: .userInitiated) { FilmPictureCut.soft(photo.image) }.value
            guard let self, self.large[stop] === photo.image else { return }
            self.soft[stop] = soft
        }
        return shown
    }

    /// The further photos of the most beautiful stop.
    func fetchMontage(_ stop: Int) {
        let extras = givenMontage[stop] ?? []
        let startIdx = (choice[stop] ?? 0) + 1
        let extraIDs = ( extras.isEmpty && given == nil && ids.indices.contains(stop) && startIdx < ids[stop].count )
            ? Array(ids[stop].dropFirst(startIdx).prefix(2)) : []
        guard !extras.isEmpty || !extraIDs.isEmpty else { return }
        let token = issueBuildToken(), px = pixels, depth = enablesDepth
        montageTokens[stop] = token
        montageLoads[stop] = Task { [weak self] in
            let built = await Self.buildMontageAssets(givenImages: Array(extras.prefix(2)), assetIDs: extraIDs,
                                                      pixels: px, wantsDepth: depth)
            guard !Task.isCancelled, let self, self.montageTokens[stop] == token else { return }
            self.montageLoads[stop] = nil
            self.montageTokens[stop] = nil
            if !built.isEmpty { self.montage[stop] = built }
        }
    }
}
