/// Explicit public event vocabulary. Adding an engine event requires a privacy
/// decision here. Only a challenge makes a claimant's cards public.
enum RoomEvent: Codable, Equatable, Sendable {
    case roundStarted(number: Int, dealer: PlayerID)
    case cardPlayed(PlayedCard)
    case playerKnocked(player: PlayerID, stake: Int)
    case playerHeld(PlayerID)
    case playerPassed(PlayerID)
    case trickWon(number: Int, winner: PlayerID)
    case roundEnded(RoundOutcome)
    case strokesAdded(player: PlayerID, amount: Int)
    case playerEliminated(PlayerID)
    case matchWon(PlayerID)
    case matchDrawn
    case povertyStarted(participants: [PlayerID])
    case fourPicturesClaimed(PlayerID)
    case fourPicturesDeclined(PlayerID)
    case fourPicturesChallenged(claimant: PlayerID, challenger: PlayerID)
    case fourPicturesBluffExposed(PlayerID)
    case fourPicturesRevealed(RevealedHand)
    case fourPicturesExchanged(PlayerID)
    case eightCardRuleStarted(participants: [PlayerID], dealer: PlayerID)
    case eightCardRuleEnded(winner: PlayerID, participants: [PlayerID])

    init(_ event: GameEvent) {
        self = switch event {
        case let .roundStarted(number, dealer): .roundStarted(number: number, dealer: dealer)
        case let .cardPlayed(play): .cardPlayed(play)
        case let .playerKnocked(player, stake): .playerKnocked(player: player, stake: stake)
        case let .playerHeld(player): .playerHeld(player)
        case let .playerPassed(player): .playerPassed(player)
        case let .trickWon(number, winner): .trickWon(number: number, winner: winner)
        case let .roundEnded(outcome): .roundEnded(outcome)
        case let .strokesAdded(player, amount): .strokesAdded(player: player, amount: amount)
        case let .playerEliminated(player): .playerEliminated(player)
        case let .matchWon(player): .matchWon(player)
        case .matchDrawn: .matchDrawn
        case let .povertyStarted(participants): .povertyStarted(participants: participants)
        case let .fourPicturesClaimed(player): .fourPicturesClaimed(player)
        case let .fourPicturesDeclined(player): .fourPicturesDeclined(player)
        case let .fourPicturesChallenged(claimant, challenger): .fourPicturesChallenged(claimant: claimant, challenger: challenger)
        case let .fourPicturesBluffExposed(player): .fourPicturesBluffExposed(player)
        case let .fourPicturesRevealed(hand): .fourPicturesRevealed(hand)
        case let .fourPicturesExchanged(player): .fourPicturesExchanged(player)
        case let .eightCardRuleStarted(participants, dealer): .eightCardRuleStarted(participants: participants, dealer: dealer)
        case let .eightCardRuleEnded(winner, participants): .eightCardRuleEnded(winner: winner, participants: participants)
        }
    }

    var event: GameEvent {
        switch self {
        case let .roundStarted(number, dealer): .roundStarted(number: number, dealer: dealer)
        case let .cardPlayed(play): .cardPlayed(play)
        case let .playerKnocked(player, stake): .playerKnocked(player: player, stake: stake)
        case let .playerHeld(player): .playerHeld(player)
        case let .playerPassed(player): .playerPassed(player)
        case let .trickWon(number, winner): .trickWon(number: number, winner: winner)
        case let .roundEnded(outcome): .roundEnded(outcome)
        case let .strokesAdded(player, amount): .strokesAdded(player: player, amount: amount)
        case let .playerEliminated(player): .playerEliminated(player)
        case let .matchWon(player): .matchWon(player)
        case .matchDrawn: .matchDrawn
        case let .povertyStarted(participants): .povertyStarted(participants: participants)
        case let .fourPicturesClaimed(player): .fourPicturesClaimed(player)
        case let .fourPicturesDeclined(player): .fourPicturesDeclined(player)
        case let .fourPicturesChallenged(claimant, challenger): .fourPicturesChallenged(claimant: claimant, challenger: challenger)
        case let .fourPicturesBluffExposed(player): .fourPicturesBluffExposed(player)
        case let .fourPicturesRevealed(hand): .fourPicturesRevealed(hand)
        case let .fourPicturesExchanged(player): .fourPicturesExchanged(player)
        case let .eightCardRuleStarted(participants, dealer): .eightCardRuleStarted(participants: participants, dealer: dealer)
        case let .eightCardRuleEnded(winner, participants): .eightCardRuleEnded(winner: winner, participants: participants)
        }
    }
}
