import SwiftUI

/// Réglages : lancement rapide, équilibre (objectif, plafond, pauses), à propos.
public struct SettingsScreen: View {
    @Bindable var store: TimerStore
    var showsDoneButton: Bool
    @Environment(\.dismiss) private var dismiss

    public init(store: TimerStore, showsDoneButton: Bool = true) {
        self.store = store
        self.showsDoneButton = showsDoneButton
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Méthode", selection: binding(\.mode)) {
                        ForEach(TimerMode.focusModes, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    #if !os(watchOS)
                    .pickerStyle(.segmented)
                    #endif
                } header: {
                    Text("Lancement rapide")
                } footer: {
                    Text("Réglages utilisés quand tu lances une session sans template.")
                }
                switch store.preferences.mode {
                case .flowmodoro: FlowmodoroSettingsSections(settings: binding(\.flowmodoro))
                default: PomodoroSettingsSections(settings: binding(\.pomodoro))
                }

                Section {
                    MinutesStepper(title: "Objectif quotidien", value: binding(\.dailyGoalMinutes), range: Preferences.goalRange, step: 30)
                    Toggle("Plafond quotidien", isOn: Binding(
                        get: { store.preferences.dailyCapMinutes != nil },
                        set: { on in store.updatePreferences { $0.dailyCapMinutes = on ? max(360, $0.dailyGoalMinutes + 60) : nil } }
                    ))
                    if let cap = store.preferences.dailyCapMinutes {
                        MinutesStepper(title: "Au-delà de", value: Binding(get: { cap }, set: { v in store.updatePreferences { $0.dailyCapMinutes = v } }), range: Preferences.goalRange, step: 30)
                    }
                    Toggle("Alerte après 2 h sans vraie pause", isOn: binding(\.breakReminderEnabled))
                    Toggle("Demander « Toujours concentré ? »", isOn: binding(\.focusCheckEnabled))
                    if store.preferences.focusCheckEnabled {
                        MinutesStepper(title: "Toutes les", value: binding(\.focusCheckMinutes), range: FocusCheck.intervalRange, step: 5)
                    }
                } header: {
                    Text("Équilibre")
                } footer: {
                    Text("Timeez te félicite quand l'objectif est atteint et te suggère, en douceur, de t'arrêter au-delà du plafond. Pendant un focus, il te demande de temps en temps si tu es toujours là : sans réponse 10 min après, la session est arrêtée à l'heure de la question.")
                }

                if !store.snapshot.isOver, store.snapshot.sessionStartedAt != nil {
                    Section {
                        Button("Arrêter la session en cours", role: .destructive) {
                            store.send(.stop)
                        }
                    }
                }

                Section("À propos") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                    LabeledContent("Synchro iPhone ↔ montre", value: syncLabel)
                }
            }
            .navigationTitle("Réglages")
            .toolbar {
                if showsDoneButton {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("OK") { dismiss() }
                    }
                }
            }
            #if os(macOS)
            .formStyle(.grouped)
            .frame(minWidth: 380, minHeight: 360)
            #endif
        }
        .tint(Theme.focus)
    }

    private var syncLabel: String {
        switch store.syncStatus {
        case .disabled: String(localized: "Désactivée")
        case .accountUnavailable: String(localized: "Compte indisponible")
        case .error: String(localized: "Erreur")
        case .syncing: String(localized: "En cours…")
        case .idle: String(localized: "Montre hors de portée")
        case .upToDate: String(localized: "Montre connectée")
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(
            get: { store.preferences[keyPath: keyPath] },
            set: { newValue in store.updatePreferences { $0[keyPath: keyPath] = newValue } }
        )
    }
}
