import Foundation

extension PlayerView {
    /// During responses the interrupted player still owns the turn, but
    /// another participant must make the next decision.
    var decisionPlayer: PlayerID? {
        switch roundPhase {
        case .playing(let turn): turn.player
        case .awaitingResponses(let pending): pending.expectedResponder
        case .awaitingPovertyResponses(let pending): pending.expectedResponder
        case .awaitingFourPicturesChallenges(let pending): pending.expectedResponder
        case .finished: nil
        }
    }
}

extension GameStrings {
    func role(_ seat: RoomSeat) -> String {
        if seat.isBot { return text("Computer Opponent") }
        return text(seat.isHost ? "Host" : "Guest")
    }

    func roomStatus(_ phase: RoomPhase) -> String {
        switch phase {
        case .disconnected: text("Play with Friends")
        case .authenticating: text("Signing in to Game Center…")
        case .matchmaking: text("Waiting for players…")
        case .connecting: text("Connecting…")
        case .handshaking: text("Checking room and players…")
        case .lobby: text("Lobby")
        case .active: text("Online")
        case .interrupted: text("Connection Interrupted")
        case .reconnecting: text("Reconnecting")
        case .spectating: text("Spectating")
        case .completed: text("Rematch")
        case .closed: text("Room Closed")
        }
    }

    func onlineStatus(_ phase: RoomPhase, view: PlayerView, pending: Bool, presenting: Bool) -> String {
        if phase == .interrupted || phase == .reconnecting { return roomStatus(phase) }
        if pending { return text("Waiting for confirmation…") }
        // A newer network revision can already contain a result while the
        // preceding card, reveal or penalty is still being presented.
        guard !presenting else { return text("Online") }
        if phase == .spectating { return text("Spectating") }
        guard let actor = view.decisionPlayer else { return text("Online") }
        if actor == view.player { return text("Your turn") }
        return text("Waiting for \(player(actor, in: view))")
    }

    func roomError(_ error: RoomError) -> String {
        switch error {
        case .unavailable:
            text("Game Center is unavailable. Check your internet connection and try again.")
        case .authentication:
            text("Sign in to Game Center in Settings, then try again.")
        case .cancelled:
            text("Sign-in was cancelled. Sign in to Game Center to play online.")
        case .restricted:
            text("Multiplayer is restricted. Check your Game Center and Screen Time settings.")
        case .invalidCode:
            text("Check the room code. Enter the first digit and all eight characters.")
        case .timeout:
            text("The room timed out. Check that everyone is joining with the same code and try again.")
        case .formation:
            text("The players could not connect. Create a new room and share the new code.")
        case .configuration:
            text("Game Center matchmaking is not configured for this version. Please try again later.")
        case .incompatible:
            text("The players have incompatible versions. Update TUPPEN on all devices.")
        case .roster:
            text("The players do not match this room. Create a new room and share its code privately.")
        case .hostConflict:
            text("A room needs one host. Have one player create a new room and everyone else join.")
        case .interrupted:
            text("The connection was interrupted. Check your internet connection.")
        case .sync:
            text("The match could not be synchronized. Create a new room to play again.")
        case .hostLost:
            text("The host is no longer available. The match ended without a result.")
        case .closed:
            text("The room has closed. Create or join a new room to play again.")
        case .rematch:
            text("A rematch needs at least two connected players.")
        case .rejected:
            text("The host could not accept this action. Check the current turn and try again.")
        case .statistics:
            text("Online statistics could not be saved on this device.")
        }
    }
}
