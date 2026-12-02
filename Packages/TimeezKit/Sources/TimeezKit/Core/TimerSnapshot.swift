import Foundation

/// Type de phase du timer.
public enum Phase: String, Codable, Sendable, CaseIterable {
    case focus
    case shortBreak
    case longBreak
    /// Étape de routine (tâche minutée ou à cocher).
    case step

    public var isBreak: Bool { self == .shortBreak || self == .longBreak }
}

/// Méthode de travail.
public enum TimerMode: String, Codable, Sendable, CaseIterable, Hashable {
    case pomodoro
    case flowmodoro
    case routine

    /// Modes proposés pour un template de focus.
    public static let focusModes: [TimerMode] = [.pomodoro, .flowmodoro]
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
    /// (focus Flowmodoro, tâche à cocher).
    public var plannedDuration: TimeInterval?

    /// Instant où la phase a été (re)lancée. `nil` = en pause ou pas démarrée.
    public var startedAt: Date?

    /// Temps écoulé avant le dernier `startedAt` (cumul des segments avant pause).
    public var accumulated: TimeInterval

    /// Nombre de phases de focus terminées dans la session.
    public var completedFocusCount: Int

    /// Horodatage de la dernière modification, utilisé pour résoudre les conflits
    /// entre appareils (le plus récent gagne).
    public var updatedAt: Date

    /// Identifiant de l'appareil auteur de la dernière modification.
    public var updatedBy: String

    // MARK: Session

    /// Réglages figés de la session en cours (template, intention, étiquette…).
    public var config: SessionConfig
    /// Identifiant de la session (pour l'historique).
    public var sessionID: UUID
    /// Premier lancement de la session.
    public var sessionStartedAt: Date?
    /// Premier lancement de la phase en cours (début du segment d'historique).
    public var phaseStartedAt: Date?
    /// La session est terminée (arrêtée, ou nombre de sessions atteint).
    public var isOver: Bool

    // MARK: Routine

    /// Éléments de la routine en cours, dans l'ordre d'exécution (les reports vont à la fin).
    public var routineItems: [RoutineItem]
    /// Index de l'élément en cours dans `routineItems`.
    public var itemIndex: Int
    /// Avance (> 0) ou retard (< 0) cumulé sur les éléments terminés.
    public var scheduleDelta: TimeInterval

    /// Dernière réponse « Oui, je continue » au contrôle « Toujours concentré ? ».
    public var focusConfirmedAt: Date?

    /// Session affichée juste avant celle-ci sur l'appareil qui l'a lancée.
    /// Un autre appareil qui reçoit cette session sait ainsi si sa propre session en cours
    /// a bien été clôturée par l'appareil qui l'a remplacée (sinon il la clôture lui-même).
    public var previousSessionID: UUID?

    public init(
        mode: TimerMode = .pomodoro,
        phase: Phase = .focus,
        plannedDuration: TimeInterval?,
        startedAt: Date? = nil,
        accumulated: TimeInterval = 0,
        completedFocusCount: Int = 0,
        updatedAt: Date = .distantPast,
        updatedBy: String = "",
        config: SessionConfig? = nil,
        sessionID: UUID = UUID(),
        sessionStartedAt: Date? = nil,
        phaseStartedAt: Date? = nil,
        isOver: Bool = false,
        routineItems: [RoutineItem] = [],
        itemIndex: Int = 0,
        scheduleDelta: TimeInterval = 0,
        focusConfirmedAt: Date? = nil,
        previousSessionID: UUID? = nil
    ) {
        self.mode = mode
        self.phase = phase
        self.plannedDuration = plannedDuration
        self.startedAt = startedAt
        self.accumulated = accumulated
        self.completedFocusCount = completedFocusCount
        self.updatedAt = updatedAt
        self.updatedBy = updatedBy
        self.config = config ?? SessionConfig(mode: mode)
        self.sessionID = sessionID
        self.sessionStartedAt = sessionStartedAt
        self.phaseStartedAt = phaseStartedAt
        self.isOver = isOver
        self.routineItems = routineItems
        self.itemIndex = itemIndex
        self.scheduleDelta = scheduleDelta
        self.focusConfirmedAt = focusConfirmedAt
        self.previousSessionID = previousSessionID
    }

    private enum CodingKeys: String, CodingKey {
        case mode, phase, plannedDuration, startedAt, accumulated, completedFocusCount, updatedAt, updatedBy
        case config, sessionID, sessionStartedAt, phaseStartedAt, isOver, routineItems, itemIndex, scheduleDelta, focusConfirmedAt, previousSessionID
    }

    /// Décodage tolérant : un état enregistré par une version précédente reste lisible.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let mode = try c.decodeIfPresent(TimerMode.self, forKey: .mode) ?? .pomodoro
        self.init(
            mode: mode,
            phase: try c.decodeIfPresent(Phase.self, forKey: .phase) ?? .focus,
            plannedDuration: try c.decodeIfPresent(TimeInterval.self, forKey: .plannedDuration),
            startedAt: try c.decodeIfPresent(Date.self, forKey: .startedAt),
            accumulated: try c.decodeIfPresent(TimeInterval.self, forKey: .accumulated) ?? 0,
            completedFocusCount: try c.decodeIfPresent(Int.self, forKey: .completedFocusCount) ?? 0,
            updatedAt: try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? .distantPast,
            updatedBy: try c.decodeIfPresent(String.self, forKey: .updatedBy) ?? "",
            config: try c.decodeIfPresent(SessionConfig.self, forKey: .config),
            sessionID: try c.decodeIfPresent(UUID.self, forKey: .sessionID) ?? UUID(),
            sessionStartedAt: try c.decodeIfPresent(Date.self, forKey: .sessionStartedAt),
            phaseStartedAt: try c.decodeIfPresent(Date.self, forKey: .phaseStartedAt),
            isOver: try c.decodeIfPresent(Bool.self, forKey: .isOver) ?? false,
            routineItems: try c.decodeIfPresent([RoutineItem].self, forKey: .routineItems) ?? [],
            itemIndex: try c.decodeIfPresent(Int.self, forKey: .itemIndex) ?? 0,
            scheduleDelta: try c.decodeIfPresent(TimeInterval.self, forKey: .scheduleDelta) ?? 0,
            focusConfirmedAt: try c.decodeIfPresent(Date.self, forKey: .focusConfirmedAt),
            previousSessionID: try c.decodeIfPresent(UUID.self, forKey: .previousSessionID)
        )
    }

    // MARK: - Valeurs dérivées (calculées à un instant `now`)

    public var isRunning: Bool { startedAt != nil }

    /// La phase n'a jamais été lancée.
    public var isIdle: Bool { startedAt == nil && accumulated == 0 }

    /// La phase est en pause (lancée puis arrêtée).
    public var isPaused: Bool { startedAt == nil && accumulated > 0 }

    /// Rien n'a encore été lancé dans cette session.
    public var isSessionUnstarted: Bool { sessionStartedAt == nil && !isOver }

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

    // MARK: - Routine

    /// Élément de routine en cours.
    public var currentItem: RoutineItem? {
        routineItems.indices.contains(itemIndex) ? routineItems[itemIndex] : nil
    }

    /// Élément de routine suivant.
    public var nextItem: RoutineItem? {
        routineItems.indices.contains(itemIndex + 1) ? routineItems[itemIndex + 1] : nil
    }

    /// La phase en cours se termine-t-elle seule ? (fin auto des étapes de routine)
    public var endsAutomatically: Bool {
        currentItem?.endsAutomatically ?? true
    }

    /// Avance (> 0) ou retard (< 0) cumulé, en tenant compte du dépassement de l'élément en cours.
    public func scheduleDelta(at now: Date) -> TimeInterval {
        guard let item = currentItem else { return scheduleDelta }
        let overrun = max(0, elapsed(at: now) - (plannedDuration ?? item.estimate))
        return scheduleDelta - overrun
    }

    /// Heure de fin estimée de la routine.
    public func estimatedEnd(at now: Date) -> Date? {
        guard mode == .routine, !isOver, let item = currentItem else { return nil }
        let current = max(0, (plannedDuration ?? item.estimate) - elapsed(at: now))
        let rest = routineItems.dropFirst(itemIndex + 1).reduce(0) { $0 + $1.estimate }
        return now.addingTimeInterval(current + rest)
    }
}
