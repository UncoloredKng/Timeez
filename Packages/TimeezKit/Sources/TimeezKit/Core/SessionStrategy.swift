import Foundation

/// Décide de l'enchaînement des phases et de leur durée.
///
/// Deux implémentations : `PomodoroStrategy` (durées fixes) et `FlowmodoroStrategy`
/// (focus sans durée qui compte vers le haut, pause calculée à partir du focus effectué).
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

/// Réglages du Flowmodoro.
public struct FlowmodoroSettings: Codable, Equatable, Sendable {
    /// Plages autorisées pour le ratio dans l'interface.
    public static let ratioRange: ClosedRange<Double> = 2...10

    /// La pause vaut le temps de focus divisé par ce ratio (5 : 50 min de focus → 10 min de pause).
    public var breakRatio: Double
    /// Pause minimale, même après un focus très court.
    public var minimumBreakMinutes: Double
    /// Pause maximale, même après un très long focus.
    public var maximumBreakMinutes: Double

    public init(breakRatio: Double = 5, minimumBreakMinutes: Double = 1, maximumBreakMinutes: Double = 30) {
        self.breakRatio = min(max(breakRatio, Self.ratioRange.lowerBound), Self.ratioRange.upperBound)
        self.minimumBreakMinutes = max(0, minimumBreakMinutes)
        self.maximumBreakMinutes = max(self.minimumBreakMinutes, maximumBreakMinutes)
    }

    public static let standard = FlowmodoroSettings()

    /// Durée de pause gagnée pour un temps de focus donné, bornée entre le minimum et le maximum.
    public func breakDuration(forFocus focusElapsed: TimeInterval) -> TimeInterval {
        let raw = (max(0, focusElapsed) / breakRatio).rounded()
        return min(max(raw, minimumBreakMinutes * 60), maximumBreakMinutes * 60)
    }

    private enum CodingKeys: String, CodingKey { case breakRatio, minimumBreakMinutes, maximumBreakMinutes }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.standard
        self.init(
            breakRatio: try c.decodeIfPresent(Double.self, forKey: .breakRatio) ?? d.breakRatio,
            minimumBreakMinutes: try c.decodeIfPresent(Double.self, forKey: .minimumBreakMinutes) ?? d.minimumBreakMinutes,
            maximumBreakMinutes: try c.decodeIfPresent(Double.self, forKey: .maximumBreakMinutes) ?? d.maximumBreakMinutes
        )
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

    public func initialFocusDuration() -> TimeInterval? { nil }

    public func next(after snapshot: TimerSnapshot, focusElapsed: TimeInterval) -> (phase: Phase, duration: TimeInterval?, completedFocusCount: Int) {
        switch snapshot.phase {
        case .focus:
            return (.shortBreak, settings.breakDuration(forFocus: focusElapsed), snapshot.completedFocusCount + 1)
        case .shortBreak, .longBreak:
            return (.focus, nil, snapshot.completedFocusCount)
        }
    }
}
