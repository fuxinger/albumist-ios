import UIKit
import AlbumistCore
import AlbumistMap

/// The pages of the album and the photos on them that come alive.
extension TravelBookPlayer {
    /// A photo that moves by itself, on its page.
    struct Lively {
        let picture: TravelBookPicture
        let print: TravelBookPrint
        let life: ClosedRange<Double>
        var clip: TravelBookClip?
        var isDone = false
    }

    func print(page index: Int, back: Bool, _ printer: TravelBookPrinter) async {
        let plan = back ? pages.left[index] : pages.right[index]
        let photos = await request.photos(plan.prints.map(\.photo), side: TravelBookPage.width * TravelBookPrinter.share)
        guard !Task.isCancelled else { return }
        let trip = ([request.trip] + request.others).first { $0.id == plan.trip }
        let when = plan.trip == request.trip.id ? request.when : trip?.start.formatted(.dateTime.month(.wide).year()) ?? ""
        // The time once, as on the film's own title (A229: "Italien, September 2026" stood over "September 2026").
        let title = FilmTitleText.parts(title: trip?.title ?? "", when: when)
        let page = await printer.page(TravelBookPrinter.Page(plan: plan, title: title.name, when: title.when ?? "", photos: photos))
        renderer?.pictures[back ? .back(index) : .front(index)] = page
        for (number, print) in plan.prints.enumerated() where print.lives {
            guard let photo = photos[print.photo] else { continue }
            let size = Self.size(of: print), picture = TravelBookPicture.living(leaf: index, back: back, print: number)
            let texture = await printer.photo(photo, width: size.width, height: size.height)
            guard !Task.isCancelled, let texture, let renderer else { return }
            renderer.pictures[picture] = texture
            opening.living.insert(picture)
            if print.moves { lively.append(Lively(picture: picture, print: print, life: opening.life(leaf: index, back: back, print: number))) }
        }
    }

    /// Every page after the first, in the order they are seen.
    func printRest(_ printer: TravelBookPrinter) async {
        for index in pages.right.indices {
            if pages.left.indices.contains(index) { await print(page: index, back: true, printer) }
            if index + 1 < pages.right.count { await print(page: index + 1, back: false, printer) }
            guard !Task.isCancelled else { return }
        }
    }

    private static func size(of print: TravelBookPrint) -> TravelBookClip.Size {
        TravelBookClip.Size(width: Int(print.width * TravelBookPrinter.share), height: Int(print.height * TravelBookPrinter.share))
    }

    /// The photos that move by themselves: each is read from a moment before it lives on, and has to be there as it begins; else it stays the
    /// still photo that comes nearer.
    func move(at time: Double, _ renderer: TravelBookRenderer) {
        for index in lively.indices {
            let life = lively[index].life, picture = lively[index].picture
            if time > life.upperBound || clock.skipped != nil {
                lively[index].clip?.stop()
                lively[index].clip = nil
                lively[index].isDone = true
            }
            guard !lively[index].isDone, time > life.lowerBound - Self.early else { continue }
            if let clip = lively[index].clip {
                guard time >= life.lowerBound else { continue }
                if !opening.moving.contains(picture) {
                    guard clip.isReady else {
                        clip.stop()
                        (lively[index].clip, lively[index].isDone) = (nil, true)
                        continue
                    }
                    opening.moving.insert(picture)
                }
                if let texture = clip.picture(at: time - life.lowerBound) { renderer.pictures[picture] = texture }
            } else if time < life.lowerBound {
                let photo = lively[index].print.photo
                lively[index].clip = TravelBookClip(seconds: life.upperBound - life.lowerBound, size: Self.size(of: lively[index].print),
                                                    press: renderer.machine.press) { [request] in await request.motion(photo) }
            }
        }
    }

    /// A photo's motion is fetched so many seconds before it is seen.
    private static let early = 2.6
}
