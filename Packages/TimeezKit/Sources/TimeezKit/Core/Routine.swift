import Foundation

/// Type d'étape d'une routine.
public enum RoutineStepKind: String, Codable, CaseIterable, Hashable, Sendable {
    /// Tâche minutée : se termine seule ou au tap selon `endsAutomatically`.
    case timed
    /// Tâche à cocher, sans durée imposée.
    case check
    /// Bloc de focus : embarque des réglages Pomodoro ou Flowmodoro.
    case focus
    /// Pause / respiration : se termine seule.
    case breath

    public var title: String {
        switch self {
        case .timed: String(localized: "Tâche minutée")
        case .check: String(localized: "Tâche à cocher")
        case .focus: String(localized: "Bloc de focus")
        case .breath: String(localized: "Pause / respiration")
        }
    }

    public var defaultSymbol: String {
        switch self {
        case .timed: "timer"
        case .check: "checkmark.circle"
        case .focus: "flame.fill"
        case .breath: "wind"
        }
    }
}

/// Une étape de routine, telle que l'utilisateur l'édite.
public struct RoutineStep: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var kind: RoutineStepKind
    public var name: String
    public var symbol: String
    /// Durée prévue (ou estimée pour une tâche à cocher / un focus Flowmodoro).
    public var minutes: Double
    public var note: String
    /// Tâche minutée : se termine seule à la fin du temps (sinon au tap).
    public var endsAutomatically: Bool
    /// Bloc de focus : mode et réglages embarqués (copiés depuis un template).
    public var focusMode: TimerMode
    public var focusPomodoro: PomodoroSettings
    public var focusFlowmodoro: FlowmodoroSettings
    public var focusTemplateID: UUID?

    public init(
        id: UUID = UUID(),
        kind: RoutineStepKind = .timed,
        name: String = "",
        symbol: String? = nil,
        minutes: Double = 5,
        note: String = "",
        endsAutomatically: Bool = true,
        focusMode: TimerMode = .pomodoro,
        focusPomodoro: PomodoroSettings = PomodoroSettings(totalSessions: 1),
        focusFlowmodoro: FlowmodoroSettings = .standard,
        focusTemplateID: UUID? = nil
    ) {
        self.id = id
        self.kind = kind
        self.name = name
        self.symbol = symbol ?? kind.defaultSymbol
        self.minutes = max(0, minutes)
        self.note = note
        self.endsAutomatically = endsAutomatically
        self.focusMode = focusMode == .routine ? .pomodoro : focusMode
        self.focusPomodoro = focusPomodoro
        self.focusFlowmodoro = focusFlowmodoro
        self.focusTemplateID = focusTemplateID
    }

    /// Durée prévue de l'étape, toutes sous-phases comprises.
    public var plannedDuration: TimeInterval {
        RoutinePlan.expand([self]).reduce(0) { $0 + $1.estimate }
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, name, symbol, minutes, note, endsAutomatically, focusMode, focusPomodoro, focusFlowmodoro, focusTemplateID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decodeIfPresent(RoutineStepKind.self, forKey: .kind) ?? .timed
        self.init(
            id: try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            kind: kind,
            name: try c.decodeIfPresent(String.self, forKey: .name) ?? "",
            symbol: try c.decodeIfPresent(String.self, forKey: .symbol),
            minutes: try c.decodeIfPresent(Double.self, forKey: .minutes) ?? 5,
            note: try c.decodeIfPresent(String.self, forKey: .note) ?? "",
            endsAutomatically: try c.decodeIfPresent(Bool.self, forKey: .endsAutomatically) ?? true,
            focusMode: try c.decodeIfPresent(TimerMode.self, forKey: .focusMode) ?? .pomodoro,
            focusPomodoro: try c.decodeIfPresent(PomodoroSettings.self, forKey: .focusPomodoro) ?? PomodoroSettings(totalSessions: 1),
            focusFlowmodoro: try c.decodeIfPresent(FlowmodoroSettings.self, forKey: .focusFlowmodoro) ?? .standard,
            focusTemplateID: try c.decodeIfPresent(UUID.self, forKey: .focusTemplateID)
        )
    }
}

/// Élément exécutable d'une routine : une étape simple, ou une sous-phase d'un bloc de focus.
public struct RoutineItem: Codable, Equatable, Hashable, Sendable {
    public var stepID: UUID
    public var title: String
    public var symbol: String
    public var phase: Phase
    /// Durée imposée ; `nil` = se termine au tap (compte vers le haut).
    public var duration: TimeInterval?
    /// Durée estimée, pour l'heure de fin prévue et l'avance / le retard.
    public var estimate: TimeInterval
    /// Se termine seul à la fin de `duration`.
    public var endsAutomatically: Bool
    /// Pause Flowmodoro : sa durée est calculée à partir du focus qui précède.
    public var flowmodoro: FlowmodoroSettings?
    /// Reportée en fin de routine.
    public var postponed: Bool

    public init(stepID: UUID, title: String, symbol: String, phase: Phase, duration: TimeInterval?, estimate: TimeInterval, endsAutomatically: Bool, flowmodoro: FlowmodoroSettings? = nil, postponed: Bool = false) {
        self.stepID = stepID
        self.title = title
        self.symbol = symbol
        self.phase = phase
        self.duration = duration
        self.estimate = estimate
        self.endsAutomatically = endsAutomatically
        self.flowmodoro = flowmodoro
        self.postponed = postponed
    }
}

/// Routine à exécuter (copie figée au lancement).
public struct RoutinePlan: Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var steps: [RoutineStep]

    public init(id: UUID = UUID(), name: String = "", steps: [RoutineStep] = []) {
        self.id = id
        self.name = name
        self.steps = steps
    }

    public var items: [RoutineItem] { Self.expand(steps) }

    public var plannedDuration: TimeInterval { items.reduce(0) { $0 + $1.estimate } }

    /// Déplie les étapes en éléments exécutables (un bloc Pomodoro donne focus, pause, focus…).
    public static func expand(_ steps: [RoutineStep]) -> [RoutineItem] {
        var items: [RoutineItem] = []
        for step in steps {
            let name = step.name.isEmpty ? step.kind.title : step.name
            switch step.kind {
            case .timed:
                let d = step.minutes * 60
                items.append(RoutineItem(stepID: step.id, title: name, symbol: step.symbol, phase: .step, duration: d, estimate: d, endsAutomatically: step.endsAutomatically))
            case .check:
                items.append(RoutineItem(stepID: step.id, title: name, symbol: step.symbol, phase: .step, duration: nil, estimate: step.minutes * 60, endsAutomatically: false))
            case .breath:
                let d = step.minutes * 60
                items.append(RoutineItem(stepID: step.id, title: name, symbol: step.symbol, phase: .shortBreak, duration: d, estimate: d, endsAutomatically: true))
            case .focus:
                switch step.focusMode {
                case .flowmodoro:
                    let s = step.focusFlowmodoro
                    let focus = step.minutes * 60
                    items.append(RoutineItem(stepID: step.id, title: name, symbol: step.symbol, phase: .focus, duration: nil, estimate: focus, endsAutomatically: false))
                    items.append(RoutineItem(stepID: step.id, title: String(localized: "Pause"), symbol: "cup.and.saucer.fill", phase: .shortBreak, duration: nil, estimate: s.breakDuration(forFocus: focus), endsAutomatically: true, flowmodoro: s))
                case .pomodoro, .routine:
                    let p = step.focusPomodoro
                    let count = p.totalSessions ?? 1
                    for i in 1...count {
                        let f = p.focusMinutes * 60
                        items.append(RoutineItem(stepID: step.id, title: name, symbol: step.symbol, phase: .focus, duration: f, estimate: f, endsAutomatically: true))
                        if i < count {
                            let long = p.longBreakEnabled && i % p.focusesBeforeLongBreak == 0
                            let phase: Phase = long ? .longBreak : .shortBreak
                            let d = p.duration(for: phase)
                            items.append(RoutineItem(stepID: step.id, title: String(localized: "Pause"), symbol: "cup.and.saucer.fill", phase: phase, duration: d, estimate: d, endsAutomatically: true))
                        }
                    }
                }
            }
        }
        return items
    }
}

// MARK: - Planification

/// Planification d'une routine : jours de la semaine et heure de début **ou** de fin visée.
public struct RoutineSchedule: Codable, Equatable, Hashable, Sendable {
    public enum Anchor: String, Codable, CaseIterable, Hashable, Sendable {
        case start
        case end
    }

    /// Jours au format `Calendar` (1 = dimanche … 7 = samedi).
    public var weekdays: Set<Int>
    public var anchor: Anchor
    public var hour: Int
    public var minute: Int
    public var reminderEnabled: Bool

    public init(weekdays: Set<Int> = [2, 3, 4, 5, 6], anchor: Anchor = .start, hour: Int = 7, minute: Int = 0, reminderEnabled: Bool = true) {
        self.weekdays = weekdays.filter { (1...7).contains($0) }
        self.anchor = anchor
        self.hour = hour.clamped(to: 0...23)
        self.minute = minute.clamped(to: 0...59)
        self.reminderEnabled = reminderEnabled
    }

    /// Heure de début (heure, minute) pour une routine de durée donnée.
    /// Avec une heure de fin visée, on recule de la durée prévue.
    public func startTime(forDuration duration: TimeInterval) -> (hour: Int, minute: Int) {
        guard anchor == .end else { return (hour, minute) }
        let target = hour * 60 + minute
        var start = target - Int((duration / 60).rounded(.up))
        start = ((start % 1440) + 1440) % 1440
        return (start / 60, start % 60)
    }

    /// Le rappel tombe-t-il la veille ? (heure de fin tôt et routine longue)
    public func startsPreviousDay(forDuration duration: TimeInterval) -> Bool {
        anchor == .end && hour * 60 + minute - Int((duration / 60).rounded(.up)) < 0
    }
}
