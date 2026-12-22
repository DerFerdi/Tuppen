/// A temporary matchmaking identifier. The first digit lets every participant
/// request exactly the same number of human players before they have a connection.
struct RoomCode: Equatable, Sendable {
    private static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    let humans: Int
    private let suffix: String

    var normalized: String { "\(humans)\(suffix)" }
    var display: String { "\(humans)-\(suffix.prefix(4))-\(suffix.suffix(4))" }

    /// Network identities must be canonical ASCII. Swift string equality also
    /// accepts canonically equivalent Unicode spellings such as K for K.
    func matches(_ value: String) -> Bool {
        normalized.utf8.elementsEqual(value.utf8)
    }

    init?(_ text: String) {
        var symbols = ""
        for character in text {
            if character.isWhitespace || character == "-" || character == "‑" || character == "–" { continue }
            guard character.isASCII, symbols.count < 9 else { return nil }
            symbols += character.uppercased()
        }
        guard symbols.count == 9, let humans = symbols.first?.wholeNumberValue,
              (2...4).contains(humans), symbols.dropFirst().allSatisfy(Self.alphabet.contains)
        else { return nil }
        self.init(humans: humans, suffix: String(symbols.dropFirst()))
    }

    static func generate(humans: Int) -> RoomCode {
        precondition((2...4).contains(humans))
        var random = SystemRandomNumberGenerator()
        let symbols = (0..<8).map { _ in alphabet[Int.random(in: alphabet.indices, using: &random)] }
        return RoomCode(humans: humans, suffix: String(symbols))
    }

    private init(humans: Int, suffix: String) {
        self.humans = humans
        self.suffix = suffix
    }
}
