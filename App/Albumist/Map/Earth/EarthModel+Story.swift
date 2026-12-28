import UIKit
import AlbumistCore
import AlbumistMap

/// „2011 bis heute“ (`EarthShow`): only over its button, and over at any moment.
extension EarthModel {
    /// Not before the earth is drawn and has its colours: until then a tap would do nothing.
    var canTell: Bool { year == nil && content.story.isWorthTelling && problem == nil && bloomed }

    func tellStory() {
        guard telling == nil, canTell else { return }
        tapped = nil
        grip = nil
        motion.halt()
        colours.set(Set([content.homeCountry].compactMap { $0 }))
        let half = halfWidths
        show = EarthShow(story: content.story, home: content.home, since: content.sinceYear, countries: content.countries(year: nil).count,
                         frame: motion.frame, calm: calm) { half[$0] ?? 0.05 }
        telling = .quiet(year: content.sinceYear ?? content.story.visits.first?.year ?? 0)
        needsPicture()
    }

    func tell(_ event: EarthShow.Event) {
        switch event {
        case .fly(let aim, let seconds):
            if calm { fade { $0.motion.jump(to: aim) } } else { motion.fly(to: aim, seconds: seconds, rise: EarthView.storyRise) }
        case .home(let year): telling = .home(year: year)
        case .quiet:
            if let year = telling?.year { telling = .quiet(year: year) }
        case .step(let step):
            telling = .step(year: step.year, step.words)
            for visit in step.visits {
                if calm { colours.show(visit.code) } else { colours.start(visit, whole: reaches[visit.code] ?? 0.3) }
            }
            say(EarthWords.told(telling))
        case .total(let countries, let since):
            telling = .total(countries: countries, since: since)
            say(EarthWords.told(telling))
        case .end: endStory()
        }
    }

    /// „Überspringen“, or a finger on the earth: at once the whole earth with all its colours.
    func skip() {
        guard telling != nil else { return }
        endStory()
        go(to: motion.frame.all(over: content.story.visits.map(\.place)), seconds: 0.5)
    }

    private func endStory() {
        show = nil
        telling = nil
        colours.set(content.coloured(year: year))
        // Every colour came once more, or was skipped: none of them comes by itself the next time.
        seen.add(content.story.visits.map(\.code))
        needsPicture()
    }

    private func say(_ words: String) { UIAccessibility.post(notification: .announcement, argument: words) }
}

extension EarthModel.Telling {
    var year: Int {
        switch self {
        case .home(let year), .step(let year, _), .quiet(let year), .total(_, let year): year
        }
    }
}
