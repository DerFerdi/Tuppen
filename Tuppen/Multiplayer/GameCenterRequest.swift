import Foundation
import GameKit

/// The queue and the types of its properties form a contract with App Store Connect.
struct GameCenterRequest {
    let code: RoomCode
    let creator: Bool

    // Nonfriends' scoped Game Center IDs need not be the same on every device.
    // Bind this temporary, shared key to the actual GKPlayer returned by GameKit.
    let peer = UUID().uuidString

    func makeRequest() -> GKMatchRequest {
        let request = GKMatchRequest()
        request.maxPlayers = code.humans
        request.minPlayers = code.humans
        request.queueName = "com.DerFerdi.Tuppen.PrivateRoom"
        request.properties = [
            "partyCode": code.normalized,
            "humanCount": String(code.humans),
            "protocolVersion": String(RoomWire.version),
            "peer": peer,
            "role": creator ? "creator" : "guest"
        ]
        return request
    }

    /// Validate the queue's actual result before exchanging even the first handshake.
    /// Preserve GKMatch.players order so each key can be bound to its transport sender.
    func roster(
        local: [String: Any]?, others: [[String: Any]?]
    ) throws -> (remotes: [String], creator: String) {
        guard others.count == code.humans - 1 else { throw RoomError.roster }
        var host: String?
        var peers: [String] = []
        for properties in [local] + others {
            guard let properties, let partyCode = properties["partyCode"] as? String, code.matches(partyCode),
                  properties["humanCount"] as? String == String(code.humans)
            else { throw RoomError.configuration }
            guard properties["protocolVersion"] as? String == String(RoomWire.version)
            else { throw RoomError.incompatible }
            guard let key = properties["peer"] as? String, UUID(uuidString: key)?.uuidString == key,
                  !peers.contains(key) else { throw RoomError.roster }
            peers.append(key)

            switch properties["role"] as? String {
            case "creator" where host == nil: host = key
            case "guest": break
            default: throw RoomError.hostConflict
            }
        }
        guard peers.first == peer else { throw RoomError.roster }
        guard let host, creator == (host == peer) else { throw RoomError.hostConflict }
        return (Array(peers.dropFirst()), host)
    }
}
