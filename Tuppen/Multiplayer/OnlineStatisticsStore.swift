import Foundation
import Observation

/// One device-local file, independent of both Game Center identity and the
/// offline checkpoint. Only a terminal result can contribute a match.
@MainActor @Observable
final class OnlineStatisticsStore {
    private struct Ledger: Codable {
        var version = 1
        var totals = LocalStatistics()
        var draws = 0
        var recentMatches: [UUID] = []
    }

    private static let historyLimit = 64
    private let fileURL: URL
    private var ledger: Ledger?

    var isAvailable: Bool { ledger != nil }
    var totals: LocalStatistics { ledger?.totals ?? LocalStatistics() }
    var draws: Int { ledger?.draws ?? 0 }

    init(fileURL: URL = URL.applicationSupportDirectory.appending(path: "Tuppen/online-statistics.json")) {
        self.fileURL = fileURL
        reload()
    }

    func reload() {
        ledger = try? read()
    }

    func commit(matchID: UUID, player: PlayerID, phase: MatchPhase, statistics: LocalStatistics) throws {
        try statistics.validateResult(for: player, phase: phase)
        var next = try read()
        guard !next.recentMatches.contains(matchID) else {
            ledger = next
            return
        }
        next.totals = try next.totals.adding(statistics)
        // Draws are bounded by matches played, which has already advanced safely.
        if phase == .draw { next.draws += 1 }
        next.recentMatches.append(matchID)
        if next.recentMatches.count > Self.historyLimit { next.recentMatches.removeFirst() }
        try save(next)
    }

    func reset() throws {
        // Preserve the replay guard across an explicit reset. A delayed result
        // must not bring a cleared match back into the new totals.
        var next = Ledger()
        next.recentMatches = (try? read().recentMatches) ?? ledger?.recentMatches ?? []
        try save(next)
    }

    private func read() throws -> Ledger {
        let data: Data
        do { data = try Data(contentsOf: fileURL) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return Ledger() }
        catch { throw PersistenceError.readFailed }

        guard let saved = try? JSONDecoder().decode(Ledger.self, from: data) else {
            throw PersistenceError.corruptData
        }
        guard saved.version == 1 else { throw PersistenceError.unsupportedVersion(saved.version) }
        try saved.totals.validate()
        guard (0...(saved.totals.matchesPlayed - saved.totals.matchesWon)).contains(saved.draws),
              saved.recentMatches.count <= Self.historyLimit,
              Set(saved.recentMatches).count == saved.recentMatches.count else {
            throw PersistenceError.invalidContents
        }
        return saved
    }

    private func save(_ next: Ledger) throws {
        // One atomic replacement advances both the totals and the match IDs.
        // A failed write leaves the same terminal result eligible for retry.
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: fileURL, options: .atomic)
        } catch { throw PersistenceError.writeFailed }
        ledger = next
    }
}

extension LocalStatistics {
    func validateResult(for player: PlayerID, phase: MatchPhase) throws {
        try validate()
        // At most four seats can spend ten strokes each. Each ordinary
        // round costs at least one stroke and gives each seat four card turns.
        guard !phase.isActive, matchesPlayed == 1, (1...40).contains(roundsPlayed),
              (1...17).contains(highestStakeReached), knocksMade <= 4 * roundsPlayed,
              knocksHeld <= 12 * roundsPlayed, knocksPassed <= roundsPlayed,
              fourPicturesExchanges <= 6 * roundsPlayed,
              matchesWon == (phase == .finished(winner: player) ? 1 : 0),
              phase != .draw || eightCardRulesPlayed == 0,
              eightCardRulesPlayed == 0 || eightCardRulesWon == matchesWon else {
            throw PersistenceError.invalidContents
        }
    }
}
