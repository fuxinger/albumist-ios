/// Independent expected cases for the identity of trips, written from the rules alone by an agent that did not see the code.
///
/// R1 A trip keeps its id if the new and the remembered one share at least half of the photos of the smaller of the two.
///    Otherwise it gets a new id.
/// R2 Nothing changes if nothing changes: analysing the same trips again gives every trip the id it had one analysis before,
///    after any history of merging, splitting, vanishing and coming back.
/// R3 Two trips that become one get the id of the trip that shares more photos with it, and keep it (R2).
/// R4 If such a merged trip splits into the two former trips again, each gets its former id back, even if a few photos have
///    been added or deleted since.
/// R5 If a trip splits, the larger part keeps the id; the other part gets a new one that no other trip has.
/// R6 A trip that is not found for a while gets its id back when it returns, as long as its photos still exist.
/// R7 Two trips of one analysis never share an id. The test checks this for every analysis of every case.
///
/// The library of a case is every number of all its analyses. A number that is in no trip of an analysis is still a photo.
/// The line above each case names the rules that decide it. Where the rules leave a question open (a tie, for example),
/// the case states only what R2 and R7 say.
enum TripIdentityReference {
    struct Case: Sendable, CustomStringConvertible {
        let name: String
        /// One entry per analysis, in order: the trips found, by a label, with their photos.
        /// A label only names a trip inside this file. It says nothing about the id.
        let analyses: [[String: [Int]]]
        /// Pairs that have the same id: "0.a" = trip a of analysis 0.
        let same: [(String, String)]
        /// Pairs that have different ids.
        let different: [(String, String)]
        var description: String { name }
    }

    static let cases: [Case] = simple + merging + splitting + vanishing + chains
}

// MARK: - Nothing changes, photos come and go

private extension TripIdentityReference {
    static let simple: [Case] = [
        // Rules: R2
        Case(name: "nothing changes, whatever the order of the trips", analyses: [
            ["a": Array(1...40), "b": Array(41...100), "c": Array(151...157)],
            ["a": Array(1...40), "b": Array(41...100), "c": Array(151...157)],
            ["b": Array(1...40), "c": Array(41...100), "a": Array(151...157)],
            ["a": Array(1...40), "b": Array(41...100), "c": Array(151...157)]
        ], same: [
            ("0.a", "1.a"), ("0.b", "1.b"), ("0.c", "1.c"),
            ("1.a", "2.b"), ("1.b", "2.c"), ("1.c", "2.a"),
            ("2.b", "3.a"), ("2.c", "3.b"), ("2.a", "3.c")
        ], different: [("1.a", "2.a"), ("1.b", "2.b"), ("1.c", "2.c")]),
        // Rules: R1
        Case(name: "photos at the edges come and go, then the trip shrinks to a tenth and grows back", analyses: [
            ["a": Array(11...110), "b": Array(201...230)],
            ["a": Array(11...113), "b": Array(201...230)],
            ["a": Array(8...113), "b": Array(203...230)],
            ["a": Array(14...107), "b": Array(203...234)],
            ["a": Array(14...60), "b": Array(203...234)],
            ["a": Array(51...60), "b": Array(203...234)],
            ["a": Array(11...110), "b": Array(201...230)]
        ], same: [
            ("0.a", "1.a"), ("1.a", "2.a"), ("2.a", "3.a"), ("3.a", "4.a"), ("4.a", "5.a"), ("5.a", "6.a"),
            ("0.b", "1.b"), ("1.b", "2.b"), ("2.b", "3.b"), ("3.b", "4.b"), ("4.b", "5.b"), ("5.b", "6.b")
        ], different: [("0.a", "6.b"), ("0.b", "6.a")]),
        // Rules: R1, R2. Shared of the smaller: 20 of 40, 10 of 20, 4 of 7, 1 of 2.
        Case(name: "exactly half of the smaller one is enough", analyses: [
            ["a": Array(1...40), "b": Array(101...200), "c": Array(301...307), "d": Array(401...402)],
            ["a": Array(21...60), "b": Array(191...210), "c": Array(304...310), "d": Array(402...403)],
            ["a": Array(21...60), "b": Array(191...210), "c": Array(304...310), "d": Array(402...403)]
        ], same: [
            ("0.a", "1.a"), ("0.b", "1.b"), ("0.c", "1.c"), ("0.d", "1.d"),
            ("1.a", "2.a"), ("1.b", "2.b"), ("1.c", "2.c"), ("1.d", "2.d")
        ], different: []),
        // Rules: R1, R2. Shared of the smaller: 19 of 40, 9 of 20, 3 of 7, 1 of 3.
        Case(name: "just under half of the smaller one is not enough", analyses: [
            ["a": Array(1...40), "b": Array(101...200), "c": Array(301...307), "d": Array(401...403)],
            ["a": Array(22...61), "b": Array(192...211), "c": Array(305...311), "d": Array(403...405)],
            ["a": Array(22...61), "b": Array(192...211), "c": Array(305...311), "d": Array(403...405)]
        ], same: [("1.a", "2.a"), ("1.b", "2.b"), ("1.c", "2.c"), ("1.d", "2.d")], different: [("0.a", "1.a"), ("0.b", "1.b"), ("0.c", "1.c"), ("0.d", "1.d")]),
        // Rules: R1, R2. Every step shares 30 of 40; at the end nothing of the first analysis is left in the trip.
        Case(name: "a trip moves on step by step, then a trip is found at its first place", analyses: [
            ["a": Array(1...40)],
            ["a": Array(11...50)],
            ["a": Array(21...60)],
            ["a": Array(31...70)],
            ["a": Array(41...80)],
            ["a": Array(41...80), "first": Array(1...40)],
            ["a": Array(41...80), "first": Array(1...40)]
        ], same: [
            ("0.a", "1.a"), ("1.a", "2.a"), ("2.a", "3.a"), ("3.a", "4.a"), ("4.a", "5.a"), ("5.a", "6.a"),
            ("5.first", "6.first")
        ], different: [("4.a", "5.first"), ("0.a", "6.first")]),
        // Rules: R1, R2. After the first step "a" also holds 30 of the 50 photos of "b", but only one trip can be "b".
        Case(name: "the border between two neighbours moves far and comes back", analyses: [
            ["a": Array(1...50), "b": Array(51...100)],
            ["a": Array(1...80), "b": Array(81...100)],
            ["a": Array(1...80), "b": Array(81...100)],
            ["a": Array(1...70), "b": Array(71...100)],
            ["a": Array(1...60), "b": Array(61...100)],
            ["a": Array(1...50), "b": Array(51...100)]
        ], same: [
            ("0.a", "1.a"), ("1.a", "2.a"), ("2.a", "3.a"), ("3.a", "4.a"), ("4.a", "5.a"),
            ("0.b", "1.b"), ("1.b", "2.b"), ("2.b", "3.b"), ("3.b", "4.b"), ("4.b", "5.b")
        ], different: [("0.a", "5.b"), ("0.b", "5.a")])
    ]
}

// MARK: - Two or more trips become one

private extension TripIdentityReference {
    static let merging: [Case] = [
        // Rules: R2, R3, R4, R6
        Case(name: "a merged trip is stable, vanishes, returns and splits again", analyses: [
            ["a": Array(1...40), "b": Array(41...100)],
            ["m": Array(1...100)],
            ["m": Array(1...100)],
            ["m": Array(1...100)],
            [:],
            ["m": Array(1...100)],
            ["a": Array(1...40), "b": Array(41...100)]
        ], same: [
            ("0.b", "1.m"), ("1.m", "2.m"), ("2.m", "3.m"), ("3.m", "5.m"),
            ("0.a", "6.a"), ("0.b", "6.b")
        ], different: [("0.a", "1.m"), ("0.a", "3.m"), ("0.a", "5.m")]),
        // Rules: R2, R3, R4
        Case(name: "almost equal trips merge, stay one for four analyses and split again", analyses: [
            ["a": Array(1...40), "b": Array(41...85)],
            ["m": Array(1...85)],
            ["m": Array(1...85)],
            ["m": Array(1...85)],
            ["m": Array(1...85)],
            ["a": Array(1...40), "b": Array(41...85)],
            ["a": Array(1...40), "b": Array(41...85)]
        ], same: [
            ("0.b", "1.m"), ("1.m", "2.m"), ("2.m", "3.m"), ("3.m", "4.m"),
            ("0.a", "5.a"), ("0.b", "5.b"), ("5.a", "6.a"), ("5.b", "6.b")
        ], different: [("0.a", "1.m"), ("0.a", "2.m"), ("0.a", "3.m"), ("0.a", "4.m")]),
        // Rules: R2, R4. A tie: which of the two ids the merged trip gets is open.
        Case(name: "equal trips merge, the merged trip is stable, the split restores both", analyses: [
            ["a": Array(1...40), "b": Array(41...80)],
            ["m": Array(1...80)],
            ["m": Array(1...80)],
            ["m": Array(1...80)],
            ["a": Array(1...40), "b": Array(41...80)],
            ["a": Array(1...40), "b": Array(41...80)]
        ], same: [
            ("1.m", "2.m"), ("2.m", "3.m"),
            ("0.a", "4.a"), ("0.b", "4.b"), ("4.a", "5.a"), ("4.b", "5.b")
        ], different: []),
        // Rules: R1, R2. The two sevens share 3 of 7 photos. Which id the larger trip gets is open.
        Case(name: "two remembered sevens that overlap end up in one larger trip", analyses: [
            ["a": Array(1...7)],
            ["b": Array(5...11)],
            ["m": Array(1...20)],
            ["m": Array(1...20)],
            ["m": Array(1...20)],
            ["m": Array(1...20)]
        ], same: [("2.m", "3.m"), ("3.m", "4.m"), ("4.m", "5.m")], different: [("0.a", "1.b")]),
        // Rules: R1, R2, R3, R4
        Case(name: "merge, a few photos are added to both, split", analyses: [
            ["a": Array(1...40), "b": Array(41...85)],
            ["m": Array(1...85)],
            ["m": Array(1...85) + Array(101...106)],
            ["a": Array(1...40) + Array(101...103), "b": Array(41...85) + Array(104...106)],
            ["a": Array(1...40) + Array(101...103), "b": Array(41...85) + Array(104...106)]
        ], same: [
            ("0.b", "1.m"), ("1.m", "2.m"),
            ("0.a", "3.a"), ("0.b", "3.b"), ("3.a", "4.a"), ("3.b", "4.b")
        ], different: [("0.a", "1.m"), ("0.a", "2.m")]),
        // Rules: R1, R2, R3, R4
        Case(name: "merge, a few photos of both are deleted, split", analyses: [
            ["a": Array(1...40), "b": Array(41...85)],
            ["m": Array(1...85)],
            ["m": Array(4...80)],
            ["a": Array(4...40), "b": Array(41...80)],
            ["a": Array(4...40), "b": Array(41...80)]
        ], same: [
            ("0.b", "1.m"), ("1.m", "2.m"),
            ("0.a", "3.a"), ("0.b", "3.b"), ("3.a", "4.a"), ("3.b", "4.b")
        ], different: [("0.a", "1.m"), ("0.a", "2.m")]),
        // Rules: R1, R2, R3, R4. The smaller former trip has 46 photos at the split, the larger one 45.
        // R4 names exactly this situation, so it goes before "the larger part keeps the id" (R5).
        Case(name: "merge, the smaller one grows past the larger one, split", analyses: [
            ["a": Array(1...40), "b": Array(41...85)],
            ["m": Array(1...85)],
            ["m": Array(1...85) + Array(101...106)],
            ["a": Array(1...40) + Array(101...106), "b": Array(41...85)],
            ["a": Array(1...40) + Array(101...106), "b": Array(41...85)]
        ], same: [
            ("0.b", "1.m"), ("1.m", "2.m"),
            ("0.a", "3.a"), ("0.b", "3.b"), ("3.a", "4.a"), ("3.b", "4.b")
        ], different: [("0.a", "2.m"), ("2.m", "3.a")]),
        // Rules: R2, R3, R4, R6
        Case(name: "three trips become one and three again", analyses: [
            ["a": Array(1...30), "b": Array(31...80), "c": Array(81...120)],
            ["m": Array(1...120)],
            ["m": Array(1...120)],
            ["a": Array(1...30), "b": Array(31...80), "c": Array(81...120)],
            ["a": Array(1...30), "b": Array(31...80), "c": Array(81...120)]
        ], same: [
            ("0.b", "1.m"), ("1.m", "2.m"),
            ("0.a", "3.a"), ("0.b", "3.b"), ("0.c", "3.c"),
            ("3.a", "4.a"), ("3.b", "4.b"), ("3.c", "4.c")
        ], different: [("0.a", "1.m"), ("0.c", "1.m"), ("0.a", "2.m"), ("0.c", "2.m")]),
        // Rules: R1, R2, R3, R4. 40 + 45 = 85 photos keep the id of "b", 85 + 100 = 185 photos that of "c".
        Case(name: "three trips merge step by step and split step by step", analyses: [
            ["a": Array(1...40), "b": Array(41...85), "c": Array(86...185)],
            ["ab": Array(1...85), "c": Array(86...185)],
            ["abc": Array(1...185)],
            ["abc": Array(1...185)],
            ["ab": Array(1...85), "c": Array(86...185)],
            ["a": Array(1...40), "b": Array(41...85), "c": Array(86...185)],
            ["a": Array(1...40), "b": Array(41...85), "c": Array(86...185)]
        ], same: [
            ("0.b", "1.ab"), ("0.c", "1.c"), ("1.c", "2.abc"), ("2.abc", "3.abc"),
            ("1.ab", "4.ab"), ("1.c", "4.c"),
            ("0.a", "5.a"), ("0.b", "5.b"), ("0.c", "5.c"),
            ("5.a", "6.a"), ("5.b", "6.b"), ("5.c", "6.c")
        ], different: [("0.a", "1.ab"), ("0.b", "2.abc"), ("0.a", "3.abc"), ("0.a", "4.ab")])
    ]
}

// MARK: - One trip becomes two

private extension TripIdentityReference {
    static let splitting: [Case] = [
        // Rules: R1, R2, R5, R6. "v" is not found while the trip splits; its id is not free.
        Case(name: "the smaller part of a split gets an id that no trip has or had", analyses: [
            ["t": Array(1...100), "v": Array(151...180)],
            ["a": Array(1...60), "b": Array(61...100)],
            ["a": Array(1...60), "b": Array(61...100)],
            ["a": Array(1...60), "b": Array(61...100), "v": Array(151...180)],
            ["a": Array(1...60), "b": Array(61...100), "v": Array(151...180)]
        ], same: [
            ("0.t", "1.a"), ("1.a", "2.a"), ("2.a", "3.a"), ("3.a", "4.a"),
            ("1.b", "2.b"), ("2.b", "3.b"), ("3.b", "4.b"),
            ("0.v", "3.v"), ("3.v", "4.v")
        ], different: [("0.t", "1.b"), ("0.v", "1.b"), ("0.v", "1.a"), ("0.t", "4.b")]),
        // Rules: R2, R3, R4, R5
        Case(name: "a trip splits into almost equal parts and grows together, three times", analyses: [
            ["t": Array(1...85)],
            ["a": Array(1...40), "b": Array(41...85)],
            ["a": Array(1...40), "b": Array(41...85)],
            ["a": Array(1...40), "b": Array(41...85)],
            ["t": Array(1...85)],
            ["t": Array(1...85)],
            ["a": Array(1...40), "b": Array(41...85)],
            ["t": Array(1...85)],
            ["a": Array(1...40), "b": Array(41...85)],
            ["a": Array(1...40), "b": Array(41...85)]
        ], same: [
            ("0.t", "1.b"), ("1.b", "2.b"), ("2.b", "3.b"), ("3.b", "4.t"), ("4.t", "5.t"),
            ("5.t", "6.b"), ("6.b", "7.t"), ("7.t", "8.b"), ("8.b", "9.b"),
            ("1.a", "2.a"), ("2.a", "3.a"), ("3.a", "6.a"), ("6.a", "8.a"), ("8.a", "9.a")
        ], different: [("0.t", "1.a"), ("3.a", "4.t"), ("3.a", "5.t"), ("6.a", "7.t")]),
        // Rules: R2, R3, R4, R5, R6
        Case(name: "a small trip in the time span of a large one is split off, vanishes, returns and is absorbed", analyses: [
            ["large": Array(1...100)],
            ["large": Array(1...40) + Array(46...100), "small": Array(41...45)],
            ["large": Array(1...40) + Array(46...100), "small": Array(41...45)],
            ["large": Array(1...40) + Array(46...100)],
            ["large": Array(1...40) + Array(46...100), "small": Array(41...45)],
            ["large": Array(1...100)],
            ["large": Array(1...100)],
            ["large": Array(1...40) + Array(46...100), "small": Array(41...45)],
            ["large": Array(1...40) + Array(46...100), "small": Array(41...45)]
        ], same: [
            ("0.large", "1.large"), ("1.large", "2.large"), ("2.large", "3.large"), ("3.large", "4.large"),
            ("4.large", "5.large"), ("5.large", "6.large"), ("6.large", "7.large"), ("7.large", "8.large"),
            ("1.small", "2.small"), ("2.small", "4.small"), ("4.small", "7.small"), ("7.small", "8.small")
        ], different: [("0.large", "1.small"), ("3.large", "1.small"), ("5.large", "4.small"), ("6.large", "7.small")])
    ]
}

// MARK: - Trips vanish and come back

private extension TripIdentityReference {
    static let vanishing: [Case] = [
        // Rules: R1, R2, R6. "a" returns with 38 of its 40 photos and two new ones; one analysis finds no trip at all.
        Case(name: "a trip is not found for a while and comes back, then all of them", analyses: [
            ["a": Array(1...40), "b": Array(101...150)],
            ["b": Array(101...150)],
            ["b": Array(101...150)],
            ["a": Array(3...42), "b": Array(101...150)],
            [:],
            ["a": Array(3...42), "b": Array(101...150)],
            ["a": Array(3...42), "b": Array(101...150)]
        ], same: [
            ("0.b", "1.b"), ("1.b", "2.b"), ("2.b", "3.b"), ("3.b", "5.b"), ("5.b", "6.b"),
            ("0.a", "3.a"), ("3.a", "5.a"), ("5.a", "6.a")
        ], different: [("0.a", "1.b"), ("0.a", "2.b")]),
        // Rules: R1, R2, R3, R6. "b" holds 30 of the 40 photos of "a" for a while, but 60 of its own.
        Case(name: "a trip comes back although its neighbour held most of its photos", analyses: [
            ["a": Array(1...40), "b": Array(41...100)],
            ["b": Array(11...100)],
            ["b": Array(11...100)],
            ["a": Array(1...40), "b": Array(41...100)],
            ["a": Array(1...40), "b": Array(41...100)]
        ], same: [
            ("0.b", "1.b"), ("1.b", "2.b"), ("2.b", "3.b"), ("3.b", "4.b"),
            ("0.a", "3.a"), ("3.a", "4.a")
        ], different: [("0.a", "1.b"), ("0.a", "2.b")]),
        // Rules: R1, R2, R6. "c" shares 10 of its 30 photos with "a", so it is a new trip, and it keeps those photos.
        Case(name: "a trip comes back without the photos that a new trip has taken", analyses: [
            ["a": Array(1...40)],
            ["c": Array(31...60)],
            ["c": Array(31...60)],
            ["a": Array(1...30), "c": Array(31...60)],
            ["a": Array(1...30), "c": Array(31...60)]
        ], same: [("1.c", "2.c"), ("2.c", "3.c"), ("3.c", "4.c"), ("0.a", "3.a"), ("3.a", "4.a")], different: [("0.a", "1.c"), ("0.a", "2.c"), ("1.c", "3.a")]),
        // Rules: R1, R2, R6. The two share 19 of 40 photos and are never found together.
        Case(name: "two trips that overlap by just under half take turns", analyses: [
            ["a": Array(1...40)],
            ["x": Array(22...61)],
            ["a": Array(1...40)],
            ["x": Array(22...61)],
            ["x": Array(22...61)],
            ["a": Array(1...40)]
        ], same: [("0.a", "2.a"), ("2.a", "5.a"), ("1.x", "3.x"), ("3.x", "4.x")], different: [("0.a", "1.x"), ("1.x", "2.a"), ("2.a", "3.x"), ("4.x", "5.a")]),
        // Rules: R1, R2, R3, R6. For "p" and "q" only the larger one is found after the merge: it keeps the id, "p" returns.
        // For "a" and "b" only the smaller one is found: whether it is the merged trip or "a" is open, so only R2 is stated.
        Case(name: "after a merge only one of the two trips is found", analyses: [
            ["a": Array(1...40), "b": Array(41...85), "p": Array(201...240), "q": Array(241...285)],
            ["m": Array(1...85), "n": Array(201...285)],
            ["a": Array(1...40), "q": Array(241...285)],
            ["a": Array(1...40), "q": Array(241...285)],
            ["a": Array(1...40), "p": Array(201...240), "q": Array(241...285)],
            ["a": Array(1...40), "p": Array(201...240), "q": Array(241...285)]
        ], same: [
            ("0.b", "1.m"), ("2.a", "3.a"), ("3.a", "4.a"), ("4.a", "5.a"),
            ("0.q", "1.n"), ("1.n", "2.q"), ("2.q", "3.q"), ("3.q", "4.q"), ("4.q", "5.q"),
            ("0.p", "4.p"), ("4.p", "5.p")
        ], different: [("0.a", "1.m"), ("0.p", "1.n"), ("0.p", "2.q")])
    ]
}

// MARK: - Long histories

private extension TripIdentityReference {
    static let chains: [Case] = [
        // Rules: R1, R2, R3, R4, R6. First "b" is larger (45 to 40), later "a" (48 to 45): the second merge gets the id of "a".
        Case(name: "merge, split, the other one becomes the larger, merge, split, vanish, return", analyses: [
            ["a": Array(1...40), "b": Array(41...85)],
            ["m": Array(1...85)],
            ["a": Array(1...40), "b": Array(41...85)],
            ["a": Array(1...40) + Array(101...108), "b": Array(41...85)],
            ["m": Array(1...85) + Array(101...108)],
            ["m": Array(1...85) + Array(101...108)],
            ["a": Array(1...40) + Array(101...108), "b": Array(41...85)],
            ["b": Array(41...85)],
            ["a": Array(1...40) + Array(101...108), "b": Array(41...85)]
        ], same: [
            ("0.b", "1.m"), ("0.a", "2.a"), ("0.b", "2.b"), ("2.a", "3.a"), ("2.b", "3.b"),
            ("3.a", "4.m"), ("4.m", "5.m"), ("3.a", "6.a"), ("3.b", "6.b"),
            ("6.b", "7.b"), ("6.a", "8.a"), ("7.b", "8.b")
        ], different: [("0.a", "1.m"), ("3.b", "4.m"), ("3.b", "5.m"), ("1.m", "4.m")]),
        // Rules: R2. Three trips become two across the middle one, a trip splits into halves: who gets which id is open.
        Case(name: "after regrouping and a split into halves everything is stable", analyses: [
            ["a": Array(1...40), "b": Array(41...80), "c": Array(81...120), "t": Array(201...280)],
            ["x": Array(1...60), "y": Array(61...120), "p": Array(201...240), "q": Array(241...280)],
            ["x": Array(1...60), "y": Array(61...120), "p": Array(201...240), "q": Array(241...280)],
            ["x": Array(1...60), "y": Array(61...120), "p": Array(201...240), "q": Array(241...280)],
            ["x": Array(1...60), "y": Array(61...120), "p": Array(201...240), "q": Array(241...280)]
        ], same: [
            ("1.x", "2.x"), ("2.x", "3.x"), ("3.x", "4.x"), ("1.y", "2.y"), ("2.y", "3.y"), ("3.y", "4.y"),
            ("1.p", "2.p"), ("2.p", "3.p"), ("3.p", "4.p"), ("1.q", "2.q"), ("2.q", "3.q"), ("3.q", "4.q")
        ], different: []),
        // Rules: R2, R3, R4
        Case(name: "six neighbours: two pairs merge one after the other and split, the others do not notice", analyses: [
            ["a": Array(1...20), "b": Array(21...45), "c": Array(46...65), "d": Array(66...95), "e": Array(96...105), "f": Array(106...140)],
            ["a": Array(1...20), "bc": Array(21...65), "d": Array(66...95), "e": Array(96...105), "f": Array(106...140)],
            ["a": Array(1...20), "bc": Array(21...65), "d": Array(66...95), "ef": Array(96...140)],
            ["a": Array(1...20), "bc": Array(21...65), "d": Array(66...95), "ef": Array(96...140)],
            ["a": Array(1...20), "b": Array(21...45), "c": Array(46...65), "d": Array(66...95), "e": Array(96...105), "f": Array(106...140)],
            ["a": Array(1...20), "b": Array(21...45), "c": Array(46...65), "d": Array(66...95), "e": Array(96...105), "f": Array(106...140)]
        ], same: [
            ("0.a", "1.a"), ("1.a", "2.a"), ("2.a", "3.a"), ("3.a", "4.a"), ("4.a", "5.a"),
            ("0.d", "1.d"), ("1.d", "2.d"), ("2.d", "3.d"), ("3.d", "4.d"), ("4.d", "5.d"),
            ("0.b", "1.bc"), ("1.bc", "2.bc"), ("2.bc", "3.bc"), ("0.b", "4.b"), ("4.b", "5.b"),
            ("0.e", "1.e"), ("0.f", "1.f"), ("1.f", "2.ef"), ("2.ef", "3.ef"), ("0.f", "4.f"), ("4.f", "5.f"),
            ("0.c", "4.c"), ("4.c", "5.c"), ("0.e", "4.e"), ("4.e", "5.e")
        ], different: [("0.c", "1.bc"), ("0.c", "3.bc"), ("0.e", "2.ef"), ("0.e", "3.ef")])
    ]
}
