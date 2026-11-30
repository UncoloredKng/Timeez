import Foundation
#if canImport(WidgetKit)
import WidgetKit
#endif
#if canImport(ActivityKit) && os(iOS)
import ActivityKit
#endif

/// Ce que les widgets et la Live Activity affichent du timer en cours.
public struct WidgetTimerState: Codable, Equatable, Hashable, Sendable {
    public var title: String
    public var phaseTitle: String
    public var phaseRaw: String
    public var symbol: String
    public var isRunning: Bool
    public var isOver: Bool
    /// Compte à rebours : début et fin de l'intervalle affiché.
    public var countdownStart: Date?
    public var countdownEnd: Date?
    /// Chrono (Flowmodoro, étape à cocher) : instant équivalent au départ du chrono.
    public var countUpOrigin: Date?
    /// Temps figé affiché en pause (restant ou écoulé).
    public var frozenTime: TimeInterval
    public var nextTitle: String?
    public var updatedAt: Date

    public var phase: Phase { Phase(rawValue: phaseRaw) ?? .focus }

    public static let idle = WidgetTimerState(title: "Timeez", phaseTitle: String(localized: "Prêt"), phaseRaw: Phase.focus.rawValue, symbol: "timer", isRunning: false, isOver: true, countdownStart: nil, countdownEnd: nil, countUpOrigin: nil, frozenTime: 0, nextTitle: nil, updatedAt: .distantPast)

    public init(title: String, phaseTitle: String, phaseRaw: String, symbol: String, isRunning: Bool, isOver: Bool, countdownStart: Date?, countdownEnd: Date?, countUpOrigin: Date?, frozenTime: TimeInterval, nextTitle: String?, updatedAt: Date) {
        self.title = title
        self.phaseTitle = phaseTitle
        self.phaseRaw = phaseRaw
        self.symbol = symbol
        self.isRunning = isRunning
        self.isOver = isOver
        self.countdownStart = countdownStart
        self.countdownEnd = countdownEnd
        self.countUpOrigin = countUpOrigin
        self.frozenTime = frozenTime
        self.nextTitle = nextTitle
        self.updatedAt = updatedAt
    }

    /// État à afficher pour un instantané du timer.
    public init(_ s: TimerSnapshot, now: Date = .now) {
        let item = s.currentItem
        title = s.config.title.isEmpty ? (s.mode == .flowmodoro ? "Flowmodoro" : "Pomodoro") : s.config.title
        if let item {
            phaseTitle = item.title
        } else {
            switch s.phase {
            case .focus: phaseTitle = String(localized: "Focus")
            case .shortBreak: phaseTitle = s.mode == .flowmodoro ? String(localized: "Pause") : String(localized: "Petite pause")
            case .longBreak: phaseTitle = String(localized: "Grande pause")
            case .step: phaseTitle = String(localized: "Étape")
            }
        }
        phaseRaw = s.phase.rawValue
        symbol = item?.symbol ?? {
            switch s.phase {
            case .focus: "flame.fill"
            case .shortBreak: "cup.and.saucer.fill"
            case .longBreak: "leaf.fill"
            case .step: "checkmark.circle"
            }
        }()
        isRunning = s.isRunning && !s.isOver
        isOver = s.isOver
        nextTitle = s.nextItem?.title
        updatedAt = s.updatedAt
        if let planned = s.plannedDuration {
            frozenTime = max(0, planned - s.elapsed(at: now))
            countUpOrigin = nil
            if let startedAt = s.startedAt, !s.isOver {
                countdownStart = startedAt.addingTimeInterval(-s.accumulated)
                countdownEnd = startedAt.addingTimeInterval(planned - s.accumulated)
            } else {
                countdownStart = nil
                countdownEnd = nil
            }
        } else {
            frozenTime = s.elapsed(at: now)
            countdownStart = nil
            countdownEnd = nil
            countUpOrigin = s.startedAt.map { $0.addingTimeInterval(-s.accumulated) }
        }
    }
}

/// Partage de l'état avec l'extension Widgets (App Group) et rechargement des widgets.
public enum WidgetBridge {
    public static let appGroup = "group.com.uncoloredkng.timeez"
    static let key = "timeez.widget.state"

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    /// Le conteneur partagé est-il accessible ? (non si l'App Group n'est pas signé)
    public static var isAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil
    }

    public static func save(_ state: WidgetTimerState) {
        guard isAvailable, let defaults, let data = try? JSONEncoder().encode(state) else { return }
        if let old = defaults.data(forKey: key), old == data { return }
        defaults.set(data, forKey: key)
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    public static func load() -> WidgetTimerState {
        guard isAvailable, let data = defaults?.data(forKey: key),
              let state = try? JSONDecoder().decode(WidgetTimerState.self, from: data) else { return .idle }
        return state
    }
}

#if canImport(ActivityKit) && os(iOS)
/// Live Activity (écran verrouillé, Dynamic Island) du timer en cours.
public struct TimerActivityAttributes: ActivityAttributes {
    public typealias ContentState = WidgetTimerState
    public var sessionID: UUID

    public init(sessionID: UUID) {
        self.sessionID = sessionID
    }
}

/// Démarre, met à jour et termine la Live Activity, localement (sans push).
@MainActor
public final class LiveActivityController {
    public static let shared = LiveActivityController()

    public func update(for snapshot: TimerSnapshot) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = WidgetTimerState(snapshot)
        let current = Activity<TimerActivityAttributes>.activities
        let stale = snapshot.countdownStaleDate

        if snapshot.isOver || snapshot.sessionStartedAt == nil {
            for activity in current {
                Task { await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(.now.addingTimeInterval(60))) }
            }
            return
        }
        // Une Activity par session : on termine celles d'une autre session.
        for activity in current where activity.attributes.sessionID != snapshot.sessionID {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        let content = ActivityContent(state: state, staleDate: stale)
        if let activity = current.first(where: { $0.attributes.sessionID == snapshot.sessionID }) {
            Task { await activity.update(content) }
        } else {
            _ = try? Activity.request(attributes: TimerActivityAttributes(sessionID: snapshot.sessionID), content: content, pushType: nil)
        }
    }
}

extension TimerSnapshot {
    /// Au-delà, la Live Activity est marquée « périmée » si l'app n'a pas pu la mettre à jour.
    var countdownStaleDate: Date? {
        endDate.map { $0.addingTimeInterval(5 * 60) }
    }
}
#endif
