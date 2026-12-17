import Testing

/// A148 B11 (Fable test plan): the reference values for the number „sortiert“, written from the rules alone by fresh
/// agents that do not build the app (E30-51, E30-79): the rules R1–R24 with their sources and open questions F1–F5 in
/// `sortly-review/a148-test/b11-sollwerte/REGEL.md` (project drive), `SortedCountReference` from them. Before the app is
/// compared with it (`LibraryRuleTests.referenceAgrees`), the reference holds its own table: every case's photos, the
/// ring, and R22 (counted, not counted, ignored, excluded and unmeasured add up to all photos).
struct SortedCountReferenceTests {
    @Test func everyCaseOfTheTableHolds() {
        #expect(ReferenceCases.all.count == 31)
        for testCase in ReferenceCases.all {
            #expect(Self.deviations(testCase).isEmpty, "\(Self.deviations(testCase))")
        }
    }

    /// An open question changes a photo's status, so the reference leaves it unmeasured instead of answering it.
    @Test func anOpenQuestionLeavesThePhotoUnmeasured() {
        let unmeasured = ReferenceCases.all.filter { $0.expected.values.contains(.unmeasured) }.map(\.name)
        #expect(!unmeasured.isEmpty)
        for name in unmeasured {
            let testCase = ReferenceCases.all.first { $0.name == name }
            #expect(testCase?.ring == nil, "\(name): a ring with unmeasured photos")
        }
    }

    static func deviations(_ testCase: ReferenceCase) -> [String] {
        let result = SortedCountReference.count(testCase.library)
        var lines: [String] = []
        for (id, want) in testCase.expected.sorted(by: { $0.key < $1.key }) where result.perPhoto[id] != want {
            lines.append("\(testCase.name): \(id) should be \(want.rawValue), is \(result.perPhoto[id]?.rawValue ?? "missing")")
        }
        for id in result.perPhoto.keys.sorted() where testCase.expected[id] == nil {
            lines.append("\(testCase.name): \(id) without a reference value")
        }
        if let ring = testCase.ring, ring.sorted != result.sorted || ring.counted != result.counted {
            lines.append("\(testCase.name): ring should be \(ring.sorted)/\(ring.counted), is \(result.sorted)/\(result.counted)")
        }
        let notCounted = result.perPhoto.values.filter { $0 == .notCounted }.count
        let total = result.counted + notCounted + result.ignored + result.excluded + result.unmeasured
        if total != testCase.library.photos.count { lines.append("\(testCase.name): R22 does not add up (\(total))") }
        return lines
    }
}
