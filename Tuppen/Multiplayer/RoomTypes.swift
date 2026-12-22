import Foundation

enum RoomPhase: Equatable, Sendable {
    case disconnected, authenticating, matchmaking, connecting, handshaking, lobby
    case active, interrupted, reconnecting, spectating, completed, closed
}

enum RoomError: String, Error, Codable, Sendable {
    case unavailable, authentication, cancelled, restricted, invalidCode, timeout, formation, configuration
    case incompatible, roster, hostConflict, interrupted, sync, hostLost, closed, rematch, rejected, statistics
}

struct RoomConfiguration: Codable, Equatable, Sendable {
    var humans: Int = 2
    var total: Int = 2
    var difficulty: BotDifficulty = .medium
    var rules: HouseRules = .standard

    var isValid: Bool { (2...4).contains(humans) && total >= humans && total <= 4 }
}

struct RoomSeat: Identifiable, Equatable, Sendable {
    let id: PlayerID
    var name: String?
    var isHost: Bool
    var ready: Bool
    var connected: Bool

    var isBot: Bool { name == nil }
}

/// Transport peer keys are scoped to this connection. The host resolves a
/// command's sender from this mapping, never from a seat named in its payload.
enum SeatController: Equatable, Sendable {
    case localHuman
    case remoteHuman(String)
    case computer
}

enum RoomSignal: Sendable {
    case searching, connecting
    case connected(local: String, names: [String: String], creator: String)
    case data(Data, from: String)
    case link(String, connected: Bool)
    case failed(RoomError)
}

@MainActor
protocol RoomTransport: AnyObject {
    func connect(code: RoomCode, creator: Bool, receive: @escaping @MainActor @Sendable (RoomSignal) -> Void)
    func send(_ data: Data, to peer: String) throws
    func verifyIdentity() -> Bool
    func cancel()
}
