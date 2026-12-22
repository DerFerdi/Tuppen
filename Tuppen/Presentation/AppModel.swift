import Foundation
import Observation
import OSLog

enum AppScreen: Hashable {
    case game, friends, tutorial, statistics, settings
}

enum AppFailure: Equatable {
    case restore, save, reset
}

/// Offline and room tables have separate instances. Both render restricted
/// updates, but only the offline instance may invoke the checkpoint driver.
@MainActor @Observable
final class AppModel {
    let preferences: AppPreferences
    let onlineStatistics: OnlineStatisticsStore
    let room: RoomController?
    var confirmingDeparture = false
    var showingRematch = false
    @ObservationIgnored private var queuedUpdates: [SessionUpdate] = []

    var path: [AppScreen] = [] {
        didSet {
            navigationIntent = UUID()
            isChoosingNewMatch = false
            if path.last != .game { cancelPresentation() }
        }
    }
    var sceneIsActive = true {
        didSet { if !sceneIsActive { cancelPresentation() } }
    }
    var reduceMotion = false
    var voiceOverEnabled = false {
        didSet { if !voiceOverEnabled { announcements.stop() } }
    }
    var presentationLocale = Locale(identifier: "en")
    var soundEnabled = true
    var hapticsEnabled = true
    // A draft for the next match only. Continue always uses the saved session.
    var newMatchBotCount: BotCount = .two
    var newMatchDifficulty: BotDifficulty = .medium
    var newMatchHouseRules: HouseRules = .standard
    var isShowingMatchInformation = false {
        didSet { if isShowingMatchInformation { cancelPresentation() } }
    }
    var isChoosingNewMatch = false
    private(set) var snapshot: SessionUpdate?
    private(set) var table: TablePresentation?
    private(set) var presentedRoundChanges: [StrokeChange] = []
    private(set) var isBusy = false
    private(set) var hasLoaded = false
    private(set) var failure: AppFailure?
    private(set) var automaticWorkFailed = false
    private var skipRequest: UUID?

    private let driver: SessionDriver
    private let clock: any TableClock
    private let effects: any TableEffects
    private let announcements: any TableAnnouncements
    @ObservationIgnored private var retryCommand: Command?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var navigationIntent = UUID()
    private static let logger = Logger(subsystem: "com.DerFerdi.Tuppen", category: "Session")

    private enum Command: Equatable {
        case load, newMatch(BotCount, BotDifficulty, HouseRules), submit(GameAction), nextRound, resume, reset, skipToResult
    }

    init(
        preferences: AppPreferences,
        driver: SessionDriver = SessionDriver(), clock: any TableClock = ContinuousTableClock(),
        effects: any TableEffects = NativeTableEffects(),
        announcements: any TableAnnouncements = NativeTableAnnouncements(),
        onlineStatistics: OnlineStatisticsStore = OnlineStatisticsStore(),
        room: RoomController? = nil
    ) {
        self.preferences = preferences
        self.onlineStatistics = onlineStatistics
        self.room = room
        self.driver = driver
        self.clock = clock
        self.effects = effects
        self.announcements = announcements
        room?.onUpdate = { [weak self] update, replace in
            self?.receive(update, replacing: replace)
        }
    }

    var view: PlayerView? { snapshot?.view }
    var statistics: LocalStatistics { snapshot?.statistics ?? LocalStatistics() }
    var hasActiveMatch: Bool { view?.matchPhase.isActive == true }
    /// Dismissing the alert does not discard the failed load's recovery action.
    var canRetryRestore: Bool { hasLoaded && snapshot == nil && !isBusy }
    var canKnock: Bool { canSubmit(.knock) }
    var isSkippingToResult: Bool { skipRequest != nil }
    var canSkipToResult: Bool { room == nil && canPresent && isEliminatedSpectator && !isSkippingToResult && failure == nil }

    var tableStrings: GameStrings {
        GameStrings(locale: preferences.locale, seats: room?.playingSeats)
    }

    var awaitingAuthority: Bool {
        guard let room else { return false }
        return room.pending || room.isInterrupted
    }

    private var spokenStrings: GameStrings {
        GameStrings(locale: presentationLocale, seats: room?.playingSeats)
    }

    private var isEliminatedSpectator: Bool {
        guard let view, view.matchPhase.isActive else { return false }
        if case .awaitingEightCardDeal(let participants) = view.matchPhase,
           participants.contains(view.player) { return false }
        if view.isEightCardRule,
           view.players.contains(where: { $0.id == view.player && $0.isParticipating }) { return false }
        return view.players.first(where: { $0.id == view.player })?.status == .eliminated
    }

    func canSubmit(_ action: GameAction) -> Bool {
        guard !isBusy, view?.legalActions.contains(action) == true else { return false }
        guard let room else { return true }
        return canPresent && !confirmingDeparture && room.canAct && !room.pending && room.localPlayer == view?.player
    }

    func load() async {
        guard !hasLoaded else { return }
        await perform(.load)
    }

    func retryRestore() async {
        guard canRetryRestore else { return }
        await perform(.load)
    }

    func chooseNewMatch() {
        guard hasLoaded, !isBusy else { return }
        newMatchBotCount = .two
        newMatchDifficulty = .medium
        newMatchHouseRules = preferences.rememberedHouseRules ?? .standard
        isChoosingNewMatch = true
    }

    func newMatch() async {
        guard !isBusy else { return }
        isChoosingNewMatch = false
        // Capture the confirmed choice in the command so a failed save retries
        // that configuration even if the draft selection later changes.
        await perform(.newMatch(newMatchBotCount, newMatchDifficulty, newMatchHouseRules))
    }
    func submit(_ action: GameAction) async {
        guard canSubmit(action) else { return }
        if let room {
            room.submit(action)
            return
        }
        await perform(.submit(action))
    }
    func nextRound() async { await perform(.nextRound) }
    func skipToResult() async {
        guard canSkipToResult else { return }
        // Reserve the handoff before awaiting cancelled work. A rapid second
        // tap or foreground callback must not start another progression task.
        let request = UUID()
        skipRequest = request
        defer { if skipRequest == request { skipRequest = nil } }
        work?.cancel()
        effects.stop()
        announcements.stop()
        if let work { await work.value }
        guard skipRequest == request, canPresent else { return }
        // An in-flight save is allowed to finish, including reporting failure.
        // Never turn the handoff into an implicit retry of a failed transaction.
        if failure != nil {
            retryCommand = .skipToResult
            automaticWorkFailed = true
            return
        }
        settle()
        guard isEliminatedSpectator else { return }
        await perform(.skipToResult)
    }

    func resume() async {
        guard room == nil, !isSkippingToResult else { return }
        // A quick foreground/navigation return can race the cancelled task's
        // cleanup. Wait for its one in-flight transaction before resuming.
        if let work {
            guard work.isCancelled else { return }
            await work.value
        }
        guard !isSkippingToResult, hasLoaded, snapshot != nil, path.last == .game,
              failure == nil, !automaticWorkFailed else { return }
        await perform(.resume)
    }
    func resetStatistics() async { await perform(.reset) }
    func dismissFailure() { failure = nil }

    func retry() async {
        guard let retryCommand else { return }
        if retryCommand == .skipToResult {
            failure = nil
            await skipToResult()
            return
        }
        await perform(retryCommand)
    }

    private func perform(_ command: Command) async {
        guard room == nil, !isBusy, !isSkippingToResult || command == .skipToResult else { return }
        isBusy = true
        failure = nil
        automaticWorkFailed = false
        let navigationRequest = navigationIntent
        let task = Task {
            await run(command, navigationRequest: navigationRequest)
            work = nil
            isBusy = false
        }
        work = task
        await task.value
    }

    private func run(_ command: Command, navigationRequest: UUID) async {
        let skipsPresentation = command == .skipToResult
        var retry = command
        do {
            switch command {
            case .load:
                snapshot = try await driver.load()
                // Upgrade from 1.1.0 using only a validated match, including a
                // completed one. A failed restore can still supply rules on Retry.
                if let rules = view?.houseRules, preferences.rememberedHouseRules == nil {
                    preferences.rememberHouseRules(rules)
                }
                hasLoaded = true
                settle()
            case .newMatch(let botCount, let difficulty, let houseRules):
                let update = try await driver.newMatch(botCount: botCount, difficulty: difficulty, houseRules: houseRules)
                retryCommand = nil
                if let rules = update.view?.houseRules { preferences.rememberHouseRules(rules) }
                // A completed save remains authoritative even after leaving.
                // Only the still-current navigation request may open the table.
                if navigationRequest == navigationIntent, !Task.isCancelled { path = [.game] }
                retry = .resume
                try await present(update)
            case .submit(let action):
                let update = try await driver.submit(action)
                retry = .resume
                try await present(update)
            case .nextRound:
                let update = try await driver.nextRound()
                retry = .resume
                try await present(update)
            case .reset:
                snapshot = try await driver.resetStatistics()
                settle()
                return
            case .resume, .skipToResult: break
            }
            retry = skipsPresentation ? .skipToResult : .resume
            while canPresent, !Task.isCancelled, let view {
                guard view.matchPhase.isActive else { break }
                if skipsPresentation {
                    // Cooperate with navigation/background cancellation between
                    // transactions without imposing a limit on valid gameplay.
                    await Task.yield()
                    try Task.checkCancellation()
                    guard canPresent else { throw CancellationError() }
                }
                if case .awaitingEightCardDeal(let participants) = view.matchPhase {
                    // A participant acknowledges the scored round before the tiebreak deal.
                    if participants.contains(view.player) { break }
                    try await present(driver.nextRound(), skipping: skipsPresentation)
                    continue
                }
                if case .finished = view.roundPhase {
                    // An eliminated spectator has no meaningful round decision.
                    // Keep the result readable, then finish the remaining match.
                    guard view.matchPhase == .playing,
                          view.players.first(where: { $0.id == view.player })?.status == .eliminated else { break }
                    if !skipsPresentation { try await pause(.spectatorRound) }
                    try await present(driver.nextRound(), skipping: skipsPresentation)
                    continue
                }
                let player: PlayerID?
                let delay: TablePause
                switch view.roundPhase {
                case .playing(let turn): player = turn.player; delay = .thinking
                case .awaitingResponses(let pending): player = pending.expectedResponder; delay = .responseThinking
                case .awaitingPovertyResponses(let pending): player = pending.expectedResponder; delay = .responseThinking
                case .awaitingFourPicturesChallenges(let pending): player = pending.expectedResponder; delay = .responseThinking
                case .finished: player = nil; delay = .thinking
                }
                guard let player, player != view.player else { break }
                if !skipsPresentation {
                    table?.thinkingPlayer = player
                    try await pause(delay)
                }
                guard let update = try await driver.advance() else { break }
                try await present(update, skipping: skipsPresentation)
            }
            if canPresent, let view, !view.legalActions.isEmpty {
                try await speak(spokenStrings.actionPrompt(in: view))
            }
        } catch is CancellationError {
            // Cancellation discards choreography, never the committed state.
            // Resume starts from that checkpoint and cannot repeat its effects.
            settle()
        } catch {
            if case .load = command { hasLoaded = true }
            settle()
            report(error, command: retry)
        }
    }

    private var canPresent: Bool { (room != nil || path.last == .game) && sceneIsActive && !isShowingMatchInformation }

    private func present(_ update: SessionUpdate, skipping: Bool = false) async throws {
        // A cancelled room animation may have been superseded by recovery.
        // Offline work still has to publish its committed save on cancellation.
        if room != nil { try Task.checkCancellation() }
        snapshot = update
        guard canPresent, !Task.isCancelled else { settle(); return }
        if skipping {
            // Keep the last table still while the session saves every step.
            // Only the real terminal result replaces it; intermediate events
            // produce no animation, sound, haptic, or VoiceOver announcement.
            if let view = update.view, !view.matchPhase.isActive {
                settle()
                try await speak(spokenStrings.matchResult(in: view))
            }
            return
        }
        presentedRoundChanges = update.roundChanges
        let beats = TableTimeline.beats(for: update, after: table)
        if beats.isEmpty { settle(); return }
        for beat in beats {
            try Task.checkCancellation()
            guard canPresent else { throw CancellationError() }
            table = beat.frame
            if let effect = beat.effect { effects.play(effect, sound: soundEnabled, haptics: hapticsEnabled) }
            // Speech and the existing visual beat run together. Neither the
            // next frame nor the next bot action can overtake the announcement.
            async let speech: Void = speak(beat)
            if let delay = beat.pause { try await pause(delay) }
            try await speech
        }
    }

    private func speak(_ beat: TableBeat) async throws {
        if beat.announcesNotice, let notice = beat.frame.notice {
            try await speak(spokenStrings.notice(notice, in: beat.frame.view))
            return
        }
        guard let event = beat.announcement else { return }
        try await speak(spokenStrings.announcement(event, in: beat.frame.view))
    }

    private func speak(_ message: String) async throws {
        guard !Task.isCancelled, voiceOverEnabled, canPresent, !message.isEmpty else { return }
        try await announcements.announce(message, locale: presentationLocale)
        try Task.checkCancellation()
    }

    private func pause(_ delay: TablePause) async throws {
        try Task.checkCancellation()
        guard canPresent else { throw CancellationError() }
        try await clock.wait(for: TablePacing.duration(delay, reduceMotion: reduceMotion))
        try Task.checkCancellation()
        guard canPresent else { throw CancellationError() }
    }

    private func settle() {
        table = view.map(TablePresentation.init)
        presentedRoundChanges = snapshot?.roundChanges ?? []
    }

    private func cancelPresentation() {
        skipRequest = nil
        work?.cancel()
        if room != nil {
            if let last = queuedUpdates.last { snapshot = last }
            queuedUpdates.removeAll()
            work = nil
            isBusy = false
        }
        effects.stop()
        announcements.stop()
        settle()
    }

    private func report(_ error: Error, command: Command) {
        retryCommand = command
        if command == .resume || command == .skipToResult { automaticWorkFailed = true }
        switch command {
        case .load: failure = .restore
        case .reset: failure = .reset
        default: failure = .save
        }
        #if DEBUG
        Self.logger.error("Session operation failed: \(String(describing: error), privacy: .public)")
        #endif
    }
}

extension AppModel {
    /// The room has already checked identity and revision order. Network delivery
    /// never waits for a card animation or a VoiceOver utterance to finish.
    func receive(_ update: SessionUpdate, replacing: Bool) {
        guard room != nil else { return }
        if update.view?.matchPhase.isActive == true, showingRematch {
            clearRoomTable()
        }
        // Other players can act while the information sheet is open. Return
        // to the table so a public reveal or mandatory response stays visible.
        if isShowingMatchInformation { isShowingMatchInformation = false }
        // A recovery snapshot supersedes every outstanding frame. Also collapse
        // a long backlog (for example during speech) to the latest legal position.
        if replacing || !canPresent || queuedUpdates.count >= 24 {
            cancelPresentation()
            snapshot = update
            settle()
            return
        }
        queuedUpdates.append(update)
        guard work == nil else { return }
        isBusy = true
        work = Task {
            do {
                while !queuedUpdates.isEmpty {
                    try Task.checkCancellation()
                    try await present(queuedUpdates.removeFirst())
                    try Task.checkCancellation()
                    if !queuedUpdates.isEmpty, let view, view.matchPhase.isActive, case .finished = view.roundPhase {
                        // The host's reading interval can elapse during local
                        // speech. Leave the recap on screen before the next deal.
                        try await pause(.spectatorRound)
                    }
                    if queuedUpdates.isEmpty, let view, room?.canAct == true, !view.legalActions.isEmpty {
                        try await speak(spokenStrings.actionPrompt(in: view))
                    }
                }
            } catch {
                // Cancellation already installed the newer frame. A failed
                // clock or announcement can safely skip to the newest update.
                if !Task.isCancelled { cancelPresentation() }
                return
            }
            guard !Task.isCancelled else { return }
            work = nil
            isBusy = false
        }
    }

    func clearRoomTable() {
        guard room != nil else { return }
        cancelPresentation()
        snapshot = nil
        settle()
        showingRematch = false
        confirmingDeparture = false
        isShowingMatchInformation = false
    }
}
