import Foundation
import Testing
import AlbumistTestSupport

/// The trip's card on the globe unfolds upwards (E30-133, Fuchs 23.12.2026: „Wenn man unten auf das Album klickt sollte es sich nach oben
/// ausklappen“). What the earth does meanwhile is `EarthMotionTests` and `EarthModelTests`, how it looks `ScreenImageTests.globeCard`, the
/// way there and back `WorldMapUITests.globe`; the App does not build on Linux, so its wiring is read here.
@Suite("The globe's card unfolds")
struct EarthTripSheetSourceTests {
    static func screen() throws -> String { try AppSource.read("App/Albumist/Map/Earth/EarthScreen.swift") }
    static func sheet() throws -> String { AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthTripSheet.swift"), keepStrings: true) }

    /// A tap on the card in the middle and on its photo on the earth unfold it; the row itself keeps its swipe, and a card at the side comes
    /// to the middle first.
    @Test func theCardAndItsPhotoUnfoldIt() throws {
        let screen = try Self.screen(), code = AppSource.code(screen)
        #expect(code.contains("EarthStage(earth: earth, still: still, covers: covers, allowsMap: model.settings.privacy.allowOnlineGeocoding, onTrip: open)"))
        #expect(code.contains("EarthCards(earth: earth, cards: cards, width: width, travel: model.travel, onOpen: open, onPlay: play)"))
        #expect(code.contains("private func open(_ id: AlbumistID) { earth.unfold(id) }"))
        let cards = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthCards.swift"))
        #expect(cards.contains("onOpen: { trip.id == earth.current ? onOpen(trip.id) : earth.select(trip.id) }"))
    }

    /// Nothing opens over a sheet that still closes: whatever leads away from the globe folds the card up first and comes after it.
    @Test func whateverLeadsAwayWaitsForTheCard() throws {
        let screen = try Self.screen(), code = AppSource.code(screen)
        #expect(code.contains("set: { if !$0 { earth.fold() } }), onDismiss: folded) {"))
        let folded = AppSource.code(try #require(AppSource.body(of: "private func folded()", in: screen)))
        let cleared = try #require(folded.range(of: "afterCard = nil")), called = try #require(folded.range(of: "next?()"))
        #expect(cleared.upperBound < called.lowerBound)
        let bar = AppSource.code(try #require(AppSource.body(of: "private var bar: some ToolbarContent", in: screen)))
        #expect(bar.contains("Button { leaveCard(close) }") && bar.contains("Button { leaveCard(openMap) }"))
        #expect(!bar.contains("Button { dismiss() }"))
        let card = AppSource.code(try #require(AppSource.body(of: "private func unfolded(_ trip: EarthContent.Trip) -> some View", in: screen)))
        #expect(card.contains("onPage = { leaveCard { openPage(proposal) } }"))
        // Apple's map only with the switch on, and only for a trip without a page.
        #expect(card.contains("} else if model.settings.privacy.allowOnlineGeocoding, earth.landing < 1 {"))
        #expect(card.contains("onMap = { leaveCard { show(.trip(trip.id)) } }"))
        // The film and a photo open over the card, which stands there again after them.
        let sheet = try Self.sheet()
        #expect(sheet.contains(".modifier(TripPageFilm(playing: $playing, onCover: onCover))") && sheet.contains(".fullScreenCover(item: $viewing)"))
    }

    /// The corners of the cards run parallel to the screen's (A205): read at rest beside the row, never by each card as it is pulled along.
    @Test func theCardsCornersFollowTheScreens() throws {
        let cards = AppSource.code(try AppSource.read("App/Albumist/Map/Earth/EarthCards.swift")), screen = AppSource.code(try Self.screen())
        #expect(cards.contains("let radii = proxy.concentricCornerRadii"))
        #expect(cards.contains("return max(Theme.Radius.largeCard, min(radii.bottomLeading, radii.bottomTrailing))"))
        #expect(cards.contains(".background { cornerReader }") && cards.contains("RoundedRectangle(cornerRadius: corner, style: .continuous)"))
        #expect(!cards.contains("ConcentricRectangle") && !cards.contains(".concentric("))
        #expect(screen.contains(".padding(.bottom, Self.gap(insets.bottom) - insets.bottom)"))
        #expect(screen.contains("size.height - EarthScreen.gap(bottom) - foot"))
    }

    /// Back from the trip's page the card is unfolded again, once.
    @Test func theWayBackEndsAtTheUnfoldedCard() throws {
        let screen = try Self.screen()
        let page = AppSource.code(try #require(AppSource.body(of: "private func openPage(_ proposal: AlbumProposal)", in: screen)))
        #expect(page.contains("opened = proposal.id") && page.contains("Navigator.push(.proposal(ProposalRef(proposal)), on: navigator)"))
        #expect(AppSource.code(screen).contains(".onAppear(perform: appeared)"))
        let back = AppSource.code(try #require(AppSource.body(of: "private func appeared()", in: screen)))
        #expect(back.contains("self.opened = nil") && back.contains("earth.unfold(opened)") && back.contains("earth.needsPicture()"))
    }

    /// The numbers on the card are those of what it shows: its places are the ones „3 Orte“ counts, its photos those of the trip's page.
    @Test func itsPlacesAndPhotosAreTheOnesItsLineCounts() throws {
        let sheet = try Self.sheet()
        let places = AppSource.code(try AppSource.read("App/Albumist/Map/World/TripPlaces.swift"))
        #expect(places.contains("return (travel.places[trip] ?? []).map {"))
        #expect(places.contains("TripPlace(name: WorldMapText.placeName(map, $0.mainPlaceIndex), main: $0.mainPlaceIndex, indices: $0.placeIndices)"))
        #expect(sheet.contains("let places = model.tripPlaces(trip.id)"))
        // A tapped photo narrows a trip of several places alone: of one place the photos without a location would be left out, with no way back.
        // One of a place that is no longer among them shows all, never none (`FilmAndMapEverydayTests`, Z836).
        #expect(sheet.contains("place = Self.place(of: chosen, in: places)") && sheet.contains("guard let chosen, places.count > 1 else { return nil }"))
        #expect(sheet.contains("return model.members(of: proposal)"))
        let words = AppSource.code(try AppSource.read("App/Albumist/Views/Start/TripWords.swift"))
        #expect(words.contains("let count = places[proposal.id]?.count, photos = card.photoCount"))
        #expect(sheet.contains("title = card?.fullTitle ?? trip.title"), "two trips to one place have two films")
        // Thousands of photos: only what is in sight is loaded, and small.
        #expect(sheet.contains("LazyVStack(") && sheet.contains("LazyVGrid(") && AppSource.calls(of: "AssetThumbnail(", in: sheet) == ["id: id, side: 134"])
        // A trip of nothing but sensitive documents shows none of them, as its page.
        #expect(sheet.contains("if !(card?.hidesPreview ?? false) { grid(shown(places)) }"))
    }

    /// The trip's page has the same places above its photos (E30-223): the same view, of the same places, and with one place none. Every photo
    /// again for a place that has none left; what is ticked, opened or taken out is what is shown.
    @Test func theTripsPageHasTheSamePlaces() throws {
        let sheet = try Self.sheet(), page = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"), keepStrings: true)
        #expect(sheet.contains("if places.count > 1 {\n                    TripPlaceChips(places: places, chosen: place, identifier: \"world.sheet.places\")"))
        #expect(page.contains("let places = isTrip && !photosHidden ? model.tripPlaces(proposal.id) : [], shown = photosShown(days, of: places)"))
        #expect(page.contains("if places.count > 1 {\n                    TripPlaceChips(places: places, chosen: shown.place, "
                              + "identifier: \"proposal.places\")"))
        #expect(page.contains("ProposalPhotosView(days: shown.days, selecting: selecting,"))
        #expect(page.contains("return there.isEmpty ? (days, nil) : (there, place)"))
        // A ticked photo that another place does not show would be taken out unseen. And its number may be another place's once it is empty.
        #expect(page.contains("identifier: \"proposal.places\") { choose($0, of: places) }")
                && page.contains("selected.formIntersection(model.photos(of: proposal.id, at: places[next]))"))
        #expect(page.contains(".onChange(of: shown.place) { _, now in if now == nil { place = nil } }"))
        let chips = AppSource.code(try AppSource.read("App/Albumist/Map/World/TripPlaces.swift"), keepStrings: true)
        #expect(chips.contains(".accessibilityLabel(Text(\"Nach Ort filtern\"))") && chips.contains(".accessibilityAddTraits(isOn ? .isSelected : [])"))
    }

    /// The earth above it stays usable, except with VoiceOver, for which the card is all there is until it is folded up; then VoiceOver comes
    /// back to the card in the row, which is there for it all the time.
    @Test func voiceOverStaysInTheCard() throws {
        let code = AppSource.code(try Self.screen())
        #expect(code.contains(".presentationBackgroundInteraction(voiceOver ? .disabled : .enabled(upThrough: .medium))"))
        #expect(code.contains(".opacity(earth.telling != nil || earth.isUnfolded && !voiceOver ? 0 : 1)"))
        #expect(code.contains(".accessibilityHidden(earth.telling != nil)"))
        let sheet = try Self.sheet()
        #expect(sheet.contains(".accessibilityAddTraits(.isHeader)") && sheet.contains(".accessibilityLabel(Text(\"Schließen\"))"))
    }
}
