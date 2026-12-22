import SwiftUI

struct StatisticsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPreferences.self) private var preferences
    @State private var online = false
    private var strings: GameStrings { preferences.strings }

    var body: some View {
        List {
            Picker(strings.text("Statistics"), selection: $online) {
                Text(strings.text("Offline")).tag(false)
                Text(strings.text("Online")).tag(true)
            }
            .pickerStyle(.segmented)
            if online {
                let store = model.onlineStatistics
                if store.isAvailable {
                    ForEach(StatisticItem.items(in: store.totals, draws: store.draws)) { item in
                        row(item.title, item.value)
                    }
                } else {
                    Text(strings.text("Online statistics could not be loaded."))
                        .foregroundStyle(.secondary)
                    Button(strings.text("Retry")) { store.reload() }
                }
            } else if model.snapshot != nil {
                ForEach(StatisticItem.items(in: model.statistics)) { item in
                    row(item.title, item.value)
                }
            } else {
                Text(strings.text("Statistics are unavailable until your saved data is opened or a new game is started."))
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(TableStyle.background)
        .tint(TableStyle.accent)
        .navigationTitle(strings.text("Statistics"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func row(_ title: String.LocalizationValue, _ value: Int) -> some View {
        LabeledContent(strings.text(title), value: value.formatted(.number.locale(preferences.locale)))
            .accessibilityElement(children: .combine)
    }
}
