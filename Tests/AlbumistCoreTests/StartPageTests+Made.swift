import Foundation
import Testing
@testable import AlbumistCore

/// The start page once albums are made, for the visit, and when the analysis ends (`StartPageTests`).
extension StartPageTests {
    // MARK: "Angelegt" only once the album is there (7B)

    /// "Anlegen" picks the suggestion for its plan while the album is made: still open, so the
    /// card shows its work, not "Angelegt". Made, the run clears the pick before the suggestions
    /// are matched again: the trip counts as made meanwhile, never open in between. Once
    /// the page saw it done, "Widerrufen" brings it back in its place.
    @Test func aCardSaysMadeOnlyOnceItsAlbumIsInPhotos() {
        let all = [Self.kyoto, Self.rome, Self.split]
        let shelf = [Self.split.id, Self.rome.id]
        let plan = AlbumistID("plan.split")
        var visit = StartVisit()
        visit.saw(Self.page(all, nothingMade: false, visit: visit))
        visit.create(Self.split.id)
        let running = Self.page(all, nothingMade: false, visit: visit)
        #expect(running.made.isEmpty, "no \"Angelegt\" before the album exists")
        #expect(running.shelf?.trips == shelf)
        visit.made(Self.split.id, by: plan)
        let cleared = Self.page(all, nothingMade: false, visit: visit)
        #expect(cleared.made == [Self.split.id])
        #expect(cleared.seenDone.isEmpty)
        #expect(cleared.shelf?.trips == shelf, "the made card stays in its place")
        let matched = Self.page(all, open: [Self.kyoto, Self.rome], nothingMade: false, visit: visit)
        #expect(matched.made == [Self.split.id])
        #expect(matched.seenDone == [Self.split.id])
        #expect(matched.shelf?.trips == shelf)
        visit.saw(matched)
        #expect(visit.awaitingDone.isEmpty)
        let undone = Self.page(all, nothingMade: false, visit: visit)
        #expect(undone.made.isEmpty)
        #expect(undone.shelf?.trips == shelf, "open again, in its place")
    }

    /// A run with gaps leaves the album short of photos, so the suggestion stays open: the card
    /// says "Angelegt" for the visit, until the plan that made it is taken back.
    @Test func aCardMadeWithGapsSaysMadeUntilItsPlanIsTakenBack() {
        let all = [Self.kyoto, Self.rome]
        let plan = AlbumistID("plan.kyoto")
        var visit = StartVisit()
        visit.create(Self.kyoto.id)
        visit.made(Self.kyoto.id, by: plan)
        #expect(Self.page(all, nothingMade: false, visit: visit).made == [Self.kyoto.id])
        visit.undone([AlbumistID("plan.other")])
        #expect(Self.page(all, nothingMade: false, visit: visit).made == [Self.kyoto.id], "another plan was taken back")
        visit.undone([plan])
        #expect(Self.page(all, nothingMade: false, visit: visit).made.isEmpty)
        // Made without a known plan: held until the page sees it done.
        var unknown = StartVisit()
        unknown.made(Self.rome.id, by: nil)
        #expect(unknown.created == [Self.rome.id])
        #expect(Self.page(all, nothingMade: false, visit: unknown).made == [Self.rome.id])
    }

    /// "Anlegen" with the free albums used up opens the purchase sheet; after the purchase the
    /// album is made from there (`continueQuickCreate`) and its banner is all the page hears of
    /// it (review A of design wave 1, finding 10). The banner of a card tapped in this visit
    /// makes it "Angelegt" as the direct way does, also when its run left gaps; a banner for a
    /// suggestion this visit did not create changes nothing.
    @Test func aCardMadeAfterThePurchaseSheetSaysMade() {
        let all = [Self.kyoto, Self.rome]
        let plan = AlbumistID("plan.kyoto")
        var visit = StartVisit()
        visit.create(Self.kyoto.id)
        #expect(Self.page(all, nothingMade: false, visit: visit).made.isEmpty, "the purchase sheet is up")
        visit.announced(Self.rome.id, by: AlbumistID("plan.rome"))
        #expect(visit.awaitingDone.isEmpty, "made from another screen")
        #expect(!visit.created.contains(Self.rome.id))
        visit.announced(Self.kyoto.id, by: plan)
        #expect(Self.page(all, nothingMade: false, visit: visit).made == [Self.kyoto.id], "made with gaps: still open")
        #expect(Self.page(all, open: [Self.rome], nothingMade: false, visit: visit).made == [Self.kyoto.id])
        // Told twice (the direct way says it too): the same.
        let once = visit
        visit.announced(Self.kyoto.id, by: plan)
        visit.made(Self.kyoto.id, by: plan)
        #expect(visit == once)
        visit.undone([plan])
        #expect(Self.page(all, nothingMade: false, visit: visit).made.isEmpty, "\"Widerrufen\"")
    }

    // MARK: "Deine ersten Alben" for the visit

    /// Once shown, "Deine ersten Alben" stays for the visit with what is left of it: an album of it
    /// made from its trip leaves it, the others stay, and no other suggestion joins
    /// (the model would offer one meanwhile). Made completely, it goes.
    @Test func theStarterSetStaysWithWhatIsLeft() {
        let all = [Self.kyoto, Self.rome, Self.split, Self.italy, Self.japan]
        var visit = StartVisit()
        let first = Self.page(all, starterSet: 3, visit: visit)
        #expect(first.starterSet == [Self.kyoto.id, Self.rome.id, Self.split.id])
        visit.saw(first)
        visit.create(Self.rome.id)
        let one = Self.page(all, open: [Self.kyoto, Self.split, Self.italy, Self.japan], starterSet: 3,
                            nothingMade: false, visit: visit)
        #expect(one.starterSet == [Self.kyoto.id, Self.split.id])
        visit.saw(one)
        let two = Self.page(all, open: [Self.split, Self.italy, Self.japan], starterSet: 3, nothingMade: false, visit: visit)
        #expect(two.starterSet == [Self.split.id])
        // A card of it made and not yet seen done does not stay in it either.
        visit.made(Self.split.id, by: AlbumistID("plan.split"))
        #expect(Self.page(all, open: [Self.split, Self.italy, Self.japan], starterSet: 3, nothingMade: false,
                          visit: visit).starterSet == nil)
        #expect(Self.page(all, open: [Self.italy, Self.japan], starterSet: 3, nothingMade: false, visit: visit).starterSet == nil)
        // Picked for its own preview, its albums are open still: the card stays as it was.
        var picked = StartVisit()
        picked.saw(Self.page(all, starterSet: 3, visit: picked))
        #expect(Self.page(all, starterSet: 3, nothingMade: false, visit: picked).starterSet
                == [Self.kyoto.id, Self.rome.id, Self.split.id])
    }

    /// "Deine ersten Alben" never offers more albums than are free now (review A of design wave 1,
    /// finding 2): an album made from a card outside the set uses a free one, and "10 Alben
    /// kostenlos anlegen" over 9 free albums opened a preview that asked for the purchase. The
    /// set kept for the visit is cut to what is free, best first; with none left it goes. A set formed now is cut first
    /// and then needs three.
    @Test func theStarterSetOffersNoMoreThanIsFree() {
        let all = [Self.kyoto, Self.rome, Self.split, Self.italy, Self.japan]
        var visit = StartVisit()
        let first = Self.page(all, starterSet: 4, freeLimit: 10, visit: visit)
        #expect(first.starterSet == [Self.kyoto.id, Self.rome.id, Self.split.id, Self.italy.id])
        visit.saw(first)
        #expect(Self.page(all, starterSet: 4, freeLimit: 4, nothingMade: false, visit: visit).starterSet?.count == 4)
        #expect(Self.page(all, starterSet: 4, freeLimit: 3, nothingMade: false, visit: visit).starterSet
                == [Self.kyoto.id, Self.rome.id, Self.split.id])
        #expect(Self.page(all, starterSet: 4, freeLimit: 1, nothingMade: false, visit: visit).starterSet == [Self.kyoto.id])
        let none = Self.page(all, starterSet: 4, freeLimit: 0, nothingMade: false, visit: visit)
        #expect(none.starterSet == nil)
        #expect(Self.names(none) == ["hero", "shelf", "world", "suggestions", "moreAlbums"])
        // Unlocked meanwhile: what was shown comes back, nothing joins.
        #expect(Self.page(all, starterSet: 5, freeLimit: 10, nothingMade: false, visit: visit).starterSet?.count == 4)
        // Formed now.
        #expect(Self.page(all, starterSet: 5, freeLimit: 3).starterSet == [Self.kyoto.id, Self.rome.id, Self.split.id])
        #expect(Self.page(all, starterSet: 5, freeLimit: 2).starterSet == nil, "fewer than three")
    }

    /// An interrupted plan offers "Rest anlegen" as the page's one filled button: no
    /// "Deine ersten Alben" beside it, also not one shown before in the visit.
    @Test func noStarterSetBesideAnInterruptedPlan() {
        let all = [Self.kyoto, Self.rome, Self.split]
        var visit = StartVisit()
        let shown = Self.page(all, starterSet: 3, visit: visit)
        #expect(shown.starterSet != nil)
        visit.saw(shown)
        let beside = Self.page(all, starterSet: 3, interrupted: true)
        #expect(beside.starterSet == nil)
        #expect(Self.names(beside) == ["hero", "shelf", "world", "suggestions"])
        #expect(Self.page(all, starterSet: 3, interrupted: true, visit: visit).starterSet == nil)
    }

    // MARK: "Weitere Alben" at the end

    /// "Weitere Alben" closes the albums whenever there is a suggestion besides the trips, also when each is decided, and
    /// says "Wird neu berechnet" while the suggestions are made anew. Only a page without a trip has "Deine Welt" under it.
    @Test func weitereAlbenClosesThePage() {
        let all = [Self.kyoto, Self.rome, Self.italy, Self.lindau]
        #expect(Self.page(all, open: [Self.rome]).sections.last == .moreAlbums(.init(openCount: 0, withTrips: true)),
                "Kyoto and Split are set aside: only this line leads to them")
        #expect(Self.page(all, open: [], rebuilding: true).sections.suffix(2)
            == [.moreAlbums(.init(openCount: 0, withTrips: true, rebuilding: true)), .world])
        #expect(Self.page(all, analysedOnce: false).sections.last?.id == "moreAlbums")
        for page in [Self.page([Self.italy]), Self.page(all, open: [])] {
            #expect(Self.names(page).suffix(2) == ["moreAlbums", "world"], "no trip above: the albums come first")
        }
        #expect(Self.page([]).moreAlbums == nil)
    }

    // MARK: A cut-off analysis

    /// An analysis that ended part way ("58 von 246 Fotos analysiert", never "Analyse fertig").
    /// The first one cut off has not gone through: the trips found so far stay under "Schon gefunden", no "Deine
    /// ersten Alben" yet (the best albums come from the whole library), nothing says "Alles erledigt".
    @Test func aCutOffAnalysisSaysHowFarItGot() {
        for wentThrough in [false, true] {
            #expect(AnalysisDoneLine.make(photos: 246, analyzed: 58, givenUp: 0, later: 0, wentThrough: wentThrough) == .partly(analyzed: 58, photos: 246))
            #expect(AnalysisDoneLine.make(photos: 246, analyzed: 58, givenUp: 0, later: 12, wentThrough: wentThrough) == .partly(analyzed: 58, photos: 246))
            #expect(AnalysisDoneLine.make(photos: 246, analyzed: 0, givenUp: 0, later: 0, wentThrough: wentThrough) == .partly(analyzed: 0, photos: 246))
        }
        let all = [Self.kyoto, Self.rome, Self.split, Self.italy]
        let page = Self.page(all, analysedOnce: false, starterSet: 4)
        #expect(Self.names(page) == ["shelf", "suggestions", "moreAlbums"])
        #expect(page.shelf?.finding == true)
        #expect(page.starterSet == nil)
        #expect(Self.names(Self.page(all, open: [], analysedOnce: false)) == ["suggestions", "moreAlbums"])
    }

    // MARK: "Bescheid sagen, wenn fertig" (3B)

    @Test func theNotificationIsOfferedOnceTheAnalysisTakesAWhile() {
        let now = Self.now
        func notice(goesOn: Bool = true, finishIn: TimeInterval? = 600, first: Bool = false,
                    permission: FinishNotice.Permission = .notAsked, allowedHere: Bool = false) -> FinishNotice? {
            FinishNotice.make(runGoesOn: goesOn, finish: finishIn.map { now.addingTimeInterval($0) }, now: now,
                              firstAnalysis: first, permission: permission, allowedHere: allowedHere)
        }
        #expect(notice() == .offer)
        #expect(notice(finishIn: FinishNotice.minimumWait) == .offer)
        #expect(notice(finishIn: 60) == nil, "almost done: not worth a question")
        #expect(notice(goesOn: false) == nil, "paused, a quick check or the overnight refinement")
        // No estimate yet: the first analysis takes long anyway, a later run maybe not.
        #expect(notice(finishIn: nil, first: true) == .offer)
        #expect(notice(finishIn: nil) == nil)
        // Answered: a "no" is never asked again, a "yes" is confirmed where it was given.
        #expect(notice(permission: .denied) == nil)
        #expect(notice(permission: .allowed) == nil)
        #expect(notice(permission: .allowed, allowedHere: true) == .promised)
        #expect(notice(goesOn: false, permission: .allowed, allowedHere: true) == nil)
    }

    // MARK: The analysis line when it is done (draft B)

    @Test func theDoneLineSaysWhetherSomethingFollows() {
        // No photo: no line (the card for an empty library or the count card says it, D-19).
        #expect(AnalysisDoneLine.make(photos: 0, analyzed: 0, givenUp: 0, later: 0, wentThrough: true) == nil)
        #expect(AnalysisDoneLine.make(photos: 14_381, analyzed: 14_381, givenUp: 0, later: 0, wentThrough: true) == .all(photos: 14_381))
        #expect(AnalysisDoneLine.make(photos: 14_381, analyzed: 14_380, givenUp: 0, later: 0, wentThrough: true) == .partly(analyzed: 14_380, photos: 14_381))
        #expect(AnalysisDoneLine.make(photos: 14_381, analyzed: 14_381, givenUp: 0, later: 998, wentThrough: true) == .restLater)
        #expect(AnalysisDoneLine.make(photos: 1, analyzed: 1, givenUp: 0, later: 0, wentThrough: true) == .all(photos: 1))
        // A few that cannot be read do not hold it back (Z490); a new iPhone with most photos still in iCloud is not done (Z659).
        func ended(_ photos: Int, givenUp: Int) -> AnalysisDoneLine? {
            .make(photos: photos, analyzed: photos - givenUp, givenUp: givenUp, later: 0, wentThrough: true)
        }
        for (photos, few) in [(2, 1), (30, 3), (299, 3), (9_000, 90), (50_000, 500)] {
            #expect(ended(photos, givenUp: few) == .unreadable(photos: few), "\(few) of \(photos)")
            #expect(ended(photos, givenUp: photos - 1) == (photos == 2 ? .unreadable(photos: 1) : .partly(analyzed: 1, photos: photos)), "\(photos)")
        }
        #expect(ended(9_000, givenUp: 91) == .partly(analyzed: 8_909, photos: 9_000) && ended(9_000, givenUp: 91)?.isDone == false)
        #expect(ended(3, givenUp: 3) == .partly(analyzed: 0, photos: 3), "nothing read is not done")
        // "Den Rest holt Albumist später nach" under the line, or when Albumist last looked.
        #expect(AnalysisDoneLine.partly(analyzed: 58, photos: 246).restFollows)
        #expect(AnalysisDoneLine.restLater.restFollows)
        #expect(!AnalysisDoneLine.all(photos: 246).restFollows)
    }
}
