extension TablePacket {
    /// Validate the shape and bounds of a remote view before building UI rows,
    /// staging score additions or committing a result. Only the host has the
    /// private information needed to validate the underlying game itself.
    func valid(for seat: PlayerID, configuration: RoomConfiguration) -> Bool {
        guard configuration.isValid else { return false }
        let view = projection.view
        let ids = (0..<configuration.total).map(PlayerID.init(rawValue:))
        let cards = view.isEightCardRule ? 8 : 4
        guard view.player == seat, view.houseRules == configuration.rules, ids.contains(view.dealer),
              view.players.map(\.id) == ids, let local = view.players.first(where: { $0.id == seat }),
              (1...40).contains(view.roundNumber), (1...17).contains(view.stake),
              view.players.allSatisfy({ player in
                  (0...32).contains(player.strokes) && (0...cards).contains(player.remainingCardCount) &&
                      (player.status == .eliminated) == (player.strokes >= configuration.rules.maximumStrokes.rawValue)
              }),
              view.hand.count == (view.isOnlineSpectator ? 0 : local.remainingCardCount),
              Set(view.hand).count == view.hand.count, view.legalActions.count <= cards + 2,
              view.completedTricks.count <= cards, view.leadSuit == view.currentTrick.leadSuit,
              view.knocks.count <= 16, changes.isEmpty || changes.count == ids.count,
              changes.allSatisfy({ (0...32).contains($0) }), events.count <= 24,
              (statistics == nil) == view.matchPhase.isActive else { return false }

        if let statistics {
            do { try statistics.validateResult(for: seat, phase: view.matchPhase) }
            catch { return false }
        }
        let seats = Set(ids)
        let tricks = [view.currentTrick] + view.completedTricks.map(\.trick)
        return projection.validDecisions(seats: seats, spectator: view.isOnlineSpectator) &&
            projection.validRevelations(seats: seats) &&
            tricks.allSatisfy { trick in
                (1...cards).contains(trick.number) && seats.includeDistinct(trick.plays.map(\.player)) &&
                    Set(trick.plays.map(\.card)).count == trick.plays.count && trick.leadSuit == trick.plays.first?.card.suit
            } && view.completedTricks.allSatisfy { seats.contains($0.winner) } &&
            events.allSatisfy { $0.valid(in: projection, seats: seats) }
    }
}

private extension Set where Element == PlayerID {
    func includeDistinct(_ players: [PlayerID]) -> Bool {
        players.count <= count && players.allSatisfy(contains) && Set(players).count == players.count
    }
}

private extension SeatProjection {
    func validDecisions(seats: Set<PlayerID>, spectator: Bool) -> Bool {
        guard seats.includeDistinct(poorParticipants), seats.includeDistinct(povertyResponses.map(\.player)),
              lastOrdinaryKnocker.map(seats.contains) ?? true,
              knocks.allSatisfy({ knock in
                  (1...16).contains(knock.previousStake) && (1...4).contains(knock.trickNumber) &&
                      seats.contains(knock.player) && seats.includeDistinct(knock.responses.map(\.player))
              }) else { return false }

        switch matchPhase {
        case .finished(let winner) where !seats.contains(winner): return false
        case .awaitingEightCardDeal(let participants):
            guard participants.count >= 2, seats.includeDistinct(participants) else { return false }
        default: break
        }
        let actor: PlayerID?
        switch roundPhase {
        case .playing(let turn):
            actor = turn.player
        case .awaitingResponses(let knock):
            guard (1...16).contains(knock.previousStake), seats.contains(knock.player),
                  seats.includeDistinct(knock.responders) else { return false }
            actor = knock.expectedResponder
        case .awaitingPovertyResponses(let pending):
            guard seats.includeDistinct(pending.responders) else { return false }
            actor = pending.expectedResponder
        case .awaitingFourPicturesChallenges(let pending):
            guard seats.contains(pending.claimant), seats.includeDistinct(pending.responders) else { return false }
            actor = pending.expectedResponder
        case .finished(let outcome):
            return legalActions.isEmpty && seats.contains(outcome.playerID)
        }
        guard let actor, seats.contains(actor), matchPhase.isActive else { return false }
        if actor != player { return legalActions.isEmpty }
        return !spectator && !legalActions.isEmpty && legalActions.allSatisfy { action in
            switch (roundPhase, action) {
            case (.playing, .playCard(let card)): hand.contains(card)
            case (.playing(.mayKnock), .knock), (.playing(.mayKnock), .claimFourPictures),
                 (.awaitingResponses, .respondToKnock), (.awaitingPovertyResponses, .respondToPoverty),
                 (.awaitingFourPicturesChallenges, .respondToFourPictures): true
            default: false
            }
        }
    }

    func validRevelations(seats: Set<PlayerID>) -> Bool {
        // A caught bluff may reveal the same hand repeatedly. Only retained
        // hands and discarded public cards are unique in the presentation.
        revealedHands.count <= 40 && revealedHands.allSatisfy {
            seats.contains($0.player) && $0.cards.count == 4 && Set($0.cards).count == 4
        } && seats.includeDistinct(knownHands.map(\.player)) && knownHands.allSatisfy {
            (1...4).contains($0.cards.count) && Set($0.cards).count == $0.cards.count
        } && Set(discardedPublicCards).count == discardedPublicCards.count
    }
}

private extension RoundOutcome {
    var playerID: PlayerID {
        switch self {
        case .won(let player, _), .noActiveWinner(let player): player
        }
    }
}

private extension RoomEvent {
    func valid(in view: SeatProjection, seats: Set<PlayerID>) -> Bool {
        switch self {
        case .roundStarted(let number, let dealer): number == view.roundNumber && dealer == view.dealer
        case .cardPlayed(let play):
            view.currentTrick.plays.contains(play) || view.completedTricks.contains { $0.trick.plays.contains(play) }
        case .playerKnocked(let player, let stake): seats.contains(player) && stake == view.stake
        case .playerHeld(let player), .playerPassed(let player), .playerEliminated(let player),
             .fourPicturesClaimed(let player), .fourPicturesDeclined(let player),
             .fourPicturesBluffExposed(let player), .fourPicturesExchanged(let player):
            seats.contains(player)
        case .trickWon(let number, let winner):
            view.completedTricks.contains { $0.trick.number == number && $0.winner == winner }
        case .roundEnded(let outcome): view.roundPhase == .finished(outcome)
        case .strokesAdded(let player, let amount): seats.contains(player) && (1...17).contains(amount)
        case .matchWon(let winner): view.matchPhase == .finished(winner: winner)
        case .matchDrawn: view.matchPhase == .draw
        case .povertyStarted(let players): players == view.poorParticipants
        case .fourPicturesChallenged(let claimant, let challenger):
            seats.contains(claimant) && seats.contains(challenger) && claimant != challenger
        case .fourPicturesRevealed(let hand): view.revealedHands.contains(hand)
        case .eightCardRuleStarted(let players, let dealer):
            view.isEightCardRule && dealer == view.dealer && seats.includeDistinct(players)
        case .eightCardRuleEnded(let winner, let players):
            view.isEightCardRule && view.matchPhase == .finished(winner: winner) && seats.includeDistinct(players)
        }
    }
}
