import Foundation

/// Type de phase du timer.
public enum Phase: String, Codable, Sendable, CaseIterable {
    case focus
    case shortBreak
    case longBreak

    public var isBreak: Bool { self != .focus }
}

/// Méthode de travail. Seul `.pomodoro` est implémenté pour l'instant ;
/// `.flowmodoro` est réservé (voir docs/architecture.md).
public enum TimerMode: String, Codable, Sendable, CaseIterable {
    case pomodoro
    case flowmodoro
}

/// État complet et partagé du timer.
///
/// Principe clé : on ne stocke **jamais** un décompte qui se met à jour chaque seconde.
/// On stocke des horodatages (`startedAt`) et du temps déjà accumulé (`accumulated`).
/// Chaque appareil recalcule le temps restant à partir de sa propre horloge,
/// ce qui rend la synchronisation exacte et peu bavarde : un changement d'état
/// (démarrer, pause, reprise…) = une seule écriture CloudKit.
public struct TimerSnapshot: Codable, Equatable, Sendable {
    public var mode: TimerMode
    public var phase: Phase

    /// Durée prévue de la phase. `nil` = phase qui compte vers le haut
    /// (utile pour le focus Flowmodoro, sans fin prévue).
    public var plannedDuration: TimeInterval?

    /// Instant où la phase a été (re)lancée. `nil` = en pause ou pas démarrée.
    public var startedAt: Date?

    /// Temps écoulé avant le dernier `startedAt` (cumul des segments avant pause).
    public var accumulated: TimeInterval

    /// Nombre de phases de focus terminées dans le cycle en cours.
    public var completedFocusCount: Int

    /// Horodatage de la dernière modification, utilisé pour résoudre les conflits
    /// entre appareils (le plus récent gagne).
    public var updatedAt: Date

    /// Identifiant de l'appareil auteur de la dernière modification.
    public var updatedBy: String

    public init(
        mode: TimerMode = .pomodoro,
        phase: Phase = .focus,
        plannedDuration: TimeInterval?,
        startedAt: Date? = nil,
        accumulated: TimeInterval = 0,
        completedFocusCount: Int = 0,
        updatedAt: Date = .distantPast,
        updatedBy: String = ""
    ) {
        self.mode = mode
        self.phase = phase
        self.plannedDuration = plannedDuration
        self.startedAt = startedAt
        self.accumulated = accumulated
        self.completedFocusCount = completedFocusCount
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
    }

    // MARK: - Valeurs dérivées (calculées à un instant `now`)

    public var isRunning: Bool { startedAt != nil }

    /// La phase n'a jamais été lancée.
    public var isIdle: Bool { startedAt == nil && accumulated == 0 }

    /// La phase est en pause (lancée puis arrêtée).
    public var isPaused: Bool { startedAt == nil && accumulated > 0 }

    public func elapsed(at now: Date) -> TimeInterval {
        let running = startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        return accumulated + running
    }

    /// Temps restant, ou `nil` si la phase n'a pas de durée prévue.
    public func remaining(at now: Date) -> TimeInterval? {
        guard let plannedDuration else { return nil }
        return max(0, plannedDuration - elapsed(at: now))
    }

    /// Progression entre 0 et 1 (0 si pas de durée prévue).
    public func progress(at now: Date) -> Double {
        guard let plannedDuration, plannedDuration > 0 else { return 0 }
        return min(1, elapsed(at: now) / plannedDuration)
    }

    /// La phase a atteint sa durée prévue.
    public func isFinished(at now: Date) -> Bool {
        guard let plannedDuration else { return false }
        return elapsed(at: now) >= plannedDuration
    }

    /// Instant de fin prévu si le timer tourne (sert aux notifications locales).
    public var endDate: Date? {
        guard let startedAt, let plannedDuration else { return nil }
        return startedAt.addingTimeInterval(plannedDuration - accumulated)
    }
}
