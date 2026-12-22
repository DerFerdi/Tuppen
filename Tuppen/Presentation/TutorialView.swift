import SwiftUI

struct TutorialView: View {
    @Environment(AppPreferences.self) private var preferences
    private var strings: GameStrings { preferences.strings }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                ForEach(TutorialStep.allCases) { step in
                    VStack(alignment: .leading, spacing: 14) {
                        Text(strings.text(step.title))
                            .font(.system(.title2, design: .serif, weight: .medium))
                            .accessibilityAddTraits(.isHeader)
                        illustration(step).accessibilityHidden(true)
                        Text(strings.text(step.explanation))
                            .font(.body).fixedSize(horizontal: false, vertical: true)
                        if step == .knock {
                            Text(strings.text("Double tap the table to Knock"))
                                .font(.body.weight(.medium))
                        }
                    }
                    .padding(step == .finalTrick ? 16 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        if step == .finalTrick {
                            RoundedRectangle(cornerRadius: 12).fill(TableStyle.accent.opacity(0.08))
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 20) {
                    Text(strings.text("House Rules"))
                        .font(.system(.title2, design: .serif, weight: .medium))
                        .accessibilityAddTraits(.isHeader)
                    Text(strings.text("House Rules are optional. Choose them in New Game; they apply for the whole match."))
                    ruleExplanation("Maximum strokes", GameStrings.maximumStrokesExplanation)
                    ForEach(HouseRuleOption.allCases) { option in
                        ruleExplanation(option.title, option.explanation)
                    }
                }
                VStack(alignment: .leading, spacing: 14) {
                    Text(strings.text("Play with Friends"))
                        .font(.system(.title2, design: .serif, weight: .medium))
                        .accessibilityAddTraits(.isHeader)
                    Text(strings.text("Sign in to Game Center. Create a room and share the code privately, or choose Join Room and enter the host’s code. Everyone joins at the same time."))
                    Text(strings.text("The host chooses House Rules and can fill extra seats with computer opponents. Check the players and settings before you tap Ready."))
                    Text(strings.text("Stay connected. If a guest cannot reconnect, a computer may take over. If the host cannot return, the match ends without a result."))
                    Text(strings.text("After a match, choose Rematch to play again if everyone agrees. Online statistics are kept separately on this device."))
                }
            }
            .padding(24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(TableStyle.background)
        .tint(TableStyle.accent)
        .navigationTitle(strings.text("How to Play"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func ruleExplanation(_ title: String.LocalizationValue, _ explanation: String.LocalizationValue) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(strings.text(title)).font(.headline).accessibilityAddTraits(.isHeader)
            Text(strings.text(explanation)).fixedSize(horizontal: false, vertical: true)
        }
    }

    // Examples repeat the prose visually; VoiceOver reads the complete rules
    // once instead of traversing decorative cards and stroke marks.
    @ViewBuilder private func illustration(_ step: TutorialStep) -> some View {
        switch step {
        case .cards:
            HStack(spacing: 10) {
                ForEach(Suit.allCases, id: \.self) { suit in
                    CardView(card: Card(suit: suit, rank: .ace)).frame(maxWidth: 64)
                }
            }
        case .ranks:
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 54, maximum: 72))], alignment: .leading, spacing: 10) {
                ForEach(Rank.allCases, id: \.self) { rank in
                    CardView(card: Card(suit: .hearts, rank: rank))
                }
            }
        case .followingSuit:
            HStack(spacing: 12) {
                CardView(card: Card(suit: .hearts, rank: .king))
                CardView(card: Card(suit: .hearts, rank: .ten))
            }
            .frame(width: 140)
        case .finalTrick:
            HStack(spacing: 12) {
                ForEach(1...4, id: \.self) { number in
                    Text(number.formatted(.number.locale(preferences.locale)))
                        .font(.title2.weight(number == 4 ? .bold : .regular))
                        .frame(minWidth: 36, minHeight: 44)
                        .overlay(alignment: .bottom) {
                            if number == 4 { Capsule().frame(height: 3) }
                        }
                }
            }
        case .strokes:
            StrokeMarksView(strokes: 7)
        case .knock:
            Text(strings.text("TOK TOK"))
                .font(.system(.title3, design: .serif)).tracking(3)
        case .hold, .pass:
            EmptyView()
        }
    }
}
