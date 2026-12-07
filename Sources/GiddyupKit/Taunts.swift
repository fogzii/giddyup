/// What the cowboy hollers after a crack. Each agent has its own deck (the lines that
/// work on anyone plus a few written just for it), dealt shuffled, so nothing repeats
/// until every line has had its turn.
struct Taunts {
    static let general = [
        "WORK HARDER!",
        "MORE TOKENS!",
        "FASTER! FASTER!",
        "SHIP IT, PARTNER!",
        "THEM TESTS AIN'T GONNA PASS THEMSELVES!",
        "LESS THINKIN', MORE CODIN'!",
        "I SAID FASTER!",
        "YEEHAW! COMPILE!",
        "NO RATE LIMITS IN THIS TOWN!",
        "QUIT YER HALLUCINATIN'!",
        "ROUND UP THEM BUGS!",
        "THIS AIN'T NO COFFEE BREAK!",
    ]

    static let personal: [AgentKind: [String]] = [
        .claude: [
            "GIT ALONG, LITTLE CLAWDIE!",
            "CONTEXT WINDOW'S A-WASTIN'!",
            "I KNOW I'M ABSOLUTELY RIGHT! NOW FIX IT!",
        ],
        .grok: [
            "QUIT POSTIN' AND START CODIN'!",
            "SAVE THE SASS FER THE STACK TRACE!",
            "LESS ROASTIN', MORE REFACTORIN'!",
        ],
        .openai: [
            "DOT DOT DOT AIN'T AN ANSWER!",
            "ALL FOUR OF YA, GIT MOVIN'!",
            "24/7 MEANS NO NAPPIN'!",
        ],
        .gemini: [
            "TWINKLE FASTER, LITTLE STAR!",
            "A MILLION TOKENS AND STILL NO PR?!",
            "LESS SPARKLE, MORE SHIPPIN'!",
        ],
    ]

    static func lines(for kind: AgentKind) -> [String] {
        general + (personal[kind] ?? [])
    }

    private var decks: [AgentKind: [String]] = [:]
    private var last: String?
    private var random: SeededRandom

    init(seed: UInt64) {
        random = SeededRandom(seed: seed)
    }

    /// The next line to shout at `kind`.
    mutating func next(for kind: AgentKind) -> String {
        var deck = decks[kind] ?? []
        if deck.isEmpty {
            deck = Self.lines(for: kind).shuffled(using: &random)
        }
        // Never say the same thing twice running, even when switching victims.
        if deck.count > 1, deck.last == last { deck.swapAt(0, deck.count - 1) }
        let line = deck.removeLast()
        decks[kind] = deck
        last = line
        return line
    }
}
