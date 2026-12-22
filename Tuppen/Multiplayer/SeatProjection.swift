/// Only these fields go on the wire. An engine change cannot silently add a
/// private field to the multiplayer representation.
struct SeatProjection: Codable, Equatable, Sendable {
    struct Seat: Codable, Equatable, Sendable {
        let id: PlayerID
        let strokes: Int
        let status: PlayerStatus
        let isParticipating: Bool
        let remainingCardCount: Int

        var value: PublicPlayerState {
            PublicPlayerState(id: id, strokes: strokes, status: status, isParticipating: isParticipating,
                              remainingCardCount: remainingCardCount)
        }
    }

    let player: PlayerID
    let hand: [Card]
    let players: [Seat]
    let matchPhase: MatchPhase
    let roundNumber: Int
    let dealer: PlayerID
    let stake: Int
    let roundPhase: RoundPhase
    let currentTrick: TrickState
    let leadSuit: Suit?
    let completedTricks: [CompletedTrick]
    let knocks: [KnockRecord]
    let legalActions: [GameAction]
    let houseRules: HouseRules
    let lastOrdinaryKnocker: PlayerID?
    let poorParticipants: [PlayerID]
    let povertyResponses: [PlayerResponse]
    let revealedHands: [RevealedHand]
    let knownHands: [RevealedHand]
    let discardedPublicCards: [Card]
    let isEightCardRule: Bool

    init(_ view: PlayerView) {
        player = view.player
        hand = view.isOnlineSpectator ? [] : view.hand
        players = view.players.map {
            Seat(id: $0.id, strokes: $0.strokes, status: $0.status, isParticipating: $0.isParticipating,
                 remainingCardCount: $0.remainingCardCount)
        }
        matchPhase = view.matchPhase
        roundNumber = view.roundNumber
        dealer = view.dealer
        stake = view.stake
        roundPhase = view.roundPhase
        currentTrick = view.currentTrick
        leadSuit = view.leadSuit
        completedTricks = view.completedTricks
        knocks = view.knocks
        legalActions = view.legalActions
        houseRules = view.houseRules
        lastOrdinaryKnocker = view.lastOrdinaryKnocker
        poorParticipants = view.poorParticipants
        povertyResponses = view.povertyResponses
        revealedHands = view.revealedHands
        knownHands = view.knownHands
        discardedPublicCards = view.discardedPublicCards
        isEightCardRule = view.isEightCardRule
    }

    var view: PlayerView {
        PlayerView(
            player: player,
            hand: hand,
            players: players.map(\.value),
            matchPhase: matchPhase,
            roundNumber: roundNumber,
            dealer: dealer,
            stake: stake,
            roundPhase: roundPhase,
            currentTrick: currentTrick,
            leadSuit: leadSuit,
            completedTricks: completedTricks,
            knocks: knocks,
            legalActions: legalActions,
            houseRules: houseRules,
            lastOrdinaryKnocker: lastOrdinaryKnocker,
            poorParticipants: poorParticipants,
            povertyResponses: povertyResponses,
            revealedHands: revealedHands,
            knownHands: knownHands,
            discardedPublicCards: discardedPublicCards,
            isEightCardRule: isEightCardRule
        )
    }
}

extension PlayerView {
    // All tiebreak participants have already reached the stroke limit.
    var isOnlineSpectator: Bool {
        if case .awaitingEightCardDeal(let players) = matchPhase { return !players.contains(player) }
        guard let seat = players.first(where: { $0.id == player }) else { return true }
        return isEightCardRule ? !seat.isParticipating : seat.status == .eliminated
    }
}

struct TablePacket: Equatable, Codable, Sendable {
    let projection: SeatProjection
    let events: [RoomEvent]
    let changes: [Int]
    let statistics: LocalStatistics?

    func update(configuration: RoomConfiguration) -> SessionUpdate {
        SessionUpdate(
            view: projection.view, statistics: statistics ?? LocalStatistics(), events: events.map(\.event),
            roundChanges: zip(projection.players, changes).map { StrokeChange(player: $0.id, amount: $1) },
            botCount: BotCount(rawValue: configuration.total - configuration.humans),
            difficulty: configuration.total == configuration.humans ? .medium : configuration.difficulty
        )
    }
}
