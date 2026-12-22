import SwiftUI

/// The room owns a transient table. The navigation stack's offline model stays
/// alive underneath it, with its own driver, presentation and Continue action.
struct FriendsView: View {
    @State private var room: RoomController
    @State private var table: AppModel
    @State private var draft: RoomConfiguration
    @State private var page = Page.entry
    @State private var input = ""
    @State private var backgrounded = false
    @State private var takeover: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(AppPreferences.self) private var preferences
    @Environment(AppModel.self) private var navigation

    private enum Page { case entry, create, join }

    private struct Roster: Equatable {
        let match: UUID?
        let seats: [RoomSeat]
    }

    init(preferences: AppPreferences, statistics: OnlineStatisticsStore) {
        let room = RoomController(preferences: preferences, statistics: statistics)
        _room = State(initialValue: room)
        _table = State(initialValue: AppModel(preferences: preferences, onlineStatistics: statistics, room: room))
        _draft = State(initialValue: RoomConfiguration(rules: preferences.rememberedHouseRules ?? .standard))
    }

    private var strings: GameStrings { GameStrings(locale: preferences.locale, seats: room.seats) }

    var body: some View {
        @Bindable var table = table
        content
            .environment(table)
            .background(TableStyle.background.ignoresSafeArea())
            .tint(TableStyle.accent)
            .navigationBarBackButtonHidden()
            .confirmationDialog(strings.text("Leave Room?"), isPresented: $table.confirmingDeparture, titleVisibility: .visible) {
                Button(strings.text("Leave Room"), role: .destructive) { exitRoom() }
                Button(strings.text("Cancel"), role: .cancel) {}
            } message: {
                if room.isHost {
                    Text(strings.text("As host, leaving closes the room for everyone."))
                } else if table.view?.matchPhase.isActive == true {
                    Text(strings.text("A computer may take your seat. You cannot rejoin this match."))
                } else {
                    Text(strings.text("You will leave this room."))
                }
            }
            .alert(strings.text("Play with Friends"), isPresented: Binding(
                get: { room.error != nil && room.phase != .closed && (room.error != .statistics || !table.isBusy) },
                set: { if !$0 { room.dismissError() } }
            )) {
                if room.error == .statistics {
                    Button(strings.text("Retry")) {
                        room.dismissError()
                        Task { await Task.yield(); room.saveResult() }
                    }
                }
                Button(strings.text("OK")) { room.dismissError() }
            } message: {
                if let error = room.error { Text(strings.roomError(error)) }
            }
            .onAppear {
                table.soundEnabled = preferences.soundEnabled
                table.hapticsEnabled = preferences.hapticsEnabled
                table.presentationLocale = preferences.locale
            }
            .onDisappear {
                // System sign-in can cover the screen. Only a navigation exit
                // abandons the request and its callbacks.
                if !navigation.path.contains(.friends) && room.phase != .closed {
                    room.leave()
                    table.clearRoomTable()
                }
            }
            .onChange(of: reduceMotion, initial: true) { _, value in table.reduceMotion = value }
            .onChange(of: voiceOverEnabled, initial: true) { _, value in table.voiceOverEnabled = value }
            .onChange(of: scenePhase) { _, phase in
                // Authentication and sharing can make the app briefly inactive
                // without suspending the connection.
                if phase == .background {
                    backgrounded = true
                    table.sceneIsActive = false
                    room.background()
                } else if phase == .active, backgrounded {
                    backgrounded = false
                    table.sceneIsActive = true
                    room.foreground()
                }
            }
            .onChange(of: room.phase) { old, phase in
                if phase == .closed {
                    table.clearRoomTable()
                    takeover = nil
                }
                if phase == .interrupted || phase == .reconnecting {
                    table.isShowingMatchInformation = false
                }
                if [.lobby, .interrupted, .reconnecting].contains(phase) ||
                    ([.interrupted, .reconnecting].contains(old) && phase == .active) {
                    announce(strings.roomStatus(phase))
                }
                if phase == .closed, let error = room.error { announce(strings.roomError(error)) }
            }
            .onChange(of: room.seats) { old, seats in
                guard room.phase == .lobby || table.showingRematch else { return }
                let changes = seats.compactMap { seat -> String? in
                    guard !seat.isHost, !seat.isBot, let before = old.first(where: { $0.id == seat.id && $0.name == seat.name }),
                          before.ready != seat.ready else { return nil }
                    return strings.text("\(strings.name(of: seat)): \(strings.text(seat.ready ? "Ready" : "Not Ready"))")
                }
                if !changes.isEmpty { announce(changes.joined(separator: ". ")) }
            }
            .onChange(of: room.isInterrupted) { _, interrupted in
                guard room.phase == .lobby || room.phase == .completed else { return }
                announce(strings.text(interrupted ? "Connection Interrupted" : "Connected"))
            }
            .onChange(of: Roster(match: room.matchID, seats: room.playingSeats)) { old, current in
                // Rematches can reuse a seat number for a different participant.
                guard old.match == current.match else { takeover = nil; return }
                guard room.latest?.view?.matchPhase.isActive == true else { return }
                let changes = current.seats.compactMap { seat -> String? in
                    guard seat.isBot, let name = old.seats.first(where: { $0.id == seat.id })?.name else { return nil }
                    return strings.text("A computer took over for \(name).")
                }
                guard !changes.isEmpty else { return }
                let message = changes.joined(separator: " ")
                takeover = message
                announce(message)
            }
    }

    @ViewBuilder private var content: some View {
        switch room.phase {
        case .disconnected:
            setup
        case .authenticating, .matchmaking, .connecting, .handshaking:
            waiting
        case .lobby:
            lobby
        case .completed where table.showingRematch:
            lobby
        case .active, .spectating, .interrupted, .reconnecting, .completed:
            if table.table != nil {
                GameView()
                    .overlay(alignment: .top) {
                        if let takeover {
                            Text(takeover)
                                .font(.subheadline.weight(.medium))
                                .multilineTextAlignment(.center)
                                .lineLimit(3)
                                .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                                .padding(.horizontal).padding(.top, 44)
                                .allowsHitTesting(false)
                                .task(id: takeover) {
                                    do { try await Task.sleep(for: .seconds(4)) } catch { return }
                                    self.takeover = nil
                                }
                        }
                    }
            } else {
                ProgressView(strings.text("Loading…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .toolbar(.hidden, for: .navigationBar)
            }
        case .closed:
            ScrollView {
                VStack(spacing: 24) {
                    Text(strings.roomStatus(.closed))
                        .font(.title2).accessibilityAddTraits(.isHeader)
                    if let error = room.error {
                        Text(strings.roomError(error))
                        if [.timeout, .formation, .authentication, .cancelled, .unavailable].contains(error) {
                            Button(strings.text("Retry")) { room.retry() }.buttonStyle(.bordered)
                        }
                    }
                    Button(strings.text("Back to Home")) { dismiss() }
                }
                .controlSize(.large).multilineTextAlignment(.center).padding(24)
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private var setup: some View {
        List {
            switch page {
            case .entry:
                Section {
                    Button { page = .create } label: {
                        Label(strings.text("Create Room"), systemImage: "plus.circle")
                    }
                    Button { page = .join } label: {
                        Label(strings.text("Join Room"), systemImage: "person.2")
                    }
                } footer: {
                    Text(strings.text("Online play requires Game Center and an internet connection. Your offline game stays saved."))
                }
            case .create:
                RoomSetupView(configuration: $draft, choosingHumans: true, editable: true)
            case .join:
                Section(strings.text("Room Code")) {
                    TextField(strings.text("Room Code"), text: $input)
                        .font(.title2.monospaced())
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .keyboardType(.asciiCapable)
                        .submitLabel(.join)
                        .onSubmit { join() }
                        .accessibilityLabel(strings.text("Room Code"))
                    PasteButton(payloadType: String.self) { values in
                        guard let text = values.first else { return }
                        input = text
                    }
                    .accessibilityLabel(strings.text("Paste Room Code"))
                    if let code = RoomCode(input) {
                        humanCount(code)
                    } else if !input.isEmpty {
                        Text(strings.roomError(.invalidCode)).font(.callout)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            switch page {
            case .entry: EmptyView()
            case .create:
                primary("Create Room") { room.create(draft) }.disabled(!draft.isValid)
            case .join:
                primary("Join Room", action: join).disabled(RoomCode(input) == nil)
            }
        }
        .navigationTitle(strings.text("Play with Friends"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(strings.text("Back")) {
                    if page == .entry { dismiss() } else { page = .entry }
                }
            }
        }
    }

    private var waiting: some View {
        ScrollView {
            VStack(spacing: 24) {
                ProgressView().accessibilityHidden(true)
                Text(strings.roomStatus(room.phase))
                    .font(.system(.title2, design: .serif, weight: .medium))
                    .accessibilityAddTraits(.isHeader)
                if let code = room.code {
                    RoomCodeView(code: code)
                    humanCount(code)
                    Text(strings.text("Everyone must use this code at the same time. Share it only with your group."))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Button(strings.text("Cancel")) { exitRoom() }
                    .buttonStyle(.bordered).controlSize(.large)
            }
            .multilineTextAlignment(.center)
            .padding(24).frame(maxWidth: .infinity)
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var lobby: some View {
        List {
            if room.isInterrupted {
                Label(strings.text("Connection Interrupted"), systemImage: "wifi.exclamationmark")
                    .font(.headline)
            }
            if let code = room.code, !table.showingRematch {
                Section { RoomCodeView(code: code) }
            }
            Section {
                ForEach(room.seats) { seat in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(strings.name(of: seat)).font(.headline).lineLimit(2)
                        Text(seatSummary(seat)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text(strings.text("Players"))
            } footer: {
                Text(strings.text("The host starts once all guests are ready. Changing settings clears guest readiness."))
            }
            RoomSetupView(configuration: Binding(get: { room.configuration }, set: room.configure),
                          choosingHumans: false, editable: room.isHost)
                .disabled(room.isInterrupted)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(strings.text(table.showingRematch ? "Rematch" : "Lobby"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(strings.text(table.showingRematch ? "Decline" : "Leave Room")) { table.confirmingDeparture = true }
                    .accessibilityHint(strings.text("Leave Room"))
            }
        }
        .safeAreaInset(edge: .bottom) {
            if room.isInterrupted {
                Text(strings.text("Reconnecting")).padding().background(TableStyle.background)
            } else if table.showingRematch && !room.canRematch {
                Text(strings.roomError(.rematch)).padding().background(TableStyle.background)
            } else if room.isHost {
                primary(table.showingRematch ? "Start Rematch" : "Start Game", action: room.start)
                    .disabled(!room.canStart)
            } else {
                primary(room.isReady ? "Not Ready" : "Ready") { room.ready(!room.isReady) }
                    .disabled(room.pending)
            }
        }
    }

    private func seatSummary(_ seat: RoomSeat) -> String {
        var parts = [strings.role(seat)]
        if seat.id == room.localPlayer { parts.append(strings.text("You")) }
        if !seat.isBot {
            parts.append(strings.text(seat.connected ? "Connected" : "Connection Interrupted"))
            if !seat.isHost { parts.append(strings.text(seat.ready ? "Ready" : "Not Ready")) }
        }
        return parts.joined(separator: " · ")
    }

    private func primary(_ title: String.LocalizationValue, action: @escaping () -> Void) -> some View {
        Button(strings.text(title), action: action)
            .buttonStyle(.borderedProminent).controlSize(.large)
            .foregroundStyle(TableStyle.onAccent)
            .padding().frame(maxWidth: .infinity).background(TableStyle.background)
    }

    private func humanCount(_ code: RoomCode) -> some View {
        Text(strings.text("Human players: \(code.humans)"))
    }

    private func join() {
        guard let code = RoomCode(input) else { return }
        room.join(code.normalized)
    }

    private func exitRoom() {
        room.leave()
        table.clearRoomTable()
        dismiss()
    }

    private func announce(_ message: String) {
        guard voiceOverEnabled else { return }
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}

private struct RoomCodeView: View {
    let code: RoomCode
    @Environment(AppPreferences.self) private var preferences
    @State private var copied = false

    var body: some View {
        let strings = preferences.strings
        VStack(spacing: 12) {
            Text(strings.text("Room Code")).font(.headline)
            Text(code.display)
                .font(.system(.title, design: .monospaced, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.55)
                .accessibilityLabel(code.normalized)
                .speechSpellsOutCharacters()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { actions }
                VStack { actions }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    @ViewBuilder private var actions: some View {
        let strings = preferences.strings
        Button {
            UIPasteboard.general.string = code.display
            copied = true
            UIAccessibility.post(notification: .announcement, argument: strings.text("Code copied"))
        } label: {
            Label(strings.text(copied ? "Code copied" : "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        ShareLink(item: code.display) {
            Label(strings.text("Share"), systemImage: "square.and.arrow.up")
        }
    }
}
