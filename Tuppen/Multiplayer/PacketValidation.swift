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
              view.legalActions.isDistinct,
              view.completedTricks.count <= cards, view.leadSuit == view.currentTrick.leadSuit,
              view.knocks.count <= 16, events.count <= 24, events.isDistinct,
              (statistics == nil) == view.matchPhase.isActive else { return false }

        if case .finished = view.roundPhase, !view.isEightCardRule {
            guard changes.count == ids.count,
                  zip(changes, view.players).allSatisfy({ (0...$1.strokes).contains($0) }) else { return false }
        } else if !changes.isEmpty { return false }
        if let statistics {
            do { try statistics.validateResult(for: seat, phase: view.matchPhase) }
            catch { return false }
        }
        let seats = Set(ids)
        return projection.validDecisions(seats: seats, spectator: view.isOnlineSpectator) &&
            projection.validCards(seats: seats, cards: cards) &&
            events.allSatisfy { $0.valid(in: projection, seats: seats, events: events) }
    }
}

private extension Array where Element: Equatable {
    // Used only for short, bounded lists of legal intentions and public events.
    var isDistinct: Bool { indices.allSatisfy { !prefix($0).contains(self[$0]) } }
}

private extension Set where Element == PlayerID {
    func includeDistinct(_ players: [PlayerID]) -> Bool {
        players.count <= count && players.allSatisfy(contains) && Set(players).count == players.count
    }
}

private extension SeatProjection {
    func validDecisions(seats: Set<PlayerID>, spectator: Bool) -> Bool {
        guard seats.includeDistinct(poorParticipants), seats.includeDistinct(povertyResponses.map(\.player)),
              poorParticipants.isEmpty ? povertyResponses.isEmpty : houseRules.poverty && knocks.isEmpty,
              stake == (poorParticipants.isEmpty ? knocks.count + 1 : 2),
              lastOrdinaryKnocker == (houseRules.consecutiveKnockRestriction ? knocks.last?.player : nil),
              knocks.enumerated().allSatisfy({ index, knock in
                  knock.previousStake == index + 1 && (1...4).contains(knock.trickNumber) &&
                      seats.includeDistinct([knock.player] + knock.responses.map(\.player))
              }) else { return false }

        let active = players.filter { $0.status == .active }.map(\.id)
        switch matchPhase {
        case .playing:
            guard !isEightCardRule, active.count >= 2 else { return false }
        case .eightCardRule:
            guard isEightCardRule, active.isEmpty, case .playing(.mustPlay) = roundPhase else { return false }
        case .finished(let winner):
            guard case .finished = roundPhase else { return false }
            if isEightCardRule {
                guard active.isEmpty, completedTricks.count == 8,
                      completedTricks.last?.winner == winner else { return false }
            } else if active != [winner] { return false }
        case .draw:
            guard case .finished = roundPhase, !houseRules.eightCardRule, active.isEmpty else { return false }
        case .awaitingEightCardDeal(let participants):
            guard houseRules.eightCardRule, !isEightCardRule, active.isEmpty, case .finished = roundPhase,
                  participants.count >= 2, seats.includeDistinct(participants) else { return false }
        }
        if isEightCardRule && (!houseRules.eightCardRule || stake != 1) { return false }
        let actor: PlayerID?
        switch roundPhase {
        case .playing(let turn):
            actor = turn.player
        case .awaitingResponses(let knock):
            guard let last = knocks.last, knock.previousStake == last.previousStake, knock.player == last.player,
                  seats.includeDistinct([knock.player] + last.responses.map(\.player) + knock.responders) else { return false }
            actor = knock.expectedResponder
        case .awaitingPovertyResponses(let pending):
            guard !poorParticipants.isEmpty,
                  seats.includeDistinct(poorParticipants + povertyResponses.map(\.player) + pending.responders)
            else { return false }
            actor = pending.expectedResponder
        case .awaitingFourPicturesChallenges(let pending):
            guard houseRules.fourPicturesBluffing, poorParticipants.isEmpty,
                  seats.includeDistinct([pending.claimant] + pending.responders) else { return false }
            actor = pending.expectedResponder
        case .finished(let outcome):
            return legalActions.isEmpty && seats.contains(outcome.playerID)
        }
        guard let actor, players.contains(where: { $0.id == actor && $0.isParticipating }), matchPhase.isActive
        else { return false }
        if actor != player { return legalActions.isEmpty }
        return !spectator && !legalActions.isEmpty && legalActions.allSatisfy { action in
            switch (roundPhase, action) {
            case (.playing, .playCard(let card)): hand.contains(card)
            case (.playing(.mayKnock), .knock): poorParticipants.isEmpty && lastOrdinaryKnocker != actor
            case (.playing(.mayKnock), .claimFourPictures): houseRules.fourPictures && poorParticipants.isEmpty
            case (.awaitingResponses, .respondToKnock), (.awaitingPovertyResponses, .respondToPoverty),
                 (.awaitingFourPicturesChallenges, .respondToFourPictures): true
            default: false
            }
        }
    }

    func validCards(seats: Set<PlayerID>, cards: Int) -> Bool {
        var tricks = completedTricks.map(\.trick)
        // The final trick stays on the table after scoring. It appears in
        // both fields, but its cards must be accounted for only once.
        if tricks.count == cards {
            guard currentTrick == tricks.last, case .finished = roundPhase else { return false }
        } else {
            tricks.append(currentTrick)
        }
        guard tricks.enumerated().allSatisfy({ index, trick in
            trick.number == index + 1 && seats.includeDistinct(trick.plays.map(\.player)) &&
                trick.leadSuit == trick.plays.first?.card.suit
        }), completedTricks.allSatisfy({
            $0.leadSuit == $0.trick.leadSuit && $0.winner == $0.trick.winningPlay?.player
        }) else { return false }
        let plays = tricks.flatMap(\.plays)
        let unavailable = Set(plays.map(\.card))
        guard unavailable.count == plays.count, unavailable.isDisjoint(with: hand),
              revealedHands.count <= 40, seats.includeDistinct(knownHands.map(\.player)),
              revealedHands.isEmpty || (houseRules.fourPicturesBluffing && !isEightCardRule) else { return false }

        // A challenge may expose the same cards repeatedly. Each exposed
        // card can then be played, publicly discarded or retained by its
        // original owner. Private replacements never enter that list.
        var revealed: [Card: PlayerID] = [:]
        for reveal in revealedHands {
            guard seats.contains(reveal.player), reveal.cards.count == 4, Set(reveal.cards).count == 4 else { return false }
            for card in reveal.cards {
                if let owner = revealed[card], owner != reveal.player { return false }
                revealed[card] = reveal.player
            }
        }
        for play in plays {
            if let owner = revealed.removeValue(forKey: play.card), owner != play.player { return false }
        }
        for card in discardedPublicCards {
            guard revealed.removeValue(forKey: card) != nil, !hand.contains(card) else { return false }
        }
        for known in knownHands {
            guard (1...4).contains(known.cards.count),
                  players.first(where: { $0.id == known.player })?.remainingCardCount == known.cards.count else { return false }
            if known.player == player && !hand.isEmpty && known.cards != hand { return false }
            for card in known.cards {
                guard revealed.removeValue(forKey: card) == known.player,
                      !hand.contains(card) || known.player == player else { return false }
            }
        }
        return revealed.isEmpty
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
    func valid(in view: SeatProjection, seats: Set<PlayerID>, events: [RoomEvent]) -> Bool {
        switch self {
        case .roundStarted(let number, let dealer): number == view.roundNumber && dealer == view.dealer
        case .cardPlayed(let play):
            view.currentTrick.plays.contains(play) || view.completedTricks.contains { $0.trick.plays.contains(play) }
        case .playerKnocked(let player, let stake): view.knocks.last?.player == player && stake == view.stake
        case .playerHeld(let player), .playerPassed(let player): seats.contains(player)
        case .playerEliminated(let player): view.players.contains { $0.id == player && $0.status == .eliminated }
        case .fourPicturesClaimed(let player), .fourPicturesExchanged(let player):
            view.houseRules.fourPictures && seats.contains(player)
        case .fourPicturesDeclined(let player): view.houseRules.fourPicturesBluffing && seats.contains(player)
        case .fourPicturesBluffExposed(let player):
            events.contains { event in
                if case .fourPicturesRevealed(let hand) = event { return hand.player == player && !hand.cards.isFourPictures }
                return false
            }
        case .trickWon(let number, let winner):
            view.completedTricks.contains { $0.trick.number == number && $0.winner == winner }
        case .roundEnded(let outcome): view.roundPhase == .finished(outcome)
        case .strokesAdded(let player, let amount): seats.contains(player) && (1...17).contains(amount)
        case .matchWon(let winner): view.matchPhase == .finished(winner: winner)
        case .matchDrawn: view.matchPhase == .draw
        case .povertyStarted(let players): players == view.poorParticipants
        case .fourPicturesChallenged(let claimant, let challenger):
            seats.contains(challenger) && claimant != challenger && events.contains { event in
                if case .fourPicturesRevealed(let hand) = event { return hand.player == claimant }
                return false
            }
        case .fourPicturesRevealed(let hand):
            view.revealedHands.last == hand && events.contains { event in
                if case .fourPicturesChallenged(let claimant, _) = event { return claimant == hand.player }
                return false
            }
        case .eightCardRuleStarted(let players, let dealer):
            view.isEightCardRule && dealer == view.dealer && seats.includeDistinct(players)
        case .eightCardRuleEnded(let winner, let players):
            view.isEightCardRule && view.matchPhase == .finished(winner: winner) && seats.includeDistinct(players)
        }
    }
}
