import Foundation

/// Un segment terminé : une phase de focus, une pause ou une étape de routine.
public struct SegmentEvent: Equatable, Sendable {
    public var sessionID: UUID
    public var phase: Phase
    public var title: String
    public var stepID: UUID?
    public var startedAt: Date
    public var endedAt: Date
    /// Durée réellement effectuée (temps figé exclu).
    public var duration: TimeInterval
    public var planned: TimeInterval?
    public var skipped: Bool

    public init(sessionID: UUID, phase: Phase, title: String, stepID: UUID?, startedAt: Date, endedAt: Date, duration: TimeInterval, planned: TimeInterval?, skipped: Bool) {
        self.sessionID = sessionID
        self.phase = phase
        self.title = title
        self.stepID = stepID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.duration = duration
        self.planned = planned
        self.skipped = skipped
    }
}

/// Événement à enregistrer dans l'historique.
public enum HistoryEvent: Equatable, Sendable {
    case sessionStarted(id: UUID, config: SessionConfig, at: Date)
    case segment(SegmentEvent)
    /// `completed` : allée jusqu'au bout (et non arrêtée en route).
    case sessionEnded(id: UUID, at: Date, completed: Bool = false)
    /// Session oubliée : temps écoulé sans confirmation après la question « Toujours concentré ? ».
    case unconfirmedTime(id: UUID, seconds: TimeInterval)
}

extension HistoryEvent {
    /// Session concernée.
    public var sessionID: UUID {
        switch self {
        case let .sessionStarted(id, _, _): id
        case let .segment(segment): segment.sessionID
        case let .sessionEnded(id, _, _): id
        case let .unconfirmedTime(id, _): id
        }
    }
}

/// Reçoit les événements d'historique (implémenté par la persistance SwiftData).
@MainActor
public protocol HistoryRecorder: AnyObject {
    func record(_ event: HistoryEvent)
}

/// Déduit les événements d'historique d'une transition d'état. Fonction pure, testée.
public enum HistoryLog {

    public static func events(from old: TimerSnapshot, to new: TimerSnapshot, action: TimerAction, now: Date) -> [HistoryEvent] {
        var events: [HistoryEvent] = []

        if old.sessionID == new.sessionID, old.sessionStartedAt == nil, let start = new.sessionStartedAt {
            events.append(.sessionStarted(id: new.sessionID, config: new.config, at: start))
        }

        let closesPhase: Bool
        switch action {
        case .advance, .skip, .stop: closesPhase = true
        case .restartCycle: closesPhase = !old.isOver
        default: closesPhase = false
        }

        // Une session jamais lancée n'a pas d'historique (on ne garde pas les sauts « à vide »).
        if closesPhase, !old.isOver, old.sessionStartedAt != nil,
           let segment = segment(closing: old, action: action, now: now) {
            events.append(.segment(segment))
        }

        let ended = (new.isOver && !old.isOver && old.sessionStartedAt != nil)
            || (action == .restartCycle && !old.isOver && old.sessionStartedAt != nil)
        if ended {
            let natural: Bool = switch action {
            case .advance, .skip: true
            default: false
            }
            events.append(.sessionEnded(id: old.sessionID, at: now, completed: natural))
        }
        return events
    }

    /// Segment correspondant à la phase qui se ferme, ou `nil` s'il n'y a rien à garder.
    static func segment(closing s: TimerSnapshot, action: TimerAction, now: Date) -> SegmentEvent? {
        let item = s.currentItem
        let title = item?.title ?? ""
        let isSkip: Bool = if case .skip = action { true } else { false }

        guard let start = s.phaseStartedAt else {
            // Phase jamais lancée : on ne garde que les pauses et étapes sautées.
            guard s.phase.isBreak || s.mode == .routine, isSkip || s.phase.isBreak else { return nil }
            if case .stop = action { return nil }
            if case .restartCycle = action { return nil }
            return SegmentEvent(sessionID: s.sessionID, phase: s.phase, title: title, stepID: item?.stepID, startedAt: now, endedAt: now, duration: 0, planned: s.plannedDuration ?? item?.estimate, skipped: true)
        }

        let elapsed = s.elapsed(at: now)
        var duration = elapsed
        var end = now
        if let planned = s.plannedDuration, elapsed >= planned {
            duration = planned
            if let endDate = s.endDate { end = min(now, endDate) }
        }

        let skipped: Bool
        if isSkip {
            skipped = true
        } else if s.mode == .routine {
            skipped = false
        } else if case .advance = action, let planned = s.plannedDuration {
            skipped = elapsed + 1 < planned
        } else {
            skipped = false
        }

        return SegmentEvent(sessionID: s.sessionID, phase: s.phase, title: title, stepID: item?.stepID, startedAt: start, endedAt: end, duration: duration, planned: s.plannedDuration ?? item?.estimate, skipped: skipped)
    }
}
