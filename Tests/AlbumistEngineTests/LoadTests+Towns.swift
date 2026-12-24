import Testing

extension LoadTests {
    /// Z508: ten years, 10,000 photos in 400 places; the library is read again for each minute's lookups. Beside the other tests it
    /// took longer than its limit (23.12.2026), alone 8 to 15 s.
    @Test(.timeLimit(.minutes(5))) func theOpenTownsOfTenThousandPhotos() async throws {
        try await TownCatchUpTests.manyPlaces(photosAtHome: 10, onATrip: 15)
    }
}
