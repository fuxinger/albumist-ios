import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// The passport (draft 3, „So bauen“, Fuchs 22.12.2026, E30-109): each kind of page, the lists behind its numbers, the question about a
/// change of planes, a country's places and the start page's two tiles, drawn and checked as every main screen is.
extension ScreenImageTests {
    enum PassportState: String, CaseIterable, Sendable {
        case start, overview, map, stamps, asked, country, transferCountry, next, onlyHome, empty
        case countries, continents, places, trips, home, transfer, share, place
        /// „Dein Reisepass ist da“ while it stamps itself and at its words; „Neues Land!“ at its words.
        case momentStamps, momentFirst, momentNew

        /// The states drawn in a variant. All at the default and at the largest text. The other variants change only colours (more
        /// contrast) or room (a wider iPhone), so there one state of each kind of view stands for its kind: drawing all of them six
        /// times took 5.4 of the 15 minutes of the step "Screen images in German", which then ran out (UI run 51105347887).
        static func drawn(in variant: ScreenVariant) -> [PassportState] {
            if variant.increaseContrast { return [.overview, .country, .countries, .momentNew] }
            return variant.width > 375 ? [.start, .overview, .map, .country] : allCases
        }

        /// What only this state shows, as `Screen.expected`.
        var expected: [String] {
            switch self {
            case .start: ["startPage.passport"]
            case .empty: ["Noch keine Reise", "No Trip Yet"]
            case .place: ["passport.place"]
            case .asked: ["passport.asked"]
            case .overview, .map, .stamps, .country, .transferCountry, .next, .onlyHome: ["passport.close"]
            case .countries, .continents, .places, .trips, .home, .transfer, .share: ["passport.sheet.close"]
            case .momentStamps: ["passport.moment.skip"]
            case .momentFirst: ["passport.moment.words"]
            case .momentNew: ["passport.moment.done"]
            }
        }

        @MainActor
        private var count: TravelCount {
            switch self {
            case .onlyHome: PassportFixture.count(only: ["bodensee"])
            case .empty: PassportFixture.count(only: [])
            case .transferCountry: PassportFixture.count(countedTransfers: ["QA"])
            default: PassportFixture.count()
            }
        }

        private var page: Passport.Page {
            switch self {
            case .map: .map
            case .stamps: .stamps(0)
            // The ninth country, and pale beside it the one with a change of planes only: „Warst du hier?“
            case .asked: .stamps(1)
            case .country, .share: .country("IT")
            case .transferCountry: .country("QA")
            case .next: .next
            default: .overview
            }
        }

        private var sheet: PassportSheet? {
            switch self {
            case .countries: .countries
            case .continents: .continents
            case .places: .places
            case .trips: .trips
            case .home: .home
            case .transfer: .question("QA")
            case .share: .share
            default: nil
            }
        }

        @MainActor
        func screen() -> (view: AnyView, model: AppModel) {
            let count = count, passport = Passport(count: count), model = PassportFixture.model(count)
            if let sheet {
                return (AnyView(PassportSheetView(sheet: sheet, passport: passport, year: .constant(nil), page: page, act: { _ in })), model)
            }
            switch self {
            case .start: return (AnyView(ScreenTabs(selected: 0) { OverviewView() }), model)
            case .empty: return (AnyView(ScreenTabs(selected: 0) { PassportView() }), model)
            case .momentStamps, .momentFirst, .momentNew: return (AnyView(moment(passport)), model)
            case .place: return (AnyView(ScreenTabs(selected: 0) { PassportPlaceView(country: "IT", place: "Rom") }), model)
            default: return (AnyView(ScreenTabs(selected: 0) { PassportScreen(passport: passport, opensAt: page) }), model)
            }
        }

        /// The moment as it stands on the dark stage; the stage itself needs Photos.
        @MainActor
        private func moment(_ passport: Passport) -> some View {
            let show = PassportMomentShow(self == .momentNew ? .newCountry("IS") : .firstStamps, passport: passport, fades: false, speaks: false)
            show.standForTesting(words: self != .momentStamps)
            return PassportMomentView(show: show, filmIsLocked: self == .momentNew ? false : nil, tile: { nil }, onClose: { _ in })
        }
    }

    /// How tall a page is drawn for its checks: the longest (a country's trips and photos at the largest text) and room to spare. Not
    /// `pageHeight`: at 14,000 pt every picture of the paper took seconds, and the test ran out of its 40 minutes (Mac proof 51011674284).
    static let passportHeight: CGFloat = 6_000

    /// The start page and a country with its photos are longer: 14,000 pt at the largest text (Mac run 51079186577), and on the widest
    /// iPhone, where the photos are larger, a country just over 6,000 (Mac run 51091231789).
    private static func height(of state: PassportState, _ variant: ScreenVariant) -> CGFloat {
        guard [.start, .country].contains(state) else { return passportHeight }
        return variant.largest ? pageHeight : 8_000
    }

    /// In English also as wide as the iPhone 18 Pro; the German run has the widest iPhone.
    @Test(arguments: ScreenVariant.forThisRun + (ScreenVariant.runLanguage == "en" ? [.pro] : []))
    func passportStates(_ variant: ScreenVariant) async throws {
        let began = Date(), states = PassportState.drawn(in: variant)
        defer { print("SCREEN_FACT passport \(variant.name): \(Int(Date().timeIntervalSince(began))) s for \(states.count) states") }
        await PassportGeography.shared.load(from: nil, countries: Passport(count: PassportFixture.count()).countries.map(\.code) + ["QA"])
        for state in states {
            let start = Date()
            defer { print("SCREEN_FACT passport-\(state.rawValue) \(variant.name) \(String(format: "%.1f", Date().timeIntervalSince(start))) s") }
            let name = "passport-\(state.rawValue)", (view, model) = state.screen()
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: state.expected)
            ScreenRendering.emit("screen-\(name)-\(variant.name)", shown)
            shown.close()

            let height = Self.height(of: state, variant)
            let page = try await ScreenRendering.render(view, variant, height: height, model: model, expecting: state.expected)
            defer { page.close() }
            let elements = page.elements()
            #expect(ScreenTree.shows(elements, state.expected), "\(name) \(variant.name): none of \(state.expected) read back, the state did not draw")
            #expect(page.overflow() <= 1, "\(name) \(variant.name): the page runs \(Int(page.overflow())) pt past \(Int(height))")
            // The pages of the book have fixed places; at the largest text their words are rows under the book.
            if [.overview, .map, .next, .onlyHome].contains(state) {
                let overlaps = ScreenChecks.overlaps(in: elements, screen: CGRect(x: 0, y: 0, width: variant.width, height: height))
                #expect(overlaps.isEmpty, "\(name) \(variant.name): \(overlaps.joined(separator: "; "))")
            }
            Self.check(name, variant, elements: elements, in: page, fonts: ScreenRendering.lineFonts(variant))
            if [.overview, .country, .onlyHome].contains(state) { checkPager(name, variant, elements) }
            if state == .countries, variant.largest { checkCountryRows(elements, variant) }
            // The print of the page does not grow with the text size: its words stand again as rows under the book.
            if state == .country, variant.largest {
                let first = variant.english ? "First visit: " : "Erster Besuch: "
                #expect(elements.contains { $0.label.hasPrefix(first) }, "\(name) \(variant.name): no row '\(first)…' under the book")
            }
        }
    }

    /// „6 von 14“ or the dots between the arrows: VoiceOver swipes it up and down, so it is a control and needs a finger's height. Apple's audit
    /// failed it at 18 points (UI run 51105347887); no check here looked at the size of a control that is no button.
    private func checkPager(_ name: String, _ variant: ScreenVariant, _ elements: [ScreenChecks.Element]) {
        let pagers = elements.filter { $0.identifier == "passport.pager" }
        #expect(pagers.count == 1, "\(name) \(variant.name): \(pagers.count) controls named passport.pager read back")
        for pager in pagers {
            print("SCREEN_FACT \(name) \(variant.name) pager \(Int(pager.frame.width))x\(Int(pager.frame.height))")
            #expect(min(pager.frame.width, pager.frame.height) >= 43.5, "\(name) \(variant.name): the page control is \(pager.frame.size)")
        }
    }

    /// At the largest size a row of „Alle Länder“ holds the country's name in whole words (P3-11 / G3-01).
    private func checkCountryRows(_ elements: [ScreenChecks.Element], _ variant: ScreenVariant) {
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let name = Double(UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits).lineHeight)
        let small = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        let rows = elements.filter { $0.identifier == "passport.country" }
        #expect(!rows.isEmpty, "countries \(variant.name): no country row (passport.country) read back")
        for row in rows {
            // Beside the words: the chevron and its space, and the list's own margins, which the frame has too ("March 2024" broke at 274 pt,
            // measured with 283 it stood on one line; Mac run 51079186577).
            let width = row.frame.width - 92, words = row.label.components(separatedBy: ", ").dropFirst().joined(separator: ", ")
            let underneath = (words as NSString).boundingRect(with: CGSize(width: width, height: 2_000), options: .usesLineFragmentOrigin,
                                                              attributes: [.font: small], context: nil).height
            let allowed = ScreenChecks.countryRowAllowedHeight(label: row.label, nameLine: name, stamp: 48, underneath: Double(underneath))
            #expect(Double(row.frame.height) <= allowed,
                    "countries \(variant.name): the row '\(row.label)' is \(Int(row.frame.height)) pt tall, more than \(Int(allowed)): broken mid-word")
        }
        print("SCREEN_FACT countries \(variant.name): \(rows.count) country rows measured")
    }

    /// The pictures people share: the whole page, at three times its points, and no name of a town in what a shared page says.
    @Test func passportSharePictures() async throws {
        let passport = Passport(count: PassportFixture.count())
        for (name, page) in [("overview", Passport.Page.overview), ("map", .map), ("stamps", .stamps(0)), ("country", .country("IT"))] {
            let image = PassportShareImage(passport: passport, page: page)
            let png = try await image.pngData()
            let picture = try #require(UIImage(data: png))
            #expect(picture.size == CGSize(width: 1_215, height: 1_728), "\(name): \(picture.size)")
            AtlasRenderingTests.emit("passport-share-\(name)", picture.jpegData(compressionQuality: 0.3))
        }
    }
}
