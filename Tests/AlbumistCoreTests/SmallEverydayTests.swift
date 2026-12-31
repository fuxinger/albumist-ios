import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Small everyday faults from the code check of 31.12.2026 (BEFUNDE Z836), each red before its fix.
@Suite("Small everyday faults (Z836)")
struct SmallEverydayTests {
    /// A photo a run put elsewhere while it was chosen is not ignored with the others.
    @Test func aChosenPhotoThatLeftTheListIsNotTakenAlong() throws {
        let area = ["a", "b", "c"].map { LibraryBuckets.Item(id: AssetID($0), date: nil) }
        #expect(LibraryBuckets.stillThere(["a", "c", "gone"], in: area) == ["a", "c"])
        #expect(LibraryBuckets.stillThere(["gone"], in: []).isEmpty)
        let view = AppSource.code(try AppSource.read("App/Albumist/Views/LibraryView.swift"))
        let made = try #require(AppSource.body(of: "private func makeDays(", in: view))
        #expect(made.contains("if !selection.isEmpty { selection = LibraryBuckets.stillThere(selection, in: members) }"))
    }

    /// „Hinzufügen“ for a second time, after the first was stored and only the suggestions could not be made anew.
    @Test func aFormerHomeIsThereOnce() {
        let place = HomePlace(center: GeoCoordinate(latitude: 53.55, longitude: 10), components: nil)
        let until = Date(timeIntervalSinceReferenceDate: 700_000_000)
        let once = HomeSettings().addingFormer(FormerHome(place: place, until: until), date: until)
        let twice = once.addingFormer(FormerHome(place: place, until: until), date: until)
        #expect(twice.former == once.former && once.former.count == 1)
        // The same town until another day, and another town, are homes of their own.
        #expect(twice.addingFormer(FormerHome(place: place, until: until + 86_400), date: until).former.count == 2)
        let other = HomePlace(center: GeoCoordinate(latitude: 48.1, longitude: 11.5), components: nil)
        #expect(twice.addingFormer(FormerHome(place: other, until: until), date: until).former.count == 2)
    }

    /// An analysis that begins while the day is being chosen: the sheet with place and day stays, its button waits.
    @Test func theHomeSheetStaysWhileNothingCanBeStored() throws {
        let view = AppSource.code(try AppSource.read("App/Albumist/Views/HomeSettingsView.swift"))
        let sheet = try #require(AppSource.body(of: "struct HomeSinceSheet: View", in: view))
        #expect(sheet.contains(".disabled(!model.canChangeHome)"))
        let picker = try #require(AppSource.body(of: "struct HomePlacePicker: View", in: view))
        let confirm = try #require(picker.range(of: "guard model.canChangeHome else { return }"))
        let closes = try #require(picker.range(of: "askingSince = nil", range: confirm.upperBound..<picker.endIndex))
        #expect(picker[confirm.upperBound..<closes.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    /// Years at home after the last trip: each photo copied all of them so far, as those of one long trip once did
    /// (`TripDecidedRulesTests.aLifeOnTheRoadTakesTimeInStepWithItsPhotos`, also for the clock).
    @Test func yearsAtHomeTakeTimeInStepWithTheirPhotos() {
        func seconds(perDay: Int) -> Double {
            var lib = LibraryBuilder()
            _ = lib.daily(from: "2015-01-01", to: "2015-01-05", at: Fixture.Places.rome, perDay: 5)
            let start = Fixture.date("2015-01-07 09:00")
            for photo in 0..<500 * perDay {
                _ = lib.photo(at: start.addingTimeInterval(Double(photo / perDay) * 86_400 + Double(photo % perDay) * 300), Fixture.Places.munichHome)
            }
            let begin = TripDecidedRulesTests.threadSeconds(), trips = TripDetector(calendar: Fixture.calendar).detect(in: lib.assets)
            let seconds = TripDecidedRulesTests.threadSeconds() - begin
            #expect(trips.count == 1)
            return seconds
        }
        // Four times the photos took 7.6 times as long (0.17 s and 1.27 s).
        let short = seconds(perDay: 20), long = seconds(perDay: 80)
        print("YEARS_AT_HOME \(short) s for 10,000 photos, \(long) s for 40,000")
        #expect(long < short * 6, "\(short) s for 10,000 photos, \(long) s for 40,000")
    }
}
