import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AppPreferences.self) private var preferences
    @State private var confirmingOfflineReset = false
    @State private var confirmingOnlineReset = false
    @State private var onlineResetFailed = false
    private var strings: GameStrings { preferences.strings }

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section {
                Picker(strings.text("Language"), selection: $preferences.language) {
                    Text(strings.text("System")).tag(AppLanguage.system)
                    Text(strings.text("Deutsch")).tag(AppLanguage.german)
                    Text(strings.text("English")).tag(AppLanguage.english)
                }
            }
            Section {
                Toggle(strings.text("Sound"), isOn: $preferences.soundEnabled)
                Toggle(strings.text("Haptics"), isOn: $preferences.hapticsEnabled)
            }
            Section {
                Link(destination: URL(string: "https://derferdi.github.io/Tuppen/privacy/")!) {
                    HStack {
                        Text(strings.text("Privacy Policy"))
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.footnote)
                            .accessibilityHidden(true)
                    }
                }
            }
            Section {
                Button(strings.text("Reset Offline Statistics"), role: .destructive) { confirmingOfflineReset = true }
                    .disabled(model.isBusy || model.snapshot == nil)
                    .confirmationDialog(strings.text("Reset Offline Statistics"), isPresented: $confirmingOfflineReset,
                                        titleVisibility: .visible) {
                        Button(strings.text("Reset Statistics"), role: .destructive) { Task { await model.resetStatistics() } }
                        Button(strings.text("Cancel"), role: .cancel) {}
                    } message: {
                        Text(strings.text("This clears only your offline statistics. Your current match is kept."))
                    }
                Button(strings.text("Reset Online Statistics"), role: .destructive) { confirmingOnlineReset = true }
                    .confirmationDialog(strings.text("Reset Online Statistics"), isPresented: $confirmingOnlineReset,
                                        titleVisibility: .visible) {
                        Button(strings.text("Reset Statistics"), role: .destructive) {
                            do { try model.onlineStatistics.reset() }
                            catch { onlineResetFailed = true }
                        }
                        Button(strings.text("Cancel"), role: .cancel) {}
                    } message: {
                        Text(strings.text("This clears only your online statistics on this device."))
                    }
            }
        }
        .scrollContentBackground(.hidden)
        .background(TableStyle.background)
        .tint(TableStyle.accent)
        .navigationTitle(strings.text("Settings"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .alert(strings.text("Statistics could not be reset. Your previous statistics are unchanged."),
               isPresented: $onlineResetFailed) {
            Button(strings.text("OK")) {}
        }
    }
}
