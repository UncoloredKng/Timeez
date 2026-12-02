import Foundation

/// Actions possibles sur le timer.
public enum TimerAction: Equatable, Sendable {
    /// Lance la phase courante (ou la reprend si elle est en pause).
    case start
    case pause
    /// Remet la phase courante à zéro, sans changer de phase.
    case reset
    /// Passe à la phase suivante (fin naturelle, « Terminer »).
    /// `autoStart` : la phase suivante démarre immédiatement.
    case advance(autoStart: Bool)
    /// Passe la phase en cours sans la terminer (« Passer ») : comptée comme sautée.
    case skip(autoStart: Bool)
    /// Prolonge la phase en cours (+1, +5, +10 min…) sans casser le cycle.
    case extend(TimeInterval)
    /// Arrête la session.
    case stop
    /// Routine : reporte l'élément en cours à la fin de la routine.
    case postpone
    /// Recommence la session depuis le début (nouvelle session).
    case restartCycle
    /// « Oui, je continue » : réponse au contrôle « Toujours concentré ? ».
    case confirmFocus
}

/// Logique pure du timer : aucun état, aucune dépendance système.
/// Facile à tester et identique sur tous les appareils.
public enum TimerEngine {

    /// Nouvelle session pour une configuration (template, lancement rapide, routine).
    public static func initialSnapshot(config: SessionConfig, sessionID: UUID = UUID()) -> TimerSnapshot {
        let strategy = config.makeStrategy()
        let first = strategy.initialPhase()
        let items = config.mode == .routine ? (config.routine?.items ?? []) : []
        return TimerSnapshot(
            mode: strategy.mode,
            phase: first.phase,
            plannedDuration: first.duration,
            config: config,
            sessionID: sessionID,
            isOver: config.mode == .routine && items.isEmpty,
            routineItems: items,
            itemIndex: first.itemIndex
        )
    }

    /// Nouvelle session à partir d'une stratégie seule (réglages par défaut pour le reste).
    public static func initialSnapshot(strategy: SessionStrategy) -> TimerSnapshot {
        var config = SessionConfig(mode: strategy.mode)
        if let p = strategy as? PomodoroStrategy { config.pomodoro = p.settings }
        if let f = strategy as? FlowmodoroStrategy { config.flowmodoro = f.settings }
        if let r = strategy as? RoutineStrategy { config.routine = r.plan; config.title = r.plan.name }
        return initialSnapshot(config: config)
    }

    public static func reduce(
        _ snapshot: TimerSnapshot,
        action: TimerAction,
        strategy: SessionStrategy,
        now: Date,
        deviceID: String
    ) -> TimerSnapshot {
        var s = snapshot
        if s.isOver, action != .restartCycle { return snapshot }

        switch action {
        case .start:
            guard s.startedAt == nil else { return snapshot }
            // Une phase déjà terminée ne redémarre pas : il faut passer à la suivante.
            guard !s.isFinished(at: now) else { return snapshot }
            s.startedAt = now
            if s.phaseStartedAt == nil { s.phaseStartedAt = now }
            if s.sessionStartedAt == nil { s.sessionStartedAt = now }

        case .pause:
            guard s.startedAt != nil else { return snapshot }
            s.accumulated = s.elapsed(at: now)
            if let planned = s.plannedDuration { s.accumulated = min(s.accumulated, planned) }
            s.startedAt = nil

        case .reset:
            s.accumulated = 0
            s.startedAt = nil
            s.phaseStartedAt = nil

        case let .advance(autoStart), let .skip(autoStart):
            let elapsed = s.elapsed(at: now)
            let focusElapsed = s.phase == .focus ? elapsed : 0
            if s.mode == .routine, let item = s.currentItem {
                s.scheduleDelta += (s.plannedDuration ?? item.estimate) - elapsed
            }
            guard let next = strategy.next(after: s, focusElapsed: focusElapsed) else {
                s.accumulated = s.plannedDuration.map { min(elapsed, $0) } ?? elapsed
                s.startedAt = nil
                if s.phase == .focus { s.completedFocusCount += 1 }
                s.isOver = true
                break
            }
            apply(next, to: &s, autoStart: autoStart, now: now)

        case let .extend(seconds):
            guard let planned = s.plannedDuration, seconds > 0 else { return snapshot }
            s.plannedDuration = planned + seconds

        case .stop:
            s.accumulated = s.plannedDuration.map { min(s.elapsed(at: now), $0) } ?? s.elapsed(at: now)
            s.startedAt = nil
            s.isOver = true

        case .postpone:
            guard s.mode == .routine, s.nextItem != nil else { return snapshot }
            let wasRunning = s.isRunning
            var item = s.routineItems.remove(at: s.itemIndex)
            item.postponed = true
            s.routineItems.append(item)
            let target = s.routineItems[s.itemIndex]
            let next = RoutineStrategy.transition(to: target, index: s.itemIndex, focusElapsed: 0, count: s.completedFocusCount)
            apply(next, to: &s, autoStart: wasRunning, now: now)

        case .restartCycle:
            let previous = s.sessionID
            s = initialSnapshot(config: s.config)
            s.previousSessionID = previous

        case .confirmFocus:
            guard s.phase == .focus, s.isRunning else { return snapshot }
            s.focusConfirmedAt = now
        }

        s.mode = strategy.mode
        s.updatedAt = now
        s.updatedBy = deviceID
        return s
    }

    private static func apply(_ next: PhaseTransition, to s: inout TimerSnapshot, autoStart: Bool, now: Date) {
        s.phase = next.phase
        s.plannedDuration = next.duration
        s.completedFocusCount = next.completedFocusCount
        s.itemIndex = next.itemIndex
        s.accumulated = 0
        s.startedAt = autoStart ? now : nil
        s.phaseStartedAt = autoStart ? now : nil
        if autoStart, s.sessionStartedAt == nil { s.sessionStartedAt = now }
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
