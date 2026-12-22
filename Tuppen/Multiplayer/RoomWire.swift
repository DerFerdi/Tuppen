import Foundation

/// A match has its own sequence of revisions. The generation orders matches
/// within a connection so a delayed first deal cannot restart an earlier game.
struct RoomWire: Codable, Sendable {
    static let version = 1
    static let limit = 32_768

    var protocolVersion = version
    let room: String
    let creator: String
    var generation: Int
    var match: UUID?
    var revision: Int
    var message: Message

    enum Message: Codable, Sendable {
        case hello([String])
        case lobby(Lobby)
        case ready(sequence: Int, configuration: Int, value: Bool)
        case action(sequence: Int, intention: GameAction)
        case rejected(sequence: Int)
        case frame(Frame)
        case resync
        case pulse(lobby: Int, availability: Int)
        case presence(Bool)
        case unavailable([String], serial: Int)
        case leave
        case close
    }

    struct Lobby: Codable, Sendable {
        let peers: [String]
        let configuration: RoomConfiguration
        let edit: Int
        let serial: Int
        let ready: [String]
        let acknowledged: Int
    }

    struct Frame: Codable, Sendable {
        let peers: [String]
        let edit: Int
        let packet: TablePacket
        let snapshot: Bool
    }

    func encoded() throws -> Data {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.limit else { throw RoomError.sync }
        return data
    }

    static func decode(_ data: Data) -> Self? {
        guard !data.isEmpty, data.count <= limit else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }
}
