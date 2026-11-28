import Foundation

// MARK: - Pomodoro

/// Réglages du Pomodoro.
public struct PomodoroSettings: Codable, Equatable, Hashable, Sendable {
    public static let focusRange: ClosedRange<Double> = 1...180
    public static let shortBreakRange: ClosedRange<Double> = 1...60
    public static let longBreakRange: ClosedRange<Double> = 1...90
    public static let focusesBeforeLongBreakRange: ClosedRange<Int> = 2...10
    public static let totalSessionsRange: ClosedRange<Int> = 1...20

    public var focusMinutes: Double
    public var shortBreakMinutes: Double
    public var longBreakMinutes: Double
    /// La pause longue peut être désactivée : on n'enchaîne alors que des pauses courtes.
    public var longBreakEnabled: Bool
    public var focusesBeforeLongBreak: Int
    /// Nombre total de focus de la session ; `nil` = illimité.
    public var totalSessions: Int?
    /// Enchaînement automatique focus → pause.
    public var autoStartBreak: Bool
    /// Enchaînement automatique pause → focus.
    public var autoStartFocus: Bool

    public init(
        focusMinutes: Double = 25,
        shortBreakMinutes: Double = 5,
        longBreakMinutes: Double = 15,
        longBreakEnabled: Bool = true,
        focusesBeforeLongBreak: Int = 4,
        totalSessions: Int? = nil,
        autoStartBreak: Bool = true,
        autoStartFocus: Bool = false
    ) {
        self.focusMinutes = focusMinutes.clamped(to: Self.focusRange)
        self.shortBreakMinutes = shortBreakMinutes.clamped(to: Self.shortBreakRange)
        self.longBreakMinutes = longBreakMinutes.clamped(to: Self.longBreakRange)
        self.longBreakEnabled = longBreakEnabled
        self.focusesBeforeLongBreak = focusesBeforeLongBreak.clamped(to: Self.focusesBeforeLongBreakRange)
        self.totalSessions = totalSessions.map { $0.clamped(to: Self.totalSessionsRange) }
        self.autoStartBreak = autoStartBreak
        self.autoStartFocus = autoStartFocus
    }

    public static let standard = PomodoroSettings()

    public func duration(for phase: Phase) -> TimeInterval {
        switch phase {
        case .focus, .step: focusMinutes * 60
        case .shortBreak: shortBreakMinutes * 60
        case .longBreak: longBreakMinutes * 60
        }
    }

    private enum CodingKeys: String, CodingKey {
        case focusMinutes, shortBreakMinutes, longBreakMinutes, longBreakEnabled
        case focusesBeforeLongBreak, totalSessions, autoStartBreak, autoStartFocus
    }

    /// Décodage tolérant : les réglages enregistrés par les versions précédentes restent lisibles.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.standard
        self.init(
            focusMinutes: try c.decodeIfPresent(Double.self, forKey: .focusMinutes) ?? d.focusMinutes,
            shortBreakMinutes: try c.decodeIfPresent(Double.self, forKey: .shortBreakMinutes) ?? d.shortBreakMinutes,
            longBreakMinutes: try c.decodeIfPresent(Double.self, forKey: .longBreakMinutes) ?? d.longBreakMinutes,
            longBreakEnabled: try c.decodeIfPresent(Bool.self, forKey: .longBreakEnabled) ?? d.longBreakEnabled,
            focusesBeforeLongBreak: try c.decodeIfPresent(Int.self, forKey: .focusesBeforeLongBreak) ?? d.focusesBeforeLongBreak,
            totalSessions: try c.decodeIfPresent(Int.self, forKey: .totalSessions),
            autoStartBreak: try c.decodeIfPresent(Bool.self, forKey: .autoStartBreak) ?? d.autoStartBreak,
            autoStartFocus: try c.decodeIfPresent(Bool.self, forKey: .autoStartFocus) ?? d.autoStartFocus
        )
    }
}

// MARK: - Flowmodoro

/// Arrondi appliqué à la pause Flowmodoro.
public enum BreakRounding: String, Codable, CaseIterable, Hashable, Sendable {
    case none
    case minute
    case fiveMinutes

    var unit: TimeInterval {
        switch self {
        case .none: 1
        case .minute: 60
        case .fiveMinutes: 300
        }
    }
}

/// Réglages du Flowmodoro.
public struct FlowmodoroSettings: Codable, Equatable, Hashable, Sendable {
    public static let ratioRange: ClosedRange<Double> = 2...10
    public static let minimumBreakRange: ClosedRange<Double> = 0...15
    public static let maximumBreakRange: ClosedRange<Double> = 5...60
    public static let longFocusReminderRange: ClosedRange<Double> = 45...180

    /// La pause vaut le temps de focus divisé par ce ratio (5 : 50 min de focus → 10 min de pause).
    public var breakRatio: Double
    /// Pause minimale, même après un focus très court.
    public var minimumBreakMinutes: Double
    /// Pause maximale ; `nil` = sans limite.
    public var maximumBreakMinutes: Double?
    public var rounding: BreakRounding
    /// Rappel doux après un long focus ; `nil` = désactivé. Le timer n'est jamais arrêté.
    public var longFocusReminderMinutes: Double?
    /// Enchaînement automatique pause → focus.
    public var autoStartFocus: Bool

    public init(
        breakRatio: Double = 5,
        minimumBreakMinutes: Double = 2,
        maximumBreakMinutes: Double? = 30,
        rounding: BreakRounding = .minute,
        longFocusReminderMinutes: Double? = 90,
        autoStartFocus: Bool = false
    ) {
        self.breakRatio = breakRatio.clamped(to: Self.ratioRange)
        self.minimumBreakMinutes = minimumBreakMinutes.clamped(to: Self.minimumBreakRange)
        self.maximumBreakMinutes = maximumBreakMinutes.map { $0.clamped(to: Self.maximumBreakRange) }
        self.rounding = rounding
        self.longFocusReminderMinutes = longFocusReminderMinutes.map { $0.clamped(to: Self.longFocusReminderRange) }
        self.autoStartFocus = autoStartFocus
    }

    public static let standard = FlowmodoroSettings()

    /// Pause gagnée pour un temps de focus : `clamp(focus / ratio, min, max)` puis arrondi.
    /// L'arrondi ne fait jamais passer sous le minimum ni au-dessus du maximum.
    public func breakDuration(forFocus focusElapsed: TimeInterval) -> TimeInterval {
        let minimum = minimumBreakMinutes * 60
        let maximum = maximumBreakMinutes.map { $0 * 60 }
        var value = max(0, focusElapsed) / breakRatio
        value = max(value, minimum)
        if let maximum { value = min(value, maximum) }
        let unit = rounding.unit
        var rounded = (value / unit).rounded() * unit
        if rounded < minimum { rounded = (minimum / unit).rounded(.up) * unit }
        if let maximum, rounded > maximum { rounded = max(unit, (maximum / unit).rounded(.down) * unit) }
        return rounded
    }

    private enum CodingKeys: String, CodingKey {
        case breakRatio, minimumBreakMinutes, maximumBreakMinutes, rounding, longFocusReminderMinutes, autoStartFocus
        case hasMaximum, hasReminder
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(breakRatio, forKey: .breakRatio)
        try c.encode(minimumBreakMinutes, forKey: .minimumBreakMinutes)
        try c.encodeIfPresent(maximumBreakMinutes, forKey: .maximumBreakMinutes)
        try c.encode(maximumBreakMinutes != nil, forKey: .hasMaximum)
        try c.encode(rounding, forKey: .rounding)
        try c.encodeIfPresent(longFocusReminderMinutes, forKey: .longFocusReminderMinutes)
        try c.encode(longFocusReminderMinutes != nil, forKey: .hasReminder)
        try c.encode(autoStartFocus, forKey: .autoStartFocus)
    }

    /// Décodage tolérant (réglages de la version précédente sans arrondi ni rappel).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.standard
        let hasMaximum = try c.decodeIfPresent(Bool.self, forKey: .hasMaximum) ?? true
        let hasReminder = try c.decodeIfPresent(Bool.self, forKey: .hasReminder) ?? true
        self.init(
            breakRatio: try c.decodeIfPresent(Double.self, forKey: .breakRatio) ?? d.breakRatio,
            minimumBreakMinutes: try c.decodeIfPresent(Double.self, forKey: .minimumBreakMinutes) ?? d.minimumBreakMinutes,
            maximumBreakMinutes: hasMaximum ? (try c.decodeIfPresent(Double.self, forKey: .maximumBreakMinutes) ?? d.maximumBreakMinutes) : nil,
            rounding: try c.decodeIfPresent(BreakRounding.self, forKey: .rounding) ?? d.rounding,
            longFocusReminderMinutes: hasReminder ? (try c.decodeIfPresent(Double.self, forKey: .longFocusReminderMinutes) ?? d.longFocusReminderMinutes) : nil,
            autoStartFocus: try c.decodeIfPresent(Bool.self, forKey: .autoStartFocus) ?? d.autoStartFocus
        )
    }
}

// MARK: - Utilitaires

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
