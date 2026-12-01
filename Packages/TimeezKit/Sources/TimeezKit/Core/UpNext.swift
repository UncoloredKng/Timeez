import Foundation

/// Ce qui vient après la phase en cours : prochaines étapes d'une routine,
/// prochaines phases d'un Pomodoro, prochaine pause d'un Flowmodoro.
/// Sert à l'écran partagé en paysage. Fonction pure, testée.
public enum UpNext {
    public struct Entry: Identifiable, Equatable, Sendable {
        public var id: Int
        public var phase: Phase
        public var title: String
        public var symbol: String
        public var detail: String?
        /// Heure de début prévue (seulement si le timer tourne).
        public var startsAt: Date?
    }

    public static func entries(for s: TimerSnapshot, strategy: SessionStrategy, now: Date, limit: Int = 4) -> [Entry] {
        guard !s.isOver else { return [] }
        // Fin prévue de la phase en cours, si le timer tourne.
        var clock: Date? = nil
        if s.isRunning {
            let planned = s.plannedDuration ?? (s.mode == .routine ? s.currentItem?.estimate : nil)
            if let planned { clock = now.addingTimeInterval(max(0, planned - s.elapsed(at: now))) }
        }

        switch s.mode {
        case .routine:
            var entries: [Entry] = []
            for item in s.routineItems.dropFirst(s.itemIndex + 1).prefix(limit) {
                let length = item.duration ?? item.estimate
                entries.append(Entry(id: entries.count, phase: item.phase, title: item.title, symbol: item.symbol,
                                     detail: formatMinutes(length), startsAt: clock))
                clock = clock?.addingTimeInterval(length)
            }
            return entries

        case .pomodoro:
            var entries: [Entry] = []
            var t = s
            while entries.count < limit, let next = strategy.next(after: t, focusElapsed: t.plannedDuration ?? 0) {
                let length = next.duration ?? 0
                entries.append(Entry(id: entries.count, phase: next.phase, title: title(of: next.phase, mode: .pomodoro),
                                     symbol: next.phase.symbol, detail: formatMinutes(length), startsAt: clock))
                clock = clock?.addingTimeInterval(length)
                t.phase = next.phase
                t.plannedDuration = next.duration
                t.completedFocusCount = next.completedFocusCount
            }
            return entries

        case .flowmodoro:
            if s.phase == .focus {
                let earned = s.config.flowmodoro.breakDuration(forFocus: s.elapsed(at: now))
                return [Entry(id: 0, phase: .shortBreak, title: title(of: .shortBreak, mode: .flowmodoro), symbol: Phase.shortBreak.symbol,
                              detail: String(localized: "\(formatMinutes(earned)) si tu t'arrêtes maintenant"), startsAt: nil)]
            }
            return [Entry(id: 0, phase: .focus, title: title(of: .focus, mode: .flowmodoro), symbol: Phase.focus.symbol,
                          detail: String(localized: "Sans limite, à ton rythme"), startsAt: clock)]
        }
    }

    static func title(of phase: Phase, mode: TimerMode) -> String {
        switch phase {
        case .focus: String(localized: "Focus")
        case .shortBreak: mode == .flowmodoro ? String(localized: "Pause") : String(localized: "Petite pause")
        case .longBreak: String(localized: "Grande pause")
        case .step: String(localized: "Étape")
        }
    }
}
