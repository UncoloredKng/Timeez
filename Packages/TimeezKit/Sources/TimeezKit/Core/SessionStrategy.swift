import Foundation

/// Phase suivante décidée par une stratégie.
public struct PhaseTransition: Equatable, Sendable {
    public var phase: Phase
    public var duration: TimeInterval?
    public var completedFocusCount: Int
    /// Routine : index de l'élément dans `TimerSnapshot.routineItems`.
    public var itemIndex: Int

    public init(phase: Phase, duration: TimeInterval?, completedFocusCount: Int, itemIndex: Int = 0) {
        self.phase = phase
        self.duration = duration
        self.completedFocusCount = completedFocusCount
        self.itemIndex = itemIndex
    }
}

/// Décide de l'enchaînement des phases et de leur durée.
///
/// Trois implémentations : `PomodoroStrategy` (durées fixes), `FlowmodoroStrategy`
/// (focus sans durée qui compte vers le haut, pause calculée à partir du focus effectué)
/// et `RoutineStrategy` (suite d'étapes).
public protocol SessionStrategy: Sendable {
    var mode: TimerMode { get }

    /// Première phase de la session.
    func initialPhase() -> PhaseTransition

    /// Phase suivante, à partir de la phase qui se termine ; `nil` = la session est terminée.
    /// - Parameters:
    ///   - snapshot: l'état au moment de la transition.
    ///   - focusElapsed: temps de focus réellement effectué dans la phase qui se termine
    ///     (0 si la phase terminée n'était pas un focus).
    func next(after snapshot: TimerSnapshot, focusElapsed: TimeInterval) -> PhaseTransition?
}

/// Pomodoro : focus → pause courte, pause longue tous les N focus (si activée),
/// arrêt après le nombre total de sessions (si défini).
public struct PomodoroStrategy: SessionStrategy {
    public let settings: PomodoroSettings
    public var mode: TimerMode { .pomodoro }

    public init(settings: PomodoroSettings = .standard) {
        self.settings = settings
    }

    public func initialPhase() -> PhaseTransition {
        PhaseTransition(phase: .focus, duration: settings.duration(for: .focus), completedFocusCount: 0)
    }

    public func next(after snapshot: TimerSnapshot, focusElapsed: TimeInterval) -> PhaseTransition? {
        switch snapshot.phase {
        case .focus, .step:
            let count = snapshot.completedFocusCount + 1
            if let total = settings.totalSessions, count >= total { return nil }
            let long = settings.longBreakEnabled && count % settings.focusesBeforeLongBreak == 0
            let phase: Phase = long ? .longBreak : .shortBreak
            return PhaseTransition(phase: phase, duration: settings.duration(for: phase), completedFocusCount: count)
        case .shortBreak, .longBreak:
            return PhaseTransition(phase: .focus, duration: settings.duration(for: .focus), completedFocusCount: snapshot.completedFocusCount)
        }
    }
}

/// Flowmodoro : le focus compte vers le haut, sans fin prévue. Quand l'utilisateur
/// décroche, il prend une pause proportionnelle au temps de focus effectué.
public struct FlowmodoroStrategy: SessionStrategy {
    public let settings: FlowmodoroSettings
    public var mode: TimerMode { .flowmodoro }

    public init(settings: FlowmodoroSettings = .standard) {
        self.settings = settings
    }

    public func initialPhase() -> PhaseTransition {
        PhaseTransition(phase: .focus, duration: nil, completedFocusCount: 0)
    }

    public func next(after snapshot: TimerSnapshot, focusElapsed: TimeInterval) -> PhaseTransition? {
        switch snapshot.phase {
        case .focus, .step:
            return PhaseTransition(phase: .shortBreak, duration: settings.breakDuration(forFocus: focusElapsed), completedFocusCount: snapshot.completedFocusCount + 1)
        case .shortBreak, .longBreak:
            return PhaseTransition(phase: .focus, duration: nil, completedFocusCount: snapshot.completedFocusCount)
        }
    }
}

/// Routine : déroule les éléments de `TimerSnapshot.routineItems` dans l'ordre.
public struct RoutineStrategy: SessionStrategy {
    public let plan: RoutinePlan
    public var mode: TimerMode { .routine }

    public init(plan: RoutinePlan) {
        self.plan = plan
    }

    public func initialPhase() -> PhaseTransition {
        guard let first = plan.items.first else {
            return PhaseTransition(phase: .step, duration: nil, completedFocusCount: 0)
        }
        return Self.transition(to: first, index: 0, focusElapsed: 0, count: 0)
    }

    public func next(after snapshot: TimerSnapshot, focusElapsed: TimeInterval) -> PhaseTransition? {
        let index = snapshot.itemIndex + 1
        guard snapshot.routineItems.indices.contains(index) else { return nil }
        let count = snapshot.completedFocusCount + (snapshot.phase == .focus ? 1 : 0)
        return Self.transition(to: snapshot.routineItems[index], index: index, focusElapsed: focusElapsed, count: count)
    }

    static func transition(to item: RoutineItem, index: Int, focusElapsed: TimeInterval, count: Int) -> PhaseTransition {
        let duration = item.flowmodoro.map { $0.breakDuration(forFocus: focusElapsed) } ?? item.duration
        return PhaseTransition(phase: item.phase, duration: duration, completedFocusCount: count, itemIndex: index)
    }
}
