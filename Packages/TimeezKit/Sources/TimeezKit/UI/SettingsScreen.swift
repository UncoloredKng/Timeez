import SwiftUI

/// Réglages du timer (synchronisés via iCloud entre les appareils quand la synchro est active).
public struct SettingsScreen: View {
    @Bindable var store: TimerStore
    @Environment(\.dismiss) private var dismiss

    public init(store: TimerStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Méthode", selection: binding(\.mode)) {
                        ForEach(TimerMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    #if !os(watchOS)
                    .pickerStyle(.segmented)
                    #endif
                } footer: {
                    if store.preferences.mode != store.snapshot.mode {
                        Text("Le changement s'appliquera au prochain focus.")
                    }
                }
                switch store.preferences.mode {
                case .pomodoro:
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
                case .flowmodoro:
                    Section {
                        Stepper(value: binding(\.flowmodoro.breakRatio), in: FlowmodoroSettings.ratioRange, step: 1) {
                            LabeledContent("Pause = focus ÷", value: "\(Int(store.preferences.flowmodoro.breakRatio))")
                        }
                        Toggle("Reprendre le focus après la pause", isOn: binding(\.autoStartNext))
                    } header: {
                        Text("Flowmodoro")
                    } footer: {
                        Text(flowmodoroExample)
                    }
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

    private var flowmodoroExample: String {
        let settings = store.preferences.flowmodoro
        let example = Int((settings.breakDuration(forFocus: 50 * 60) / 60).rounded())
        return String(localized: "Le focus compte vers le haut. Touche Pause quand tu décroches : 50 min de focus donnent \(example) min de pause (entre \(Int(settings.minimumBreakMinutes)) et \(Int(settings.maximumBreakMinutes)) min).")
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
