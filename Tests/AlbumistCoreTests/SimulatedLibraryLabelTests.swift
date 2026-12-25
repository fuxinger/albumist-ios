import Testing
@testable import AlbumistCore

@Suite("The labels of real photos in the simulated library")
struct SimulatedLibraryLabelTests {
    @Test("Each set is of its motif by the learned rule, and of no other one it decides")
    func setsAreOfTheirMotif() {
        #expect(SimulatedLibrary.labelsOfMotifs.count == 11)
        for (motif, sets) in SimulatedLibrary.labelsOfMotifs {
            #expect(sets.count >= 2, "\(motif)")
            for labels in sets { #expect(AlbumRule.learned.motifs(of: labels.map { ($0.identifier, $0.confidence) }) == [motif], "\(motif)") }
        }
    }
}
