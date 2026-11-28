import SwiftUI

/// Réglages Pomodoro (templates et lancement rapide).
struct PomodoroSettingsSections: View {
    @Binding var settings: PomodoroSettings

    var body: some View {
        Section("Durées") {
            MinutesStepper(title: "Focus", value: $settings.focusMinutes, range: PomodoroSettings.focusRange, step: 5, smallStepBelow: 10)
            MinutesStepper(title: "Pause courte", value: $settings.shortBreakMinutes, range: PomodoroSettings.shortBreakRange, step: 1)
            Toggle("Pause longue", isOn: $settings.longBreakEnabled)
            if settings.longBreakEnabled {
                MinutesStepper(title: "Durée de la pause longue", value: $settings.longBreakMinutes, range: PomodoroSettings.longBreakRange, step: 5, smallStepBelow: 10)
                Stepper(value: $settings.focusesBeforeLongBreak, in: PomodoroSettings.focusesBeforeLongBreakRange) {
                    LabeledContent("Sessions avant la pause longue", value: "\(settings.focusesBeforeLongBreak)")
                }
            }
        }
        Section {
            Toggle("Nombre de sessions illimité", isOn: Binding(
                get: { settings.totalSessions == nil },
                set: { settings.totalSessions = $0 ? nil : 4 }
            ))
            if let total = settings.totalSessions {
                Stepper(value: Binding(get: { total }, set: { settings.totalSessions = $0 }), in: PomodoroSettings.totalSessionsRange) {
                    LabeledContent("Nombre de sessions", value: "\(total)")
                }
            }
            Toggle("Lancer la pause automatiquement", isOn: $settings.autoStartBreak)
            Toggle("Relancer le focus après la pause", isOn: $settings.autoStartFocus)
        } header: {
            Text("Cycle")
        }
    }
}

/// Réglages Flowmodoro (templates et lancement rapide).
struct FlowmodoroSettingsSections: View {
    @Binding var settings: FlowmodoroSettings

    var body: some View {
        Section {
            Stepper(value: $settings.breakRatio, in: FlowmodoroSettings.ratioRange, step: 1) {
                LabeledContent("Pause = focus ÷", value: "\(Int(settings.breakRatio))")
            }
            MinutesStepper(title: "Pause minimale", value: $settings.minimumBreakMinutes, range: FlowmodoroSettings.minimumBreakRange, step: 1)
            Toggle("Pause maximale", isOn: Binding(
                get: { settings.maximumBreakMinutes != nil },
                set: { settings.maximumBreakMinutes = $0 ? 30 : nil }
            ))
            if let maximum = settings.maximumBreakMinutes {
                MinutesStepper(title: "Au plus", value: Binding(get: { maximum }, set: { settings.maximumBreakMinutes = $0 }), range: FlowmodoroSettings.maximumBreakRange, step: 5)
            }
            Picker("Arrondi", selection: $settings.rounding) {
                Text("Aucun").tag(BreakRounding.none)
                Text("À la minute").tag(BreakRounding.minute)
                Text("Aux 5 min").tag(BreakRounding.fiveMinutes)
            }
        } header: {
            Text("Pause")
        } footer: {
            Text(example)
        }
        Section {
            Toggle("Rappel de focus long", isOn: Binding(
                get: { settings.longFocusReminderMinutes != nil },
                set: { settings.longFocusReminderMinutes = $0 ? 90 : nil }
            ))
            if let reminder = settings.longFocusReminderMinutes {
                MinutesStepper(title: "Après", value: Binding(get: { reminder }, set: { settings.longFocusReminderMinutes = $0 }), range: FlowmodoroSettings.longFocusReminderRange, step: 15)
            }
            Toggle("Relancer le focus après la pause", isOn: $settings.autoStartFocus)
        } footer: {
            Text("Le rappel est une notification douce : le focus n'est jamais arrêté.")
        }
    }

    private var example: String {
        let minutes = Int((settings.breakDuration(forFocus: 50 * 60) / 60).rounded())
        return String(localized: "Le focus compte vers le haut. Touche Pause quand tu décroches : 50 min de focus donnent \(minutes) min de pause.")
    }
}

/// Stepper en minutes, avec un pas plus fin pour les petites valeurs.
struct MinutesStepper: View {
    var title: LocalizedStringKey
    @Binding var value: Double
    var range: ClosedRange<Double>
    var step: Double
    var smallStepBelow: Double = 0

    var body: some View {
        Stepper {
            LabeledContent(title, value: "\(Int(value)) min")
        } onIncrement: {
            let s = value < smallStepBelow ? 1 : step
            value = min(range.upperBound, (value / s).rounded(.down) * s + s)
        } onDecrement: {
            let s = value <= smallStepBelow ? 1 : step
            value = max(range.lowerBound, (value / s).rounded(.up) * s - s)
        }
    }
}

/// Choix d'une étiquette (ou aucune).
struct TagPicker: View {
    @Binding var tag: SessionTag?

    var body: some View {
        Picker("Étiquette", selection: $tag) {
            Text("Aucune").tag(SessionTag?.none)
            ForEach(SessionTag.allCases) { tag in
                Label(tag.title, systemImage: tag.symbol).tag(SessionTag?.some(tag))
            }
        }
    }
}
