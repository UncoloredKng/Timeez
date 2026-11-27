import Foundation

/// Actions possibles sur le timer.
public enum TimerAction: Equatable, Sendable {
    /// Lance la phase courante (ou la reprend si elle est en pause).
    case start
    case pause
    /// Remet la phase courante à zéro, sans changer de phase.
    case reset
    /// Passe à la phase suivante (fin naturelle ou saut manuel).
    /// `autoStart` : la phase suivante démarre immédiatement.
    case advance(autoStart: Bool)
    /// Revient au tout début d'un cycle (focus, compteur à 0).
    case restartCycle
}

/// Logique pure du timer : aucun état, aucune dépendance système.
/// Facile à tester et identique sur tous les appareils.
public enum TimerEngine {

    public static func initialSnapshot(strategy: SessionStrategy) -> TimerSnapshot {
        TimerSnapshot(mode: strategy.mode, phase: .focus, plannedDuration: strategy.initialFocusDuration())
    }

    public static func reduce(
        _ snapshot: TimerSnapshot,
        action: TimerAction,
        strategy: SessionStrategy,
        now: Date,
        deviceID: String
    ) -> TimerSnapshot {
        var s = snapshot

        switch action {
        case .start:
            guard s.startedAt == nil else { return snapshot }
            // Une phase déjà terminée ne redémarre pas : il faut passer à la suivante.
            guard !s.isFinished(at: now) else { return snapshot }
            s.startedAt = now

        case .pause:
            guard s.startedAt != nil else { return snapshot }
            s.accumulated = s.elapsed(at: now)
            if let planned = s.plannedDuration { s.accumulated = min(s.accumulated, planned) }
            s.startedAt = nil

        case .reset:
            s.accumulated = 0
            s.startedAt = nil

        case let .advance(autoStart):
            let focusElapsed = s.phase == .focus ? s.elapsed(at: now) : 0
            let next = strategy.next(after: s, focusElapsed: focusElapsed)
            s.phase = next.phase
            s.plannedDuration = next.duration
            s.completedFocusCount = next.completedFocusCount
            s.accumulated = 0
            s.startedAt = autoStart ? now : nil

        case .restartCycle:
            s = initialSnapshot(strategy: strategy)
        }

        s.mode = strategy.mode
        s.updatedAt = now
        s.updatedBy = deviceID
        return s
    }

    /// Résolution de conflit entre deux versions venues d'appareils différents :
    /// la modification la plus récente gagne.
    public static func merge(local: TimerSnapshot, remote: TimerSnapshot) -> TimerSnapshot {
        if remote.updatedAt > local.updatedAt { return remote }
        if remote.updatedAt < local.updatedAt { return local }
        // Égalité parfaite : départage stable par identifiant d'appareil.
        return remote.updatedBy > local.updatedBy ? remote : local
    }
}
