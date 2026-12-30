import Foundation
import Testing
import AlbumistTestSupport

/// BEFUNDE Z598 and Z621: every page takes its numbers from the one count, and what opens a page from outside opens it. The App does not
/// build on Linux, so these read its code; the count itself is tested in `TravelCountOneSourceTests`.
@Suite("One count on every page (Z598)")
struct OneCountSourceTests {
    static func body(_ path: [String], in file: String) throws -> String {
        try #require(AppSource.body(of: path, in: AppSource.code(try AppSource.read("App/Albumist/" + file), keepStrings: true)), "\(path) is not there")
    }

    static func code(_ file: String) throws -> String { AppSource.code(try AppSource.read("App/Albumist/" + file), keepStrings: true) }

    /// The map's header says the trips the passport says, also one near the home it does not draw.
    @Test func theMapSaysTheCount() throws {
        let sheet = try Self.code("Map/World/WorldMapSheet.swift")
        #expect(sheet.contains("data.count?.trips.count"))
        #expect(sheet.contains("\\(tripCount) Reisen"))
        // A country's trips are those its pin counts.
        #expect(try Self.code("Map/World/WorldMapData.swift").contains("summary?.trips(inCountry: key)"))
    }

    /// Photos taken out of a trip and put back: the count is made again at once (E30-168: a country whose last photo went is gone), and the
    /// maps made with the one before are made anew when it is there.
    @Test func takingPhotosOutCountsAgain() throws {
        for change in ["func removeFromProposal(", "func putBack("] {
            let body = try Self.body([change], in: "Model/AppModel.swift")
            let made = try #require(body.range(of: "choicesMade += 1"), "\(change)")
            #expect(body[made.upperBound...].contains("Task { await refreshDerived() }"), "\(change)")
        }
        let refresh = try Self.body(["func refreshDerived("], in: "Model/AppModel.swift")
        #expect(refresh.contains("countedWithout = derived.removed"))
        #expect(try Self.code("Model/AppModel+Start.swift").contains("countedWithout: countedWithout"))
        let map = try Self.code("Map/World/WorldMapData.swift")
        #expect(map.contains("(model.homes, model.removedFromProposals, model.countedWithout, model.countedAnswers)"))
        #expect(map.contains("if madeWith == MadeWith(model)"))
    }

    /// The card of an update says the count, not the open suggestions.
    @Test func theCardOfAnUpdateSaysTheCount() throws {
        #expect(try Self.code("Views/AnalysisProgressCard.swift").contains("AlreadyDone.counts(model.travelCount, step:"))
    }

    /// The time of a trip is the one its days say, whatever zone the iPhone is in; from its first to its last, also in the passport (Z793).
    @Test func thePassportsMonthIsThatOfTheTripsDays() throws {
        let trips = try Self.code("Views/Passport/PassportTrips.swift")
        #expect(trips.contains("TripTime.words(from: trip.firstDay, to: trip.lastDay, title: place)"))
        #expect(try Self.code("Map/World/WorldMapData.swift").contains("TripTime.words(of: geometry, short: short)"))
        #expect(!trips.contains("trip.start.formatted(.dateTime.month"))
    }

    /// The reminders and Siri say the days and count the photos of the same trip: without those taken out of it (B5).
    @Test func remindersAndSiriLeaveOutWhatWasTakenOut() throws {
        for path in ["App/Albumist/Model/AppModel+Reminders.swift", "App/Albumist/App/TripEntity.swift"] {
            let code = AppSource.code(try AppSource.read(path)).replacingOccurrences(of: "whole = factsByID.tripDays", with: "")
            #expect(!code.contains("factsByID.tripDays") && !code.contains("trip.assetIDs"), "\(path)")
            #expect(code.contains("days(of: trip)") && code.contains("photos(of: trip)"), "\(path)")
        }
    }

    /// Siri knows a trip set aside, so asking for it opens it.
    @Test func aTripSetAsideOpens() throws {
        #expect(try Self.code("Views/RootView.swift").contains("?? model.tripsWithThoseSetAside.first(where: { $0.id == id })"))
        #expect(try Self.code("App/TripEntity.swift").contains("model.tripsWithThoseSetAside.compactMap"))
    }

    /// A tap on a reminder closes no purchase in progress: Apple's sheet and the thanks after it belong together.
    @Test func aPurchaseInProgressIsNotClosed() throws {
        let gate = try Self.body(["struct ArrivalGate"], in: "Views/ArrivalGate.swift")
        #expect(gate.contains("covers.open.step(makingAlbums: model.execution.isRunning, buying: purchases.isPurchasing)"))
        #expect(try Self.code("App/AlbumistApp.swift").contains(".environment(purchases)"))
    }
}

/// BEFUNDE Z632: Photos says when it cannot be reached; a fetch does not.
@Suite("Photos out of reach (Z632)")
struct PhotosOutOfReachSourceTests {
    @Test(arguments: [("static func readAssets(", "fetchAssets"), ("func currentInventory(", "currentInventory"), ("func availableAssets(", "availableAssets")])
    func anAnswerFromThenNeverCounts(_ read: (declaration: String, name: String)) throws {
        let body = try OneCountSourceTests.body([read.declaration], in: "Platform/PhotoKitLibrary.swift")
        let lines = body.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let asked = try #require(lines.firstIndex { $0.contains("requireAvailable(\"\(read.name)\")") })
        // After the read: an answer given while Photos was out of reach is not used.
        #expect(lines[(asked + 1)...].first?.hasPrefix("return ") == true)
        let fetch = try #require(lines.firstIndex { $0.contains(".fetchAssets(") || $0.contains("collector.walk(") })
        #expect(fetch < asked)
        #expect(try OneCountSourceTests.body(["static func requireAvailable("], in: "Platform/PhotoKitLibrary.swift").contains("unavailabilityReason"))
    }
}
