import Foundation

/// Décide de l'enchaînement des phases et de leur durée.
///
/// C'est le point d'extension prévu pour le Flowmodoro : une future
/// `FlowmodoroStrategy` renverra un focus sans durée (`nil`, compte vers le haut)
/// et une pause calculée à partir du temps de focus réellement effectué.
public protocol SessionStrategy: Sendable {
    var mode: TimerMode { get }

    /// Durée de la toute première phase de focus.
    func initialFocusDuration() -> TimeInterval?

    /// Phase suivante et sa durée, à partir de la phase qui se termine.
    /// - Parameters:
    ///   - snapshot: l'état au moment de la transition.
    ///   - focusElapsed: temps de focus réellement effectué dans la phase qui se termine
    ///     (0 si la phase terminée était une pause).
    func next(after snapshot: TimerSnapshot, focusElapsed: TimeInterval) -> (phase: Phase, duration: TimeInterval?, completedFocusCount: Int)
}

/// Réglages du Pomodoro classique.
public struct PomodoroSettings: Codable, Equatable, Sendable {
    public var focusMinutes: Double
    public var shortBreakMinutes: Double
    public var longBreakMinutes: Double
    public var focusesBeforeLongBreak: Int

    public init(focusMinutes: Double = 25, shortBreakMinutes: Double = 5, longBreakMinutes: Double = 15, focusesBeforeLongBreak: Int = 4) {
        self.focusMinutes = focusMinutes
        self.shortBreakMinutes = shortBreakMinutes
        self.longBreakMinutes = longBreakMinutes
        self.focusesBeforeLongBreak = max(1, focusesBeforeLongBreak)
    }

    public static let standard = PomodoroSettings()

    public func duration(for phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: focusMinutes * 60
        case .shortBreak: shortBreakMinutes * 60
        case .longBreak: longBreakMinutes * 60
        }
    }
}

/// Pomodoro classique : focus → pause courte, et pause longue tous les N focus.
public struct PomodoroStrategy: SessionStrategy {
    public let settings: PomodoroSettings
    public var mode: TimerMode { .pomodoro }

    public init(settings: PomodoroSettings = .standard) {
        self.settings = settings
    }

    public func initialFocusDuration() -> TimeInterval? {
        settings.duration(for: .focus)
    }

    public func next(after snapshot: TimerSnapshot, focusElapsed: TimeInterval) -> (phase: Phase, duration: TimeInterval?, completedFocusCount: Int) {
        switch snapshot.phase {
        case .focus:
            let count = snapshot.completedFocusCount + 1
            let phase: Phase = count % settings.focusesBeforeLongBreak == 0 ? .longBreak : .shortBreak
            return (phase, settings.duration(for: phase), count)
        case .shortBreak:
            return (.focus, settings.duration(for: .focus), snapshot.completedFocusCount)
        case .longBreak:
            // Un nouveau cycle commence après la pause longue.
            return (.focus, settings.duration(for: .focus), 0)
        }
    }
}

// FlowmodoroStrategy : volontairement non implémentée (voir docs/architecture.md).
