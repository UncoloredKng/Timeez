import Foundation

/// Préférences de l'utilisateur, partagées entre ses appareils via
/// `NSUbiquitousKeyValueStore` (iCloud clé-valeur), avec copie locale.
public struct Preferences: Codable, Equatable, Sendable {
    /// Mode du lancement rapide (sans template).
    public var mode: TimerMode
    /// Réglages du lancement rapide.
    public var pomodoro: PomodoroSettings
    public var flowmodoro: FlowmodoroSettings
    /// Objectif quotidien de focus, en minutes.
    public var dailyGoalMinutes: Double
    /// Plafond quotidien de focus, en minutes ; `nil` = pas de plafond.
    public var dailyCapMinutes: Double?
    /// Alerte douce après un long moment sans vraie pause.
    public var breakReminderEnabled: Bool
    /// Contrôle « Toujours concentré ? » pendant les focus.
    public var focusCheckEnabled: Bool
    /// Minutes de focus entre deux contrôles.
    public var focusCheckMinutes: Double
    public var updatedAt: Date

    public static let goalRange: ClosedRange<Double> = 30...720

    public init(
        mode: TimerMode = .pomodoro,
        pomodoro: PomodoroSettings = .standard,
        flowmodoro: FlowmodoroSettings = .standard,
        dailyGoalMinutes: Double = 240,
        dailyCapMinutes: Double? = 360,
        breakReminderEnabled: Bool = true,
        focusCheckEnabled: Bool = true,
        focusCheckMinutes: Double = 25,
        updatedAt: Date = .distantPast
    ) {
        self.mode = mode == .routine ? .pomodoro : mode
        self.pomodoro = pomodoro
        self.flowmodoro = flowmodoro
        self.dailyGoalMinutes = dailyGoalMinutes.clamped(to: Self.goalRange)
        self.dailyCapMinutes = dailyCapMinutes.map { $0.clamped(to: Self.goalRange) }
        self.breakReminderEnabled = breakReminderEnabled
        self.focusCheckEnabled = focusCheckEnabled
        self.focusCheckMinutes = focusCheckMinutes.clamped(to: FocusCheck.intervalRange)
        self.updatedAt = updatedAt
    }

    /// Contrôle « Toujours concentré ? », ou `nil` s'il est désactivé.
    public var focusCheck: FocusCheck? {
        focusCheckEnabled ? FocusCheck(intervalMinutes: focusCheckMinutes) : nil
    }

    /// Configuration d'un lancement rapide (sans template).
    public var quickConfig: SessionConfig {
        SessionConfig(mode: mode, pomodoro: pomodoro, flowmodoro: flowmodoro, title: String(localized: "Lancement rapide"))
    }

    /// Stratégie correspondant à un mode, avec les réglages du lancement rapide.
    public func strategy(for mode: TimerMode) -> SessionStrategy {
        var config = quickConfig
        config.mode = mode
        return config.makeStrategy()
    }

    private enum CodingKeys: String, CodingKey {
        case mode, pomodoro, flowmodoro, dailyGoalMinutes, dailyCapMinutes, hasCap, breakReminderEnabled, focusCheckEnabled, focusCheckMinutes, updatedAt
        case autoStartNext, version
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(2, forKey: .version)
        try c.encode(mode, forKey: .mode)
        try c.encode(pomodoro, forKey: .pomodoro)
        try c.encode(flowmodoro, forKey: .flowmodoro)
        try c.encode(dailyGoalMinutes, forKey: .dailyGoalMinutes)
        try c.encodeIfPresent(dailyCapMinutes, forKey: .dailyCapMinutes)
        try c.encode(dailyCapMinutes != nil, forKey: .hasCap)
        try c.encode(breakReminderEnabled, forKey: .breakReminderEnabled)
        try c.encode(focusCheckEnabled, forKey: .focusCheckEnabled)
        try c.encode(focusCheckMinutes, forKey: .focusCheckMinutes)
        try c.encode(updatedAt, forKey: .updatedAt)
    }

    /// Décodage tolérant : les préférences des versions précédentes restent lisibles.
    /// L'ancien réglage unique « Enchaîner automatiquement » est réparti sur les nouveaux.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Preferences()
        var pomodoro = try c.decodeIfPresent(PomodoroSettings.self, forKey: .pomodoro) ?? .standard
        var flowmodoro = try c.decodeIfPresent(FlowmodoroSettings.self, forKey: .flowmodoro) ?? .standard
        let version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        if version < 2, let legacy = try c.decodeIfPresent(Bool.self, forKey: .autoStartNext) {
            pomodoro.autoStartBreak = legacy
            pomodoro.autoStartFocus = legacy
            flowmodoro.autoStartFocus = legacy
        }
        let hasCap = try c.decodeIfPresent(Bool.self, forKey: .hasCap) ?? true
        self.init(
            mode: (try? c.decodeIfPresent(TimerMode.self, forKey: .mode)) ?? .pomodoro,
            pomodoro: pomodoro,
            flowmodoro: flowmodoro,
            dailyGoalMinutes: try c.decodeIfPresent(Double.self, forKey: .dailyGoalMinutes) ?? d.dailyGoalMinutes,
            dailyCapMinutes: hasCap ? (try c.decodeIfPresent(Double.self, forKey: .dailyCapMinutes) ?? d.dailyCapMinutes) : nil,
            breakReminderEnabled: try c.decodeIfPresent(Bool.self, forKey: .breakReminderEnabled) ?? d.breakReminderEnabled,
            focusCheckEnabled: try c.decodeIfPresent(Bool.self, forKey: .focusCheckEnabled) ?? d.focusCheckEnabled,
            focusCheckMinutes: try c.decodeIfPresent(Double.self, forKey: .focusCheckMinutes) ?? d.focusCheckMinutes,
            updatedAt: try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast
        )
    }
}

public final class PreferencesStore: @unchecked Sendable {
    private static let key = "timeez.preferences"
    private let local: UserDefaults
    private let cloud: NSUbiquitousKeyValueStore?
    private var observer: NSObjectProtocol?

    /// Appelé quand un autre appareil a modifié les préférences.
    public var onRemoteChange: (@MainActor (Preferences) -> Void)?

    public init(local: UserDefaults = .standard, useICloud: Bool = true) {
        self.local = local
        self.cloud = useICloud ? NSUbiquitousKeyValueStore.default : nil
        if let cloud {
            observer = NotificationCenter.default.addObserver(
                forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: cloud,
                queue: .main
            ) { [weak self] _ in
                guard let self, let remote = self.decode(self.cloud?.data(forKey: Self.key)) else { return }
                self.local.set(self.cloud?.data(forKey: Self.key), forKey: Self.key)
                MainActor.assumeIsolated { self.onRemoteChange?(remote) }
            }
            cloud.synchronize()
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    public func load() -> Preferences {
        let candidates = [decode(local.data(forKey: Self.key)), decode(cloud?.data(forKey: Self.key))].compactMap { $0 }
        return candidates.max(by: { $0.updatedAt < $1.updatedAt }) ?? Preferences()
    }

    public func save(_ preferences: Preferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        local.set(data, forKey: Self.key)
        cloud?.set(data, forKey: Self.key)
    }

    private func decode(_ data: Data?) -> Preferences? {
        data.flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
    }
}
