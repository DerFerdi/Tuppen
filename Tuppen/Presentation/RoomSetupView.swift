import SwiftUI

/// The host edits a local draft before connecting, then sends changes through
/// the room controller. Guests only see the last acknowledged configuration.
struct RoomSetupView: View {
    @Binding var configuration: RoomConfiguration
    let choosingHumans: Bool
    let editable: Bool
    @Environment(AppPreferences.self) private var preferences
    private var strings: GameStrings { preferences.strings }

    var body: some View {
        Section {
            if choosingHumans {
                countPicker("Human players", range: 2...4, selection: Binding(
                    get: { configuration.humans },
                    set: { count in
                        var next = configuration
                        next.humans = count
                        next.total = max(next.total, count)
                        configuration = next
                    }
                ))
            } else {
                number("Human players", configuration.humans)
            }
            if editable && configuration.humans < 4 {
                countPicker("Total seats", range: configuration.humans...4, selection: $configuration.total)
            } else {
                number("Total seats", configuration.total)
            }
            number("Computer Opponents", configuration.total - configuration.humans)
            if configuration.total > configuration.humans {
                if editable {
                    Picker(strings.text("Difficulty"), selection: $configuration.difficulty) {
                        ForEach(BotDifficulty.allCases, id: \.self) { difficulty in
                            Text(strings.difficulty(difficulty)).tag(difficulty)
                        }
                    }
                    .pickerStyle(.menu)
                } else {
                    LabeledContent(strings.text("Difficulty"), value: strings.difficulty(configuration.difficulty))
                }
            }
        } footer: {
            if choosingHumans {
                Text(strings.text("Count yourself as a player. Computer opponents fill any extra seats."))
            }
        }
        Section(strings.text("House Rules")) {
            if editable {
                Picker(strings.text("Maximum strokes"), selection: Binding(
                    get: { configuration.rules.maximumStrokes },
                    set: { configuration.rules = configuration.rules.selecting(maximum: $0) }
                )) {
                    ForEach(MaximumStrokes.allCases, id: \.self) { maximum in
                        Text(maximum.rawValue.formatted(.number.locale(preferences.locale))).tag(maximum)
                    }
                }
                .pickerStyle(.menu)
            } else {
                number("Maximum strokes", configuration.rules.maximumStrokes.rawValue)
            }
            ForEach(HouseRuleOption.allCases) { option in
                if editable {
                    Toggle(strings.text(option.title), isOn: Binding(
                        get: { option.isEnabled(in: configuration.rules) },
                        set: { configuration.rules = configuration.rules.selecting(option: option, enabled: $0) }
                    ))
                    .disabled(option == .bluffing && !configuration.rules.fourPictures)
                    .accessibilityHint(strings.text(option.explanation))
                } else {
                    LabeledContent(strings.text(option.title), value:
                        strings.text(option.isEnabled(in: configuration.rules) ? "On" : "Off"))
                }
            }
        }
    }

    private func number(_ title: String.LocalizationValue, _ count: Int) -> some View {
        LabeledContent(strings.text(title), value: count.formatted(.number.locale(preferences.locale)))
    }

    private func countPicker(_ title: String.LocalizationValue, range: ClosedRange<Int>, selection: Binding<Int>) -> some View {
        VStack(alignment: .leading) {
            Text(strings.text(title))
            Picker(strings.text(title), selection: selection) {
                ForEach(range, id: \.self) { count in
                    Text(count.formatted(.number.locale(preferences.locale))).tag(count)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}
