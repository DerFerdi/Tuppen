import SwiftUI

struct PlayerSummaryView: View {
    let player: PublicPlayerState
    let view: PlayerView
    var thinking = false
    var highlighted = false
    var reaction: TableReaction?
    var addedStrokes = 0
    var compact = false
    var narrow = false
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var strings: GameStrings { model.tableStrings }

    var body: some View {
        Group {
            if compact {
                HStack(spacing: 12) {
                    name
                    if !view.isEightCardRule {
                        StrokeMarksView(strokes: player.strokes, maximum: view.houseRules.maximumStrokes).fixedSize()
                    }
                    reactionLabel
                }
            } else {
                VStack(spacing: 7) {
                    name
                    HStack(spacing: narrow ? 6 : 10) {
                        cardBacks
                        if !view.isEightCardRule {
                            StrokeMarksView(strokes: player.strokes, maximum: view.houseRules.maximumStrokes)
                        }
                    }
                    reactionLabel.frame(height: 18)
                }
            }
        }
        .foregroundStyle(isEliminated ? .secondary : .primary)
        .dynamicTypeSize(...(compact || narrow ? DynamicTypeSize.xLarge : .xxLarge))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(displayName)
        .accessibilityValue(accessibilitySummary)
    }

    private var displayName: String {
        if player.id == view.player, let name = strings.seats?.first(where: { $0.id == player.id })?.name {
            return strings.text("\(strings.text("You")): \(name)")
        }
        return strings.player(player.id, in: view)
    }

    private var name: some View {
        HStack(spacing: 5) {
            if thinking || highlighted {
                Image(systemName: highlighted ? "checkmark" : "ellipsis")
                    .font(.caption2.weight(.semibold))
                    .accessibilityLabel(thinking ? strings.text("Thinking") : strings.text("Trick winner"))
            }
            Text(displayName)
                .font((narrow ? Font.footnote : .subheadline).weight(highlighted ? .semibold : .regular))
                .lineLimit(1).minimumScaleFactor(narrow ? 0.75 : 0.8)
        }
    }

    private var cardBacks: some View {
        HStack(spacing: -7) {
            ForEach(0..<player.remainingCardCount, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2)
                    .fill(TableStyle.accent.opacity(player.isParticipating ? 0.8 : 0.25))
                    .overlay { RoundedRectangle(cornerRadius: 2).stroke(TableStyle.background, lineWidth: 1.5) }
                    .frame(width: 12, height: 18)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(strings.text("Cards: \(player.remainingCardCount)"))
    }

    @ViewBuilder private var reactionLabel: some View {
        HStack(spacing: 6) {
            if addedStrokes > 0 {
                Text(strings.text("+\(addedStrokes)"))
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .accessibilityLabel(strings.text("Strokes +\(addedStrokes)"))
                    .id(addedStrokes)
                    .transition(.opacity)
            }
            if let label = stateLabel {
                Text(label).font(.caption2.weight(.medium)).tracking(0.6)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .id(label)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: TablePacing.motionDuration(reduceMotion: reduceMotion)), value: addedStrokes)
        .animation(.easeInOut(duration: TablePacing.motionDuration(reduceMotion: reduceMotion)), value: stateLabel)
    }

    private var stateLabel: String? {
        switch reaction {
        case .knocked: strings.text("TOK TOK")
        case .held: strings.text("HOLDS")
        case .passed: strings.text("PASSES")
        case .eliminated: strings.text("Eliminated")
        case nil:
            if view.isEightCardRule && player.isParticipating { strings.text("Eight-Card-Rule") }
            else if isEliminated { strings.text("Eliminated") }
            else if view.poorParticipants.contains(player.id) { strings.text("poor") }
            else if !player.isParticipating { strings.text("Passed") }
            else { nil }
        }
    }

    private var isEliminated: Bool {
        player.status == .eliminated && !(view.isEightCardRule && player.isParticipating)
    }

    private var accessibilitySummary: String {
        // Retained strokes belong to the scored round, not tiebreak survival.
        var parts = view.isEightCardRule && player.isParticipating
            ? [strings.text("Eight-Card-Rule participant")]
            : [strings.strokes(player.strokes, maximum: view.houseRules.maximumStrokes)]
        if isEliminated { parts.append(strings.text("Eliminated")) }
        else if !player.isParticipating { parts.append(strings.text("Passed")) }
        else { parts.append(strings.text("Cards: \(player.remainingCardCount)")) }
        if view.poorParticipants.contains(player.id) { parts.append(strings.text("poor")) }
        if thinking { parts.append(strings.text("Thinking")) }
        if highlighted { parts.append(strings.text("Trick winner")) }
        if case .knocked = reaction { parts.append(strings.text("Knocked")) }
        if case .held = reaction { parts.append(strings.text("HOLDS")) }
        if !model.isBusy && !model.awaitingAuthority {
            switch view.roundPhase {
            case .playing(let turn) where turn.player == player.id:
                parts.append(strings.text("To play"))
            case .awaitingResponses(let pending) where pending.expectedResponder == player.id:
                parts.append(strings.text("Hold or Pass required"))
            case .awaitingPovertyResponses(let pending) where pending.expectedResponder == player.id:
                parts.append(strings.text("Hold or Pass required"))
            case .awaitingFourPicturesChallenges(let pending) where pending.expectedResponder == player.id:
                parts.append(strings.text("Challenge or Decline required"))
            default: break
            }
        }
        return parts.joined(separator: ". ")
    }
}
