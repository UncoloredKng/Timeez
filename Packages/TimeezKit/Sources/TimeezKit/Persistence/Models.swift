import Foundation
import SwiftData

// Modèles SwiftData. Ils restent compatibles CloudKit pour activer la synchro plus tard :
// toutes les propriétés ont une valeur par défaut, pas de contrainte d'unicité,
// relations optionnelles. Les réglages sont stockés en JSON (`Data`), ce qui permet
// de les faire évoluer sans migration.

private let encoder = JSONEncoder()
private let decoder = JSONDecoder()

private func encode<T: Encodable>(_ value: T) -> Data? { try? encoder.encode(value) }
private func decode<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? { data.flatMap { try? decoder.decode(type, from: $0) } }

// MARK: - Template

/// Template de focus : nom, icône, couleur, étiquette, mode et réglages.
@Model
public final class TemplateRecord {
    public var id: UUID = UUID()
    public var name: String = ""
    public var symbol: String = "flame.fill"
    public var colorHex: Int = 0xD9704F
    public var tagRaw: String?
    public var modeRaw: String = TimerMode.pomodoro.rawValue
    public var pomodoroData: Data?
    public var flowmodoroData: Data?
    public var isFavorite: Bool = false
    public var sortIndex: Int = 0
    public var createdAt: Date = Date()

    public init(name: String, symbol: String = "flame.fill", colorHex: Int = 0xD9704F, tag: SessionTag? = nil, mode: TimerMode = .pomodoro, pomodoro: PomodoroSettings = .standard, flowmodoro: FlowmodoroSettings = .standard, isFavorite: Bool = false, sortIndex: Int = 0) {
        self.id = UUID()
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
        self.tagRaw = tag?.rawValue
        self.modeRaw = mode.rawValue
        self.pomodoroData = encode(pomodoro)
        self.flowmodoroData = encode(flowmodoro)
        self.isFavorite = isFavorite
        self.sortIndex = sortIndex
        self.createdAt = Date()
    }

    public var mode: TimerMode {
        get { TimerMode(rawValue: modeRaw) ?? .pomodoro }
        set { modeRaw = newValue.rawValue }
    }

    public var tag: SessionTag? {
        get { tagRaw.flatMap(SessionTag.init(rawValue:)) }
        set { tagRaw = newValue?.rawValue }
    }

    public var pomodoro: PomodoroSettings {
        get { decode(PomodoroSettings.self, pomodoroData) ?? .standard }
        set { pomodoroData = encode(newValue) }
    }

    public var flowmodoro: FlowmodoroSettings {
        get { decode(FlowmodoroSettings.self, flowmodoroData) ?? .standard }
        set { flowmodoroData = encode(newValue) }
    }

    /// Configuration de session à partir du template.
    public func config(intention: String = "", tag: SessionTag? = nil) -> SessionConfig {
        SessionConfig(mode: mode, pomodoro: pomodoro, flowmodoro: flowmodoro, title: name, intention: intention, tag: tag ?? self.tag, templateID: id)
    }

    /// Résumé court des réglages (« 25/5 · 4 sessions », « Flow ÷5 »).
    public var summary: String { Self.summary(mode: mode, pomodoro: pomodoro, flowmodoro: flowmodoro) }

    public static func summary(mode: TimerMode, pomodoro: PomodoroSettings, flowmodoro: FlowmodoroSettings) -> String {
        switch mode {
        case .pomodoro:
            var text = "\(Int(pomodoro.focusMinutes))/\(Int(pomodoro.shortBreakMinutes)) min"
            if let total = pomodoro.totalSessions { text += " · " + (total > 1 ? String(localized: "\(total) sessions") : String(localized: "1 session")) }
            return text
        case .flowmodoro:
            return String(localized: "Flowmodoro · pause ÷\(Int(flowmodoro.breakRatio))")
        case .routine:
            return String(localized: "Routine")
        }
    }
}

// MARK: - Routine

/// Routine : suite d'étapes, avec planification facultative.
@Model
public final class RoutineRecord {
    public var id: UUID = UUID()
    public var name: String = ""
    public var symbol: String = "sun.max.fill"
    public var colorHex: Int = 0xC0954F
    public var tagRaw: String?
    public var stepsData: Data?
    public var scheduleData: Data?
    public var isFavorite: Bool = false
    public var sortIndex: Int = 0
    public var createdAt: Date = Date()

    public init(name: String, symbol: String = "sun.max.fill", colorHex: Int = 0xC0954F, tag: SessionTag? = nil, steps: [RoutineStep] = [], schedule: RoutineSchedule? = nil, sortIndex: Int = 0) {
        self.id = UUID()
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
        self.tagRaw = tag?.rawValue
        self.stepsData = encode(steps)
        self.scheduleData = schedule.flatMap { encode($0) }
        self.sortIndex = sortIndex
        self.createdAt = Date()
    }

    public var tag: SessionTag? {
        get { tagRaw.flatMap(SessionTag.init(rawValue:)) }
        set { tagRaw = newValue?.rawValue }
    }

    public var steps: [RoutineStep] {
        get { decode([RoutineStep].self, stepsData) ?? [] }
        set { stepsData = encode(newValue) }
    }

    /// Planification ; `nil` = pas de rappel.
    public var schedule: RoutineSchedule? {
        get { decode(RoutineSchedule.self, scheduleData) }
        set { scheduleData = newValue.flatMap { encode($0) } }
    }

    public var plan: RoutinePlan { RoutinePlan(id: id, name: name, steps: steps) }

    public func config(intention: String = "") -> SessionConfig {
        SessionConfig(mode: .routine, routine: plan, title: name, intention: intention, tag: tag)
    }
}

// MARK: - Historique

/// Session terminée ou en cours, avec une copie figée de ses réglages.
@Model
public final class SessionRecord {
    public var id: UUID = UUID()
    public var startedAt: Date = Date()
    public var endedAt: Date?
    public var title: String = ""
    public var intention: String = ""
    public var tagRaw: String?
    public var modeRaw: String = TimerMode.pomodoro.rawValue
    public var configData: Data?
    public var templateID: UUID?
    public var routineID: UUID?
    /// Allée jusqu'au bout (et non arrêtée en route).
    public var completed: Bool = false
    /// Temps non confirmé (session oubliée, arrêtée à l'heure de la question « Toujours concentré ? »).
    public var unconfirmedSeconds: Double = 0
    @Relationship(deleteRule: .cascade, inverse: \SegmentRecord.session)
    public var segments: [SegmentRecord]? = []

    public init(id: UUID, startedAt: Date, config: SessionConfig) {
        self.id = id
        self.startedAt = startedAt
        self.segments = []
        apply(config)
    }

    public func apply(_ config: SessionConfig) {
        title = config.title
        intention = config.intention
        tagRaw = config.tag?.rawValue
        modeRaw = config.mode.rawValue
        configData = encode(config)
        templateID = config.templateID
        routineID = config.routine?.id
    }

    public var mode: TimerMode { TimerMode(rawValue: modeRaw) ?? .pomodoro }

    public var tag: SessionTag? {
        get { tagRaw.flatMap(SessionTag.init(rawValue:)) }
        set { tagRaw = newValue?.rawValue }
    }

    /// Réglages figés au lancement.
    public var config: SessionConfig? { decode(SessionConfig.self, configData) }

    public var sortedSegments: [SegmentRecord] { (segments ?? []).sorted { $0.startedAt < $1.startedAt } }

    public var focusDuration: TimeInterval { (segments ?? []).filter { $0.phase == .focus }.reduce(0) { $0 + $1.duration } }
    public var breakDuration: TimeInterval { (segments ?? []).filter { $0.phase.isBreak }.reduce(0) { $0 + $1.duration } }

    /// Exécution de routine correspondante (pour le suivi).
    public var routineRun: RoutineRun {
        RoutineRun(startedAt: startedAt, endedAt: endedAt, completed: completed, steps: sortedSegments.compactMap { segment in
            segment.stepID.map { RoutineStepResult(stepID: $0, duration: segment.duration, planned: segment.planned, skipped: segment.skipped) }
        })
    }
}

/// Segment d'une session : focus, pause ou étape.
@Model
public final class SegmentRecord {
    public var phaseRaw: String = Phase.focus.rawValue
    public var title: String = ""
    public var stepID: UUID?
    public var startedAt: Date = Date()
    public var endedAt: Date = Date()
    public var duration: Double = 0
    public var planned: Double?
    public var skipped: Bool = false
    public var session: SessionRecord?

    public init(_ event: SegmentEvent) {
        phaseRaw = event.phase.rawValue
        title = event.title
        stepID = event.stepID
        startedAt = event.startedAt
        endedAt = event.endedAt
        duration = event.duration
        planned = event.planned
        skipped = event.skipped
    }

    public var phase: Phase { Phase(rawValue: phaseRaw) ?? .focus }
}

extension SegmentRecord {
    /// Vue « statistiques » du segment (l'étiquette vient de la session).
    public var statSegment: StatSegment {
        StatSegment(phase: phase, start: startedAt, end: endedAt, duration: duration, tag: session?.tag, skipped: skipped)
    }
}
