/// Private to the creator's session. A candidate owns both streams, so neither
/// a failed action nor a rejected request consumes randomness in the live game.
struct OnlineTable {
    private var engine: GameEngine
    private var deckRandom: SeededRandom
    private var decisions: SeededRandom
    private var counters: [PlayerID: LocalStatistics]
    private var events: [GameEvent]
    private var startingStrokes: [Int]
    let configuration: RoomConfiguration

    var state: MatchState { engine.state }
    var expectedActor: PlayerID? { engine.expectedActor }

    init(configuration: RoomConfiguration, seeds: SessionSeeds, deck: Deck? = nil) throws {
        guard configuration.isValid else { throw RoomError.configuration }
        self.configuration = configuration
        deckRandom = SeededRandom(seed: seeds.deck)
        decisions = SeededRandom(seed: seeds.decisions)
        let seats = (0..<configuration.total).map(PlayerID.init(rawValue:))
        let start = try GameEngine.start(
            players: seats, deck: deck ?? .shuffled(using: &deckRandom), houseRules: configuration.rules
        )
        engine = start.engine
        events = start.events
        counters = Dictionary(uniqueKeysWithValues: seats.prefix(configuration.humans).map { ($0, LocalStatistics()) })
        startingStrokes = engine.state.players.map(\.strokes)
        try record(previous: nil)
    }

    mutating func replace(_ player: PlayerID) {
        counters[player] = nil
    }

    mutating func play(_ action: GameAction, by player: PlayerID) throws {
        let before = state
        events = try engine.apply(action, by: player)
        try record(previous: before)
    }

    mutating func automate() throws {
        guard let player = expectedActor, counters[player] == nil else { throw RoomError.rejected }
        let view = try engine.view(for: player)
        let difficulty = configuration.total == configuration.humans ? BotDifficulty.medium : configuration.difficulty
        guard let action = difficulty.makeStrategy().chooseAction(from: view, using: &decisions) else {
            throw SessionError.invalidBotAction
        }
        try play(action, by: player)
    }

    mutating func deal() throws {
        let before = state
        guard before.phase.isActive, expectedActor == nil else { throw RoomError.rejected }
        let deck = Deck.shuffled(using: &deckRandom)
        if case .awaitingEightCardDeal = before.phase {
            events = try engine.startEightCardRule(deck: deck)
        } else {
            events = try engine.startNextRound(deck: deck)
        }
        startingStrokes = state.players.map(\.strokes)
        try record(previous: before)
    }

    private mutating func record(previous: MatchState?) throws {
        let current = state
        for player in counters.keys {
            try counters[player]?.record(events, state: current, human: player, previousState: previous)
        }
    }

    func update(for player: PlayerID, snapshot: Bool = false) throws -> TablePacket {
        guard let personal = counters[player] else { throw RoomError.rejected }
        let view = try engine.view(for: player)
        var changes: [Int] = []
        if case .finished = view.roundPhase, !view.isEightCardRule {
            changes = zip(state.players, startingStrokes).map { $0.strokes - $1 }
        }
        return TablePacket(
            projection: SeatProjection(view), events: snapshot ? [] : events.map(RoomEvent.init),
            changes: changes, statistics: state.phase.isActive ? nil : personal
        )
    }
}
