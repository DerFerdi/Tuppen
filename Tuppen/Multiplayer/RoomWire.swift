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
    // Independent of the match. An old resume or snapshot cannot undo a
    // later background notification, even at the same game revision.
    var presenceRevision = 0

    enum Message: Codable, Sendable {
        case hello([String])
        case lobby(Lobby)
        case ready(sequence: Int, configuration: Int, value: Bool)
        case action(sequence: Int, intention: GameAction)
        case rejected(sequence: Int)
        case frame(Frame)
        case resync(sequence: Int, edit: Int)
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
        var acknowledged: Int = 0
    }

    func encoded() throws -> Data {
        let data = try JSONEncoder().encode(self)
        guard data.count <= Self.limit else { throw RoomError.sync }
        return data
    }

    static func decode(_ data: Data) -> Self? {
        guard !data.isEmpty, data.count <= limit,
              let wire = try? JSONDecoder().decode(Envelope.self, from: data).wire,
              wire.hasValidCounters else { return nil }
        return wire
    }

    // Synthesized enum decoding sees only recognized CodingKeys. Inspect
    // the same decoder with unrestricted keys so a second, unknown tag
    // cannot ride alongside a valid command.
    private struct Envelope: Decodable {
        private struct Field: CodingKey {
            let stringValue: String
            var intValue: Int? { nil }
            init(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { return nil }
        }

        let wire: RoomWire

        init(from decoder: any Decoder) throws {
            wire = try RoomWire(from: decoder)
            let root = try decoder.container(keyedBy: Field.self)
            let message = try root.nestedContainer(keyedBy: Field.self, forKey: Field(stringValue: "message"))
            guard message.allKeys.count == 1, let type = message.allKeys.first else { throw RoomError.sync }
            let command = try message.nestedContainer(keyedBy: Field.self, forKey: type)
            switch wire.message {
            case .action(_, let action):
                let intent = try command.nestedContainer(keyedBy: Field.self, forKey: Field(stringValue: "intention"))
                // Only sequence and intention are sent. The transport owns sender identity.
                guard command.allKeys.count == 2, intent.allKeys.count == 1, let tag = intent.allKeys.first
                else { throw RoomError.sync }
                let argument = try intent.nestedContainer(keyedBy: Field.self, forKey: tag)
                switch action {
                case .knock, .claimFourPictures:
                    guard argument.allKeys.isEmpty else { throw RoomError.sync }
                default:
                    guard argument.allKeys.count == 1 else { throw RoomError.sync }
                }
            case .leave, .close:
                guard command.allKeys.isEmpty else { throw RoomError.sync }
            case .ready:
                guard command.allKeys.count == 3 else { throw RoomError.sync }
            case .resync, .pulse, .unavailable:
                guard command.allKeys.count == 2 else { throw RoomError.sync }
            case .hello, .lobby, .frame, .presence, .rejected:
                guard command.allKeys.count == 1 else { throw RoomError.sync }
            }
        }
    }

    // Keep counters well below the native integer limit. Acknowledgements and
    // recovery may reference zero before the first command in a new sequence.
    private var hasValidCounters: Bool {
        let counter = 0...Int(Int32.max)
        let positive = 1...Int(Int32.max)
        guard counter.contains(generation), counter.contains(presenceRevision), revision >= 0 else { return false }
        // A bad action revision receives an explicit rejection. Other messages
        // cannot advance the target for a recovery beyond the protocol bounds.
        if !counter.contains(revision) {
            guard case .action = message else { return false }
        }
        switch message {
        case .ready(let sequence, let edit, _):
            return positive.contains(sequence) && positive.contains(edit)
        case .action(let sequence, _), .rejected(let sequence):
            return positive.contains(sequence)
        case .resync(let sequence, let edit):
            return counter.contains(sequence) && counter.contains(edit)
        case .lobby(let lobby):
            return counter.contains(lobby.acknowledged) && positive.contains(lobby.edit) && positive.contains(lobby.serial)
        case .frame(let frame):
            return counter.contains(frame.acknowledged) && positive.contains(frame.edit) && positive.contains(revision)
        case .pulse(let lobby, let availability):
            return counter.contains(lobby) && counter.contains(availability)
        case .unavailable(_, let serial):
            return counter.contains(serial)
        case .hello, .presence, .leave, .close:
            return true
        }
    }
}
