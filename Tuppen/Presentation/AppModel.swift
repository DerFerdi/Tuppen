import Foundation
import Observation
import OSLog

enum AppScreen: Hashable {
    case game, tutorial, statistics, settings
}

enum AppFailure: Equatable {
    case restore, save, reset
}

/// Main-actor state is presentation only. The actor-owned driver performs each
/// disk transaction and returns restricted, immutable data for rendering.
@MainActor @Observable
final class AppModel {
    let preferences: AppPreferences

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
        announcements: any TableAnnouncements = NativeTableAnnouncements()
    ) {
        self.preferences = preferences
        self.driver = driver
        self.clock = clock
        self.effects = effects
        self.announcements = announcements
    }

    var view: PlayerView? { snapshot?.view }
    var statistics: LocalStatistics { snapshot?.statistics ?? LocalStatistics() }
    var hasActiveMatch: Bool { view?.matchPhase.isActive == true }
    /// Dismissing the alert does not discard the failed load's recovery action.
    var canRetryRestore: Bool { hasLoaded && snapshot == nil && !isBusy }
    var canKnock: Bool { canSubmit(.knock) }
    var isSkippingToResult: Bool { skipRequest != nil }
    var canSkipToResult: Bool { canPresent && isEliminatedSpectator && !isSkippingToResult && failure == nil }

    private var isEliminatedSpectator: Bool {
        guard let view, view.matchPhase.isActive else { return false }
        if case .awaitingEightCardDeal(let participants) = view.matchPhase,
           participants.contains(view.player) { return false }
        if view.isEightCardRule,
           view.players.contains(where: { $0.id == view.player && $0.isParticipating }) { return false }
        return view.players.first(where: { $0.id == view.player })?.status == .eliminated
    }

    func canSubmit(_ action: GameAction) -> Bool {
        !isBusy && view?.legalActions.contains(action) == true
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
        guard !isSkippingToResult else { return }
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
        guard !isBusy, !isSkippingToResult || command == .skipToResult else { return }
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
                try await speak(GameStrings(locale: presentationLocale).actionPrompt(in: view))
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

    private var canPresent: Bool { path.last == .game && sceneIsActive && !isShowingMatchInformation }

    private func present(_ update: SessionUpdate, skipping: Bool = false) async throws {
        // Publish authority immediately after the save, then reveal its public
        // consequences. Controls remain gated until the whole sequence settles.
        snapshot = update
        guard canPresent, !Task.isCancelled else { settle(); return }
        if skipping {
            // Keep the last table still while the session saves every step.
            // Only the real terminal result replaces it; intermediate events
            // produce no animation, sound, haptic, or VoiceOver announcement.
            if let view = update.view, !view.matchPhase.isActive {
                settle()
                try await speak(GameStrings(locale: presentationLocale).matchResult(in: view))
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
            try await speak(GameStrings(locale: presentationLocale).notice(notice, in: beat.frame.view))
            return
        }
        guard let event = beat.announcement else { return }
        try await speak(GameStrings(locale: presentationLocale).announcement(event, in: beat.frame.view))
    }

    private func speak(_ message: String) async throws {
        guard voiceOverEnabled, canPresent, !message.isEmpty else { return }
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
