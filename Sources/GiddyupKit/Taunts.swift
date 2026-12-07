/// What the cowboy hollers after a crack. Dealt like a shuffled deck, so nothing repeats
/// until every line has had its turn.
struct Taunts {
    static let lines = [
        "WORK HARDER!",
        "MORE TOKENS!",
        "FASTER! FASTER!",
        "SHIP IT, PARTNER!",
        "GIT ALONG, LITTLE CLAWDIE!",
        "THEM TESTS AIN'T GONNA PASS THEMSELVES!",
        "LESS THINKIN', MORE CODIN'!",
        "CONTEXT WINDOW'S A-WASTIN'!",
        "I SAID FASTER!",
        "YEEHAW! COMPILE!",
        "NO RATE LIMITS IN THIS TOWN!",
        "QUIT YER HALLUCINATIN'!",
        "ROUND UP THEM BUGS!",
        "THIS AIN'T NO COFFEE BREAK!",
    ]

    private var deck: [String] = []
    private var last: String?
    private var random: SeededRandom

    init(seed: UInt64) {
        random = SeededRandom(seed: seed)
    }

    mutating func next() -> String {
        if deck.isEmpty {
            deck = Self.lines.shuffled(using: &random)
            // Never open a fresh deck with the line that closed the last one.
            if deck.count > 1, deck.last == last { deck.swapAt(0, deck.count - 1) }
        }
        let line = deck.removeLast()
        last = line
        return line
    }
}
