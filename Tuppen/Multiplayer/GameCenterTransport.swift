import Foundation
import GameKit
import UIKit

/// One private Game Center request at a time. Nothing touches GameKit until
/// the player explicitly creates or joins a room.
@MainActor
final class GameCenterTransport: RoomTransport {
    private var request: GameCenterRequest?
    private var receive: (@MainActor @Sendable (RoomSignal) -> Void)?
    private weak var signIn: UIViewController?
    private var authenticationObserver: NSObjectProtocol?
    private var account: String?
    private var matching: Task<Void, Never>?
    private var match: GKMatch?
    private var delegate: GameCenterDelegate?
    private var delivery: Task<Void, Never>?
    private var peers: [String: String] = [:]
    private var connected: Set<String> = []
    private var earlyPackets: [(Data, String)] = []

    isolated deinit { cancel() }

    func connect(code: RoomCode, creator: Bool, receive: @escaping @MainActor @Sendable (RoomSignal) -> Void) {
        cancel()
        let request = GameCenterRequest(code: code, creator: creator)
        self.request = request
        self.receive = receive
        let attempt = request.peer
        authenticationObserver = NotificationCenter.default.addObserver(
            forName: .GKPlayerAuthenticationDidChangeNotificationName, object: nil, queue: nil
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, self.request?.peer == attempt, self.account != nil else { return }
                if !self.verifyIdentity() { self.fail(.authentication) }
            }
        }
        // Even a previously signed-in player receives a completion callback.
        // A cached isAuthenticated flag cannot approve a new search on its own.
        GKLocalPlayer.local.authenticateHandler = { @Sendable [weak self] controller, error in
            DispatchQueue.main.async {
                guard let self, self.request?.peer == attempt else { return }
                self.authenticate(controller, error: error)
            }
        }
    }

    func verifyIdentity() -> Bool {
        guard let account else { return false }
        let local = GKLocalPlayer.local
        return local.isAuthenticated && !local.isMultiplayerGamingRestricted && account == local.gamePlayerID
    }

    func send(_ data: Data, to peer: String) throws {
        guard verifyIdentity() else { throw RoomError.authentication }
        guard !data.isEmpty, data.count <= RoomWire.limit else { throw RoomError.rejected }
        guard let match, connected.contains(peer),
              let player = match.players.first(where: { peers[$0.gamePlayerID] == peer })
        else { throw RoomError.interrupted }
        do {
            try match.send(data, to: [player], dataMode: .reliable)
        } catch {
            // A failed send can precede the delegate's disconnect callback.
            // Keep the live match available for the controller's recovery window.
            let reason = Self.failure(error, fallback: .interrupted)
            if reason == .timeout || reason == .unavailable { throw RoomError.interrupted }
            throw reason
        }
    }

    func cancel() {
        guard request != nil else { return }
        request = nil
        receive = nil
        if let authenticationObserver { NotificationCenter.default.removeObserver(authenticationObserver) }
        authenticationObserver = nil
        GKLocalPlayer.local.authenticateHandler = nil
        signIn?.dismiss(animated: true)
        signIn = nil
        matching?.cancel()
        matching = nil
        if account != nil && peers.isEmpty { GKMatchmaker.shared().cancel() }
        account = nil
        match?.delegate = nil
        match?.disconnect()
        match = nil
        delivery?.cancel()
        delivery = nil
        delegate = nil
        peers.removeAll()
        connected.removeAll()
        earlyPackets.removeAll()
    }

    private func fail(_ error: RoomError) {
        let notify = receive
        cancel()
        notify?(.failed(error))
    }

    private func authenticate(_ controller: UIViewController?, error: Error?) {
        guard let request else { return }
        if let controller {
            guard account == nil else { return fail(.authentication) }
            guard signIn !== controller else { return }
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard var presenter = scenes.first(where: { $0.activationState == .foregroundActive })?
                .keyWindow?.rootViewController else { return fail(.unavailable) }
            while let next = presenter.presentedViewController { presenter = next }
            guard !presenter.isBeingDismissed else { return fail(.unavailable) }
            signIn = controller
            presenter.present(controller, animated: true)
            return
        }
        let local = GKLocalPlayer.local
        let authenticated = local.isAuthenticated
        do {
            let verified = try Self.authenticatedAccount(
                authenticated ? local.gamePlayerID : nil,
                restricted: authenticated && local.isMultiplayerGamingRestricted, previous: account, error: error
            )
            // Foregrounding may deliver another success for the same account.
            guard account == nil else { return }
            account = verified
        } catch {
            return fail(error)
        }
        let attempt = request.peer
        matching = Task { [weak self] in
            guard !Task.isCancelled, self?.request?.peer == attempt else { return }
            guard self?.verifyIdentity() == true else {
                self?.fail(.authentication)
                return
            }
            do {
                let match = try await GKMatchmaker.shared().findMatch(for: request.makeRequest())
                // A cancelled search may still produce a live match well into a retry.
                guard let self, self.request?.peer == attempt else {
                    match.disconnect()
                    return
                }
                self.attach(match, attempt: attempt)
            } catch {
                guard self?.request?.peer == attempt else { return }
                self?.fail(Self.failure(error, fallback: .formation))
            }
        }
        receive?(.searching)
    }

    static func authenticatedAccount(
        _ id: String?, restricted: Bool, previous: String?, error: Error?
    ) throws(RoomError) -> String {
        if let error { throw failure(error, fallback: .authentication) }
        guard let id, !id.isEmpty, previous == nil || previous == id else { throw .authentication }
        guard !restricted else { throw .restricted }
        return id
    }

    private func attach(_ match: GKMatch, attempt: String) {
        self.match = match
        guard verifyIdentity() else { return fail(.authentication) }
        let (stream, continuation) = AsyncStream<GameCenterEvent>.makeStream(bufferingPolicy: .bufferingOldest(64))
        let delegate = GameCenterDelegate(continuation)
        self.delegate = delegate
        match.delegate = delegate
        delivery = Task { [weak self] in
            for await event in stream {
                guard self?.request?.peer == attempt else { return }
                self?.handle(event)
            }
            if self?.request?.peer == attempt { self?.fail(.interrupted) }
        }
        receive?(.connecting)
        finishFormation()
    }

    private func finishFormation() {
        guard let match, let request, peers.isEmpty, match.expectedPlayerCount == 0 else { return }
        guard verifyIdentity() else { return fail(.authentication) }
        let players = match.players
        let properties = match.playerProperties
        do {
            let roster = try request.roster(local: match.properties, others: players.map { properties?[$0] })
            var names = [request.peer: GKLocalPlayer.local.displayName]
            var bindings: [String: String] = [:]
            for (player, key) in zip(players, roster.remotes) {
                let id = player.gamePlayerID
                guard player.guestIdentifier == nil, !id.isEmpty, id != account, bindings[id] == nil else { return fail(.roster) }
                bindings[id] = key
                names[key] = player.displayName
            }
            peers = bindings
            connected = Set(roster.remotes)
            GKMatchmaker.shared().finishMatchmaking(for: match)
            receive?(.connected(local: request.peer, names: names, creator: roster.creator))
            for (data, id) in earlyPackets where self.request?.peer == request.peer {
                handle(.packet(data, id))
            }
            earlyPackets.removeAll()
        } catch {
            fail(error as? RoomError ?? .formation)
        }
    }

    private func handle(_ event: GameCenterEvent) {
        guard verifyIdentity() else { return fail(.authentication) }
        switch event {
        case .packet(let data, let id):
            // A faster device may send its hello before our last connection callback.
            if peers.isEmpty {
                guard earlyPackets.count < 16 else { return fail(.formation) }
                earlyPackets.append((data, id))
            } else if let peer = peers[id], connected.contains(peer) {
                // Use the delegate's event order so a final leave message survives
                // the sender disappearing from GKMatch.players immediately after it.
                receive?(.data(data, from: peer))
            }
        case .link(let id, let isConnected):
            guard !peers.isEmpty else {
                if isConnected { finishFormation() } else { fail(.formation) }
                return
            }
            guard let peer = peers[id] else { return fail(.roster) }
            guard connected.contains(peer) != isConnected else { return }
            if isConnected { connected.insert(peer) } else { connected.remove(peer) }
            receive?(.link(peer, connected: isConnected))
        case .failed(let error):
            fail(Self.failure(error, fallback: .interrupted))
        }
    }

    static func failure(_ error: Error?, fallback: RoomError) -> RoomError {
        guard let error else { return fallback }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain { return .unavailable }
        guard nsError.domain == GKErrorDomain else { return fallback }
        switch GKError.Code(rawValue: nsError.code) {
        case .cancelled, .userDenied: return .cancelled
        case .underage, .parentalControlsBlocked, .notAuthorized, .lockdownMode: return .restricted
        case .notAuthenticated, .invalidCredentials: return .authentication
        case .matchRequestInvalid, .invalidParameter, .gameUnrecognized, .appUnlisted: return .configuration
        case .connectionTimeout: return .timeout
        case .communicationsFailure, .notSupported: return .unavailable
        default: return fallback
        }
    }
}

private enum GameCenterEvent: Sendable {
    case packet(Data, String)
    case link(String, Bool)
    case failed(Error?)
}

/// Serialize callbacks through a bounded stream. If the consumer falls behind,
/// close the connection rather than silently dropping a reliable message.
private final class GameCenterDelegate: NSObject, GKMatchDelegate {
    private let events: AsyncStream<GameCenterEvent>.Continuation

    init(_ events: AsyncStream<GameCenterEvent>.Continuation) {
        self.events = events
    }

    private func forward(_ event: GameCenterEvent) {
        if case .dropped = events.yield(event) { events.finish() }
    }

    func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        guard !data.isEmpty, data.count <= RoomWire.limit else { return }
        forward(.packet(data, player.gamePlayerID))
    }

    func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        guard state == .connected || state == .disconnected else { return }
        forward(.link(player.gamePlayerID, state == .connected))
    }

    func match(_ match: GKMatch, didFailWithError error: Error?) {
        forward(.failed(error))
    }
}
