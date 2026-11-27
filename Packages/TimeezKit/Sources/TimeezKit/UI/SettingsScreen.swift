import SwiftUI

/// Réglages du Pomodoro (synchronisés via iCloud entre les appareils).
public struct SettingsScreen: View {
    @Bindable var store: TimerStore
    @Environment(\.dismiss) private var dismiss

    public init(store: TimerStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Durées (minutes)") {
                    minutesStepper("Focus", value: \.focusMinutes, range: 5...120, step: 5)
                    minutesStepper("Petite pause", value: \.shortBreakMinutes, range: 1...30, step: 1)
                    minutesStepper("Grande pause", value: \.longBreakMinutes, range: 5...60, step: 5)
                }
                Section("Cycle") {
                    Stepper(value: binding(\.pomodoro.focusesBeforeLongBreak), in: 2...8) {
                        LabeledContent("Focus avant la grande pause", value: "\(store.preferences.pomodoro.focusesBeforeLongBreak)")
                    }
                    Toggle("Enchaîner automatiquement", isOn: binding(\.autoStartNext))
                }
                Section {
                    Button("Recommencer le cycle", role: .destructive) {
                        store.send(.restartCycle)
                    }
                }
            }
            .navigationTitle("Réglages")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 380, minHeight: 360)
            #endif
        }
        .tint(Theme.focus)
    }

    private func minutesStepper(_ title: LocalizedStringKey, value: WritableKeyPath<PomodoroSettings, Double>, range: ClosedRange<Double>, step: Double) -> some View {
        let binding = binding((\Preferences.pomodoro).appending(path: value))
        return Stepper(value: binding, in: range, step: step) {
            LabeledContent(title, value: "\(Int(binding.wrappedValue))")
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(
            get: { store.preferences[keyPath: keyPath] },
            set: { newValue in store.updatePreferences { $0[keyPath: keyPath] = newValue } }
        )
    }
}
