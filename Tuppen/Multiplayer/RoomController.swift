import Foundation
import Observation

/// One serialized owner for a room. Transport callbacks, user intentions and
/// automatic steps finish synchronously before another command can be admitted.
@MainActor @Observable
final class RoomController {
    private let preferences: AppPreferences
    private let statistics: OnlineStatisticsStore
    private let transport: any RoomTransport
    private let seeds: () -> SessionSeeds
    private let now: () -> TimeInterval
    private let automaticClock: Bool
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var table: OnlineTable?
    @ObservationIgnored var onUpdate: ((SessionUpdate, Bool) -> Void)?

    private(set) var phase: RoomPhase = .disconnected
    private(set) var error: RoomError?
    private(set) var hasUnsavedResult = false
    private(set) var code: RoomCode?
    private(set) var isHost = false
    private(set) var configuration = RoomConfiguration()
    private(set) var latest: SessionUpdate?
    private(set) var matchID: UUID?
    private(set) var revision = 0
    // Connection scope. A callback captured by an earlier attempt is always stale.
    private var generation = 0
    private var previousMatch: UUID?
    private var attempt = UUID()
    private var local = ""
    private var host = ""
    private var names: [String: String] = [:]
    private var peers: [String] = []
    private var agreed: Set<String> = []
    // Lobby edits and readiness have their own ordering between matches.
    private var votes: Set<String> = []
    private var edit = 0
    private var lobbyRevision = 0
    private var consent = false
    private var availability = 0
    private var away: Set<String> = []
    private var presenceRevision = 0
    private var lastPresence: [String: Int] = [:]
    // Keep the original table order through takeovers and rematch voting.
    private var playing = [String]()
    private var matchEdit = 0
    private var replaced: Set<String> = []
    private var matchConfiguration: RoomConfiguration?
    private var sequence = 0
    private var received: [String: Int] = [:]
    // All deadlines share an injectable monotonic clock.
    private var submitted: TimeInterval?
    private var started: TimeInterval = 0
    private var nextAutomatic: TimeInterval?
    private var remainingDelay: TimeInterval?
    private var backgrounded: TimeInterval?
    private var lost: [String: TimeInterval] = [:]
    private var unavailable: Set<String> = []
    private var disconnected: Set<String> = []
    private var lastSeen: [String: TimeInterval] = [:]
    private var lastPulse: TimeInterval = 0
    private var syncing: TimeInterval?
    private var requestedRevision = 0
    private var lastRequest: [String: TimeInterval] = [:]
    static let grace: TimeInterval = 30

    init(
        preferences: AppPreferences, statistics: OnlineStatisticsStore,
        transport: any RoomTransport = GameCenterTransport(),
        seeds: @escaping () -> SessionSeeds = { .system() },
        now: (() -> TimeInterval)? = nil,
        automaticClock: Bool = true
    ) {
        self.preferences = preferences
        self.statistics = statistics
        self.transport = transport
        self.seeds = seeds
        let origin = ContinuousClock.now
        self.now = now ?? {
            let elapsed = origin.duration(to: .now).components
            return Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18
        }
        self.automaticClock = automaticClock
    }

    var seats: [RoomSeat] {
        inPlay ? playingSeats : roster(peers, total: configuration.total)
    }

    var playingSeats: [RoomSeat] {
        guard let matchConfiguration else { return [] }
        return roster(playing, total: matchConfiguration.total, replacements: replaced)
    }

    private func roster(_ keys: [String], total: Int, replacements: Set<String> = []) -> [RoomSeat] {
        guard !keys.isEmpty else { return [] }
        return (0..<total).map { index in
            let key = keys.indices.contains(index) ? keys[index] : nil
            let human = key.flatMap { replacements.contains($0) ? nil : $0 }
            return RoomSeat(
                id: PlayerID(rawValue: index), name: human.flatMap { names[$0] }, isHost: human == host,
                ready: human.map { votes.contains($0) } ?? true,
                connected: human.map {
                    peers.contains($0) && !unavailable.contains($0) && lost[$0] == nil && !disconnected.contains($0)
                } ?? true
            )
        }
    }

    private var inPlay: Bool { latest?.view?.matchPhase.isActive == true }
    private var editing: Bool { phase == .lobby || phase == .completed }
    var localPlayer: PlayerID? { (inPlay ? playing : peers).firstIndex(of: local).map(PlayerID.init(rawValue:)) }
    var isInterrupted: Bool { paused }
    var pending: Bool { submitted != nil }
    var isReady: Bool { votes.contains(local) }
    var awaitingRematchLobby: Bool { phase == .completed && !isHost && edit == matchEdit }
    var canRematch: Bool {
        phase == .completed && peers.count >= 2 && !paused && !awaitingRematchLobby && !hasUnsavedResult
    }
    var canStart: Bool {
        isHost && editing && !paused && configuration.isValid && peers.count == configuration.humans &&
            votes == Set(peers) && (phase == .completed ? canRematch : peers.count == code?.humans)
    }
    var canAct: Bool {
        phase == .active && !pending && !paused && latest?.view?.legalActions.isEmpty == false
    }

    private func owner(_ player: PlayerID) -> SeatController {
        guard playing.indices.contains(player.rawValue), peers.contains(playing[player.rawValue]) else { return .computer }
        let peer = playing[player.rawValue]
        return peer == local ? .localHuman : .remoteHuman(peer)
    }

    func create(_ configuration: RoomConfiguration) {
        guard mayConnect else { return }
        guard configuration.isValid else { error = .configuration; return }
        self.configuration = configuration
        connect(.generate(humans: configuration.humans), creator: true)
    }

    func join(_ text: String) {
        guard mayConnect else { return }
        guard let code = RoomCode(text) else { error = .invalidCode; return }
        configuration = RoomConfiguration(humans: code.humans, total: code.humans)
        connect(code, creator: false)
    }

    func retry() {
        guard phase == .closed, let code else { return }
        if isHost {
            var next = configuration
            next.humans = code.humans
            next.total = max(code.humans, next.total)
            create(next)
        } else {
            join(code.normalized)
        }
    }

    func dismissError() { error = nil }

    private var mayConnect: Bool { phase == .disconnected || phase == .closed }

    private func connect(_ code: RoomCode, creator: Bool) {
        self.code = code
        isHost = creator
        error = nil
        started = now()
        phase = .authenticating
        let token = attempt
        if automaticClock {
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                    guard self?.attempt == token else { return }
                    self?.tick()
                }
            }
        }
        transport.connect(code: code, creator: creator) { [weak self] signal in
            guard let self, self.attempt == token else { return }
            self.handle(signal)
        }
    }

    func leave() {
        guard !mayConnect else { return }
        if isHost { broadcast(.close) }
        else if !host.isEmpty { send(.leave, to: host) }
        close(nil)
    }

    private func close(_ reason: RoomError?) {
        attempt = UUID()
        timer?.cancel()
        timer = nil
        transport.cancel()
        phase = .closed
        error = reason
        hasUnsavedResult = false
        names = [:]
        local = ""
        host = ""
        peers = []
        playing = []
        replaced = []
        votes = []
        agreed = []
        table = nil
        latest = nil
        matchID = nil
        matchConfiguration = nil
        matchEdit = 0
        generation = 0
        previousMatch = nil
        revision = 0
        lobbyRevision = 0
        consent = false
        availability = 0
        away = []
        presenceRevision = 0
        lastPresence = [:]
        edit = 0
        sequence = 0
        received = [:]
        submitted = nil
        nextAutomatic = nil
        remainingDelay = nil
        backgrounded = nil
        lost = [:]
        unavailable = []
        disconnected = []
        lastSeen = [:]
        lastRequest = [:]
        syncing = nil
        requestedRevision = 0
    }

    private func handle(_ signal: RoomSignal) {
        switch signal {
        case .searching:
            if phase == .authenticating {
                phase = .matchmaking
                started = now()
            }
        case .connecting:
            if phase == .matchmaking { phase = .connecting }
        case let .connected(key, roster, creator):
            guard phase == .connecting || phase == .matchmaking else { return }
            guard roster.count == code?.humans, roster[key] != nil, roster[creator] != nil,
                  roster.allSatisfy({ !$0.key.isEmpty && $0.key.utf8.count <= 64 &&
                      !$0.value.isEmpty && $0.value.utf8.count <= 1024 }) else { return close(.roster) }
            guard (creator == key) == isHost else { return close(.hostConflict) }
            local = key
            host = creator
            names = roster.mapValues(Self.displayName)
            guard !names.values.contains("") else { return close(.roster) }
            peers = [host] + roster.keys.filter { $0 != host }.sorted()
            phase = .handshaking
            started = now()
            lastPulse = started
            for peer in peers { lastSeen[peer] = started }
            agreed = [local]
            if !isHost { send(.hello(peers), to: host) }
        case let .data(data, from):
            guard from != local, peers.contains(from), isHost || from == host, !disconnected.contains(from),
                  let wire = RoomWire.decode(data), code?.matches(wire.room) == true, wire.creator == host else { return }
            guard wire.protocolVersion == RoomWire.version else {
                if phase == .handshaking { close(.incompatible) }
                return
            }
            if !isHost, let since = lost[host], now() - since >= Self.grace { return close(.hostLost) }
            guard wire.presenceRevision >= lastPresence[from, default: 0] else { return }
            receive(wire, from: from)
        case let .link(peer, connected):
            guard peer != local, peers.contains(peer), isHost || peer == host else { return }
            if connected {
                guard disconnected.remove(peer) != nil else { return }
                if isHost { recover(peer) } else { requestSnapshot() }
            } else if disconnected.insert(peer).inserted {
                interrupt(peer)
            }
        case .failed(let reason):
            close(reason)
        }
    }

    // Keep names on one line and prevent embedded direction overrides from
    // reordering surrounding labels. Preserve natural RTL text and joined emoji.
    private static func displayName(_ name: String) -> String {
        var result = ""
        for scalar in name.unicodeScalars where !scalar.properties.isBidiControl {
            if scalar.properties.isWhitespace || scalar.properties.generalCategory == .control {
                if !result.isEmpty && result.last != " " { result.append(" ") }
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        if result.last == " " { result.removeLast() }
        return result.unicodeScalars.allSatisfy { $0.properties.isDefaultIgnorableCodePoint } ? "" : result
    }

    private func send(_ message: RoomWire.Message, to peer: String) {
        guard let code, peers.contains(peer), peer != local, !disconnected.contains(peer) else { return }
        let wire = RoomWire(room: code.normalized, creator: host, generation: generation,
                            match: matchID, revision: revision, message: message, presenceRevision: presenceRevision)
        do { try transport.send(wire.encoded(), to: peer) }
        catch {
            if error as? RoomError == .interrupted { interrupt(peer) }
            else { close(error as? RoomError ?? .sync) }
        }
    }

    private func broadcast(_ message: RoomWire.Message) {
        for peer in peers where peer != local { send(message, to: peer) }
    }
}

// MARK: - Handshake and lobby

extension RoomController {
    private func receive(_ wire: RoomWire, from peer: String) {
        if case .frame(let frame) = wire.message, !isHost {
            accept(frame, in: wire)
            return
        }
        guard wire.match == matchID, wire.generation == generation else {
            // Recover a missed first deal. An old request can never submit an
            // action, and only the current seat's private snapshot is returned.
            if isHost, case .resync(_, let version) = wire.message, wire.generation == generation - 1,
               wire.match == previousMatch, version == matchEdit, !away.contains(peer) {
                if lost[peer] != nil { recover(peer) } else { snapshot(for: peer) }
            } else if !isHost, wire.generation == generation + 1, editing, consent, wire.match != nil {
                if case .pulse = wire.message { requestSnapshot() }
                if case .close = wire.message { close(.closed) }
            }
            return
        }
        switch wire.message {
        case .hello(let roster) where isHost && phase == .handshaking:
            guard roster == peers, wire.revision == 0 else { return close(.roster) }
            agreed.insert(peer)
            if agreed == Set(peers) {
                phase = .lobby
                resetVotes()
            }
        case .hello(let roster) where isHost && phase == .lobby && roster == peers:
            sendLobby(to: peer)
        case .lobby(let lobby) where !isHost && !inPlay && wire.revision == revision:
            accept(lobby)
        case let .ready(number, version, value) where isHost && editing:
            guard version == edit, accepts(number, from: peer),
                  wire.revision == revision, !paused else { return sendLobby(to: peer) }
            received[peer] = number
            if value { votes.insert(peer) } else { votes.remove(peer) }
            publishLobby()
        case let .action(number, action) where isHost && inPlay:
            // A failed local send may leave a gap. Revision and ownership still
            // have to match, and each sequence can be consumed only once.
            guard accepts(number, from: peer) else { return }
            received[peer] = number
            guard wire.revision == revision, apply(action, from: peer) else {
                send(.rejected(sequence: number), to: peer)
                return
            }
        case .rejected(let number) where !isHost && inPlay && pending && number == sequence && wire.revision >= revision:
            submitted = nil
            error = .rejected
            requestSnapshot()
        case .leave where isHost:
            depart(peer)
        case .close where !isHost:
            close(.closed)
        case .presence(let available):
            guard wire.presenceRevision > lastPresence[peer, default: 0] else { return }
            lastPresence[peer] = wire.presenceRevision
            if available {
                away.remove(peer)
                if isHost { recover(peer) } else { requestSnapshot() }
            } else {
                away.insert(peer)
                interrupt(peer)
            }
        case let .unavailable(absent, serial) where !isHost:
            guard serial > availability, absent.count <= peers.count, Set(absent).count == absent.count,
                  !absent.contains(host), Set(absent).isSubset(of: peers), wire.revision >= revision else { return }
            availability = serial
            unavailable = Set(absent)
            refreshPhase()
        case let .resync(number, version) where isHost:
            guard !away.contains(peer) || wire.presenceRevision > lastPresence[peer, default: 0] else { return }
            // A timeout abandons the outstanding command. Retire its number
            // before replying, even if the original packet is still in flight.
            if version == edit, wire.revision == revision, accepts(number, from: peer) {
                received[peer] = number
            }
            lastPresence[peer] = wire.presenceRevision
            away.remove(peer)
            if lost[peer] != nil { recover(peer) } else { snapshot(for: peer) }
        case let .pulse(serial, presence):
            lastSeen[peer] = now()
            // Only foreground devices send heartbeats. A new one also covers
            // a missed resume notification on a recovering connection.
            if wire.presenceRevision > lastPresence[peer, default: 0] {
                lastPresence[peer] = wire.presenceRevision
                away.remove(peer)
            }
            if isHost {
                if lost[peer] != nil { recover(peer) }
            } else if wire.revision > revision || lost[peer] != nil || presence > availability ||
                        (editing && serial > lobbyRevision) {
                requestSnapshot(atLeast: wire.revision)
            }
        default: break
        }
    }

    private func accepts(_ number: Int, from peer: String) -> Bool {
        // A sender has one outstanding command. Allow small delivery gaps
        // without letting a bogus large number lock out all later input.
        let last = received[peer, default: 0]
        return number > last && number - last <= 64
    }

    func configure(_ next: RoomConfiguration) {
        guard isHost, editing, next.isValid, next.humans == peers.count,
              next != configuration, !paused else { return }
        configuration = next
        resetVotes()
    }

    func ready(_ value: Bool) {
        guard !isHost, editing, !paused, !pending, isReady != value, peers.count >= 2,
              phase != .completed || canRematch else { return }
        sequence += 1
        submitted = now()
        if value { consent = true }
        send(.ready(sequence: sequence, configuration: edit, value: value), to: host)
    }

    private func resetVotes() {
        votes = [host]
        edit += 1
        received = [:]
        sequence = 0
        submitted = nil
        publishLobby()
    }

    private func publishLobby() {
        lobbyRevision += 1
        for peer in peers where peer != local { sendLobby(to: peer) }
    }

    private func sendLobby(to peer: String) {
        send(.lobby(.init(peers: peers, configuration: configuration, edit: edit, serial: lobbyRevision,
                          ready: peers.filter(votes.contains), acknowledged: received[peer, default: 0])), to: peer)
    }

    private func accept(_ lobby: RoomWire.Lobby) {
        guard lobby.edit >= edit, lobby.serial >= lobbyRevision, lobby.edit <= lobby.serial,
              lobby.ready.count == Set(lobby.ready).count, phase != .completed || lobby.edit > matchEdit else { return }
        if lobby.serial == lobbyRevision {
            // A terminal snapshot can arrive immediately before this reply.
            // Retiring a lost vote changes only its acknowledgement.
            guard lobby.edit == edit, lobby.peers == peers, Set(lobby.ready) == votes,
                  paused || (pending && lobby.acknowledged == sequence) else { return }
        }
        guard lobby.peers == peers.filter(lobby.peers.contains), lobby.peers.contains(local),
              lobby.peers.first == host, lobby.peers.count == lobby.configuration.humans,
              lobby.configuration.isValid, lobby.ready.contains(host), Set(lobby.ready).isSubset(of: lobby.peers),
              lobby.edit > edit || lobby.configuration == configuration,
              matchID != nil || lobby.peers == peers else { return close(.roster) }
        if lobby.edit != edit {
            consent = false
            sequence = 0
            submitted = nil
        } else if lobby.acknowledged == sequence {
            if !lobby.ready.contains(local) { consent = false }
            submitted = nil
        }
        configuration = lobby.configuration
        peers = lobby.peers
        votes = Set(lobby.ready)
        lobbyRevision = lobby.serial
        edit = lobby.edit
        lastSeen[host] = now()
        if phase == .handshaking { phase = .lobby }
        synchronized()
    }
}

// MARK: - Authoritative play

extension RoomController {
    func start() {
        guard canStart else { return }
        do {
            let game = try OnlineTable(configuration: configuration, seeds: seeds())
            begin(UUID())
            publish(game)
            // A fatal send can close the room before the first deal commits.
            if inPlay { preferences.rememberHouseRules(game.configuration.rules) }
        } catch { self.error = .configuration }
    }

    private func begin(_ id: UUID) {
        playing = peers
        replaced = []
        previousMatch = matchID
        matchID = id
        matchConfiguration = configuration
        matchEdit = edit
        generation += 1
        revision = 0
        sequence = 0
        received = [:]
        submitted = nil
        lastRequest = [:]
        requestedRevision = 0
        latest = nil
        phase = .active
    }

    func submit(_ action: GameAction) {
        guard canAct, latest?.view?.legalActions.contains(action) == true else { return }
        if isHost {
            if !apply(action, from: local) { error = .rejected }
        } else {
            sequence += 1
            submitted = now()
            send(.action(sequence: sequence, intention: action), to: host)
        }
    }

    private func apply(_ action: GameAction, from peer: String) -> Bool {
        guard !paused, inPlay, var candidate = table, let actor = candidate.expectedActor,
              owner(actor) == (peer == local ? .localHuman : .remoteHuman(peer)) else { return false }
        do {
            try candidate.play(action, by: actor)
            publish(candidate)
            return true
        } catch { return false }
    }

    private func automaticStep() {
        guard isHost, inPlay, !paused, var candidate = table else { return }
        nextAutomatic = nil
        do {
            if let actor = candidate.expectedActor {
                guard owner(actor) == .computer else { return }
                try candidate.automate()
            } else {
                try candidate.deal()
            }
            publish(candidate)
        } catch { close(.sync) }
    }

    private func publish(_ game: OnlineTable, replacing: Bool = false) {
        table = game
        revision += 1
        do {
            for peer in peers where peer != local && lost[peer] == nil {
                try sendFrame(to: peer, snapshot: replacing)
            }
            guard !mayConnect else { return }
            let packet = try game.update(for: PlayerID(rawValue: 0), snapshot: replacing)
            remainingDelay = nil
            if !game.state.phase.isActive {
                nextAutomatic = nil
            } else if let actor = game.expectedActor {
                nextAutomatic = owner(actor) == .computer ? now() + 0.9 : nil
            } else {
                nextAutomatic = now() + 6
            }
            present(packet, replacing: replacing)
            if !inPlay { prepareRematch() }
        } catch { close(.sync) }
    }

    private func sendFrame(to peer: String, snapshot: Bool) throws {
        guard let table, peers.contains(peer), let index = playing.firstIndex(of: peer) else { return }
        let packet = try table.update(for: PlayerID(rawValue: index), snapshot: snapshot)
        // A departure during rematch voting does not turn a human winner
        // into a bot when another guest recovers the completed game.
        let humans = playing.filter { !replaced.contains($0) }
        send(.frame(.init(peers: humans, edit: matchEdit, packet: packet, snapshot: snapshot,
                          acknowledged: inPlay ? received[peer, default: 0] : 0)), to: peer)
    }

    private func accept(_ frame: RoomWire.Frame, in wire: RoomWire) {
        guard let match = wire.match, wire.revision >= 1, wire.revision < Int.max,
              wire.generation == generation || wire.generation == generation + 1 else { return }
        let fresh = wire.generation > generation
        guard frame.edit == (fresh ? edit : matchEdit) else { return }
        if fresh {
            guard !inPlay, edit > 0, consent, match != matchID, wire.revision == 1 || frame.snapshot else { return }
            if wire.revision == 1 {
                let view = frame.packet.projection
                guard frame.peers == peers, view.roundNumber == 1, view.matchPhase == .playing,
                      view.stake == 1, view.currentTrick.plays.isEmpty, view.completedTricks.isEmpty,
                      view.players.allSatisfy({ $0.strokes == 0 && $0.remainingCardCount == 4 }),
                      frame.snapshot || frame.packet.events == [.roundStarted(number: 1, dealer: view.dealer)]
                else { return close(.sync) }
            }
        } else {
            guard matchID == match, wire.revision >= revision, wire.revision != revision || frame.snapshot,
                  inPlay || frame.snapshot && wire.revision == revision else { return }
            if !frame.snapshot && (wire.revision != revision + 1 || syncing != nil || lost[host] != nil) {
                return requestSnapshot(atLeast: wire.revision)
            }
            guard wire.revision >= requestedRevision else { return }
        }
        let order = fresh ? peers : playing
        let humans = fresh ? peers : order.filter { !replaced.contains($0) }
        if !fresh && wire.revision == revision {
            guard paused, frame.peers == humans, let latest, latest.view == frame.packet.projection.view,
                  latest.statistics == (frame.packet.statistics ?? LocalStatistics()) else { return }
        }
        guard frame.peers == humans.filter(frame.peers.contains), frame.peers.contains(local),
              frame.peers.first == host, let index = order.firstIndex(of: local),
              let settings = fresh ? configuration : matchConfiguration,
              !frame.snapshot || frame.packet.events.isEmpty,
              frame.packet.valid(for: PlayerID(rawValue: index), configuration: settings) else { return close(.sync) }
        let finishing = (fresh || inPlay) && !frame.packet.projection.matchPhase.isActive
        if fresh { begin(match) }
        // An unsolicited same-position recovery is not an acknowledgement.
        // A terminal snapshot also cannot acknowledge a subsequent lobby vote.
        if wire.revision > revision || (inPlay && frame.acknowledged == sequence) {
            submitted = nil
        }
        revision = wire.revision
        if fresh || inPlay {
            replaced.formUnion(Set(playing).subtracting(frame.peers))
            peers = frame.peers
        }
        lastSeen[host] = now()
        if frame.snapshot { synchronized() }
        present(frame.packet, replacing: frame.snapshot)
        if finishing {
            votes = [host]
            consent = false
        }
    }

    private func present(_ packet: TablePacket, replacing: Bool) {
        guard let settings = matchConfiguration else { return }
        let update = packet.update(configuration: settings)
        latest = update
        refreshPhase()
        if packet.statistics != nil { saveResult() }
        onUpdate?(update, replacing)
    }

    func saveResult() {
        guard phase == .completed, let matchID, let latest, let view = latest.view else { return }
        do {
            try statistics.commit(matchID: matchID, player: view.player,
                                  phase: view.matchPhase, statistics: latest.statistics)
            hasUnsavedResult = false
            if error == .statistics { error = nil }
        } catch {
            hasUnsavedResult = true
            self.error = .statistics
        }
    }

    private func prepareRematch() {
        if configuration.humans == configuration.total { configuration.difficulty = .medium }
        configuration.humans = peers.count
        if peers.count >= 2 { resetVotes() }
        else { votes = [host] }
    }
}

// MARK: - Interruption and recovery

extension RoomController {
    private var paused: Bool {
        backgrounded != nil || !lost.isEmpty || !unavailable.isEmpty || syncing != nil
    }

    private func refreshPhase() {
        guard !mayConnect, let view = latest?.view else { return }
        // Time disconnected should not consume the reading interval or
        // allow a bot to play as soon as a recovery snapshot arrives.
        if paused, let nextAutomatic {
            remainingDelay = max(0, nextAutomatic - now())
            self.nextAutomatic = nil
        } else if !paused, let remainingDelay {
            nextAutomatic = now() + remainingDelay
            self.remainingDelay = nil
        }
        if !view.matchPhase.isActive { phase = .completed }
        else if syncing != nil || lost[host] != nil { phase = .reconnecting }
        else if paused { phase = .interrupted }
        else { phase = view.isOnlineSpectator ? .spectating : .active }
    }

    func background() {
        guard !mayConnect, backgrounded == nil else { return }
        backgrounded = now()
        presenceRevision += 1
        if !peers.isEmpty && phase != .handshaking {
            if isHost { broadcast(.presence(false)) } else { send(.presence(false), to: host) }
            refreshPhase()
        }
    }

    func foreground() {
        guard let since = backgrounded else { return }
        backgrounded = nil
        presenceRevision += 1
        guard !mayConnect, phase != .authenticating else { return }
        guard transport.verifyIdentity() else { return close(.authentication) }
        guard !peers.isEmpty, phase != .handshaking else { return tick() }
        guard now() - since < Self.grace else { return close(.interrupted) }
        if isHost {
            // Require a reply from each still-seated guest before resuming.
            for peer in peers where peer != local { interrupt(peer) }
            broadcast(.presence(true))
            if let table, let packet = try? table.update(for: PlayerID(rawValue: 0), snapshot: true) {
                present(packet, replacing: true)
            }
        } else {
            send(.presence(true), to: host)
            requestSnapshot()
        }
        refreshPhase()
    }

    private func interrupt(_ peer: String) {
        guard !mayConnect, lost[peer] == nil else { return }
        if phase == .handshaking { return close(.formation) }
        lost[peer] = now()
        if isHost {
            unavailable.insert(peer)
            announceAvailability()
        }
        refreshPhase()
    }

    private func announceAvailability() {
        availability += 1
        for peer in peers where peer != local && lost[peer] == nil {
            send(.unavailable(unavailable.sorted(), serial: availability), to: peer)
        }
    }

    private func recover(_ peer: String) {
        guard !disconnected.contains(peer), !away.contains(peer), peers.contains(peer), backgrounded == nil,
              let since = lost[peer] else { return }
        guard now() - since < Self.grace else { return depart(peer) }
        lost[peer] = nil
        lastSeen[peer] = now()
        unavailable.remove(peer)
        lastRequest[peer] = nil
        snapshot(for: peer)
        // Incoming pulses alone cannot prove that the private return path
        // works. A failed recovery send keeps the original grace deadline.
        if lost[peer] != nil { lost[peer] = since }
        announceAvailability()
        refreshPhase()
    }

    private func depart(_ peer: String) {
        guard isHost, peer != local, let index = peers.firstIndex(of: peer) else { return }
        guard matchID != nil else {
            broadcast(.close)
            return close(.formation)
        }
        peers.remove(at: index)
        away.remove(peer)
        lost[peer] = nil
        disconnected.remove(peer)
        unavailable.remove(peer)
        votes.remove(peer)
        if inPlay, let seat = playing.firstIndex(of: peer), var game = table {
            // Ownership changes in place, even in the middle of a response queue.
            replaced.insert(peer)
            game.replace(PlayerID(rawValue: seat))
            publish(game, replacing: true)
        } else {
            prepareRematch()
        }
        announceAvailability()
        refreshPhase()
    }

    private func requestSnapshot(atLeast minimum: Int = 0) {
        guard !isHost, !mayConnect, backgrounded == nil, !disconnected.contains(host) else { return }
        if let since = lost[host], now() - since >= Self.grace { return close(.hostLost) }
        requestedRevision = max(requestedRevision, minimum)
        if syncing == nil { syncing = now() }
        refreshPhase()
        guard now() - (lastRequest[host] ?? -.infinity) >= 1 else { return }
        lastRequest[host] = now()
        send(.resync(sequence: pending ? sequence : 0, edit: edit), to: host)
    }

    private func snapshot(for peer: String) {
        guard peers.contains(peer), lost[peer] == nil, backgrounded == nil,
              now() - (lastRequest[peer] ?? -.infinity) >= 0.5 else { return }
        lastRequest[peer] = now()
        do {
            if table != nil { try sendFrame(to: peer, snapshot: true) }
            if editing { sendLobby(to: peer) }
            send(.unavailable(unavailable.sorted(), serial: availability), to: peer)
        } catch { close(.sync) }
    }

    private func synchronized() {
        guard !away.contains(host) else { return }
        syncing = nil
        requestedRevision = 0
        lost[host] = nil
        lastSeen[host] = now()
        refreshPhase()
    }

    /// The live clock takes at most one automatic step per tick. The same
    /// deadlines can be advanced without sleeping in transport tests.
    func tick() {
        guard !mayConnect, backgrounded == nil else { return }
        let time = now()
        if peers.isEmpty || phase == .handshaking {
            if phase == .handshaking && !isHost && time - lastPulse >= 3 {
                lastPulse = time
                send(.hello(peers), to: host)
            }
            if time - started >= (phase == .handshaking ? 15 : 120) { close(.timeout) }
            return
        }
        guard transport.verifyIdentity() else { return close(.authentication) }
        for peer in peers where peer != local && (isHost || peer == host) {
            if let since = lost[peer] {
                if time - since >= Self.grace {
                    if isHost { depart(peer) } else { return close(.hostLost) }
                }
            } else if time - (lastSeen[peer] ?? started) >= 9 {
                interrupt(peer)
            }
        }
        guard !mayConnect else { return }
        if time - lastPulse >= 3 {
            lastPulse = time
            let pulse = RoomWire.Message.pulse(lobby: lobbyRevision, availability: availability)
            if isHost { broadcast(pulse) } else { send(pulse, to: host) }
        }
        if let syncing, time - syncing >= Self.grace {
            close(.sync)
        } else if syncing != nil || submitted.map({ time - $0 >= 5 }) == true {
            requestSnapshot()
        } else if let nextAutomatic, nextAutomatic <= time {
            automaticStep()
        }
    }
}
