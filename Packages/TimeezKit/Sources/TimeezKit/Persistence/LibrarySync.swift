import Foundation
import SwiftData

public extension Notification.Name {
    /// La bibliothèque (templates, routines) a été modifiée localement.
    static let timeezLibraryChanged = Notification.Name("timeez.libraryChanged")
}

public extension ModelContext {
    /// Enregistre une modification de la bibliothèque et la signale (pour la synchro iPhone ↔ montre).
    func saveLibrary() {
        try? save()
        LibrarySnapshot.markChanged()
        NotificationCenter.default.post(name: .timeezLibraryChanged, object: nil)
    }
}

/// Copie transportable des templates et routines, avec un horodatage
/// (le plus récent remplace l'autre, comme pour l'état du timer).
public struct LibrarySnapshot: Codable, Equatable, Sendable {
    public struct Template: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var symbol: String
        public var colorHex: Int
        public var tagRaw: String?
        public var modeRaw: String
        public var pomodoro: PomodoroSettings
        public var flowmodoro: FlowmodoroSettings
        public var isFavorite: Bool
        public var sortIndex: Int
    }

    public struct Routine: Codable, Equatable, Sendable {
        public var id: UUID
        public var name: String
        public var symbol: String
        public var colorHex: Int
        public var tagRaw: String?
        public var steps: [RoutineStep]
        public var schedule: RoutineSchedule?
        public var isFavorite: Bool
        public var sortIndex: Int
    }

    public var updatedAt: Date
    public var templates: [Template]
    public var routines: [Routine]

    static let stampKey = "timeez.library.updatedAt"

    /// Horodatage local de la dernière modification de la bibliothèque.
    public static var localStamp: Date {
        get { UserDefaults.standard.object(forKey: stampKey) as? Date ?? .distantPast }
        set { UserDefaults.standard.set(newValue, forKey: stampKey) }
    }

    public static func markChanged(at date: Date = .now) {
        localStamp = date
    }

    /// Bibliothèque locale actuelle.
    @MainActor
    public static func current(_ context: ModelContext) -> LibrarySnapshot {
        let templates = (try? context.fetch(FetchDescriptor<TemplateRecord>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        let routines = (try? context.fetch(FetchDescriptor<RoutineRecord>(sortBy: [SortDescriptor(\.sortIndex)]))) ?? []
        return LibrarySnapshot(
            updatedAt: localStamp,
            templates: templates.map { Template(id: $0.id, name: $0.name, symbol: $0.symbol, colorHex: $0.colorHex, tagRaw: $0.tagRaw, modeRaw: $0.modeRaw, pomodoro: $0.pomodoro, flowmodoro: $0.flowmodoro, isFavorite: $0.isFavorite, sortIndex: $0.sortIndex) },
            routines: routines.map { Routine(id: $0.id, name: $0.name, symbol: $0.symbol, colorHex: $0.colorHex, tagRaw: $0.tagRaw, steps: $0.steps, schedule: $0.schedule, isFavorite: $0.isFavorite, sortIndex: $0.sortIndex) }
        )
    }

    /// Remplace la bibliothèque locale si celle reçue est plus récente. Renvoie `true` si appliquée.
    @MainActor
    @discardableResult
    public func applyIfNewer(to context: ModelContext) -> Bool {
        guard updatedAt > Self.localStamp else { return false }
        for record in (try? context.fetch(FetchDescriptor<TemplateRecord>())) ?? [] { context.delete(record) }
        for record in (try? context.fetch(FetchDescriptor<RoutineRecord>())) ?? [] { context.delete(record) }
        for t in templates {
            let record = TemplateRecord(name: t.name, symbol: t.symbol, colorHex: t.colorHex, tag: t.tagRaw.flatMap(SessionTag.init(rawValue:)), mode: TimerMode(rawValue: t.modeRaw) ?? .pomodoro, pomodoro: t.pomodoro, flowmodoro: t.flowmodoro, isFavorite: t.isFavorite, sortIndex: t.sortIndex)
            record.id = t.id
            context.insert(record)
        }
        for r in routines {
            let record = RoutineRecord(name: r.name, symbol: r.symbol, colorHex: r.colorHex, tag: r.tagRaw.flatMap(SessionTag.init(rawValue:)), steps: r.steps, schedule: r.schedule, sortIndex: r.sortIndex)
            record.id = r.id
            record.isFavorite = r.isFavorite
            context.insert(record)
        }
        try? context.save()
        Self.localStamp = updatedAt
        return true
    }
}

/// Copie transportable d'une session de l'historique (montre → iPhone, pour le Bilan).
public struct SessionTransfer: Codable, Equatable, Sendable {
    public struct Segment: Codable, Equatable, Sendable {
        public var phaseRaw: String
        public var title: String
        public var stepID: UUID?
        public var startedAt: Date
        public var endedAt: Date
        public var duration: Double
        public var planned: Double?
        public var skipped: Bool
    }

    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date?
    public var completed: Bool
    public var config: SessionConfig?
    public var intention: String
    public var tagRaw: String?
    public var segments: [Segment]
    public var unconfirmedSeconds: Double?

    public init(_ session: SessionRecord) {
        unconfirmedSeconds = session.unconfirmedSeconds
        id = session.id
        startedAt = session.startedAt
        endedAt = session.endedAt
        completed = session.completed
        config = session.config
        intention = session.intention
        tagRaw = session.tagRaw
        segments = session.sortedSegments.map {
            Segment(phaseRaw: $0.phaseRaw, title: $0.title, stepID: $0.stepID, startedAt: $0.startedAt, endedAt: $0.endedAt, duration: $0.duration, planned: $0.planned, skipped: $0.skipped)
        }
    }

    /// Fusionne la session dans l'historique local : crée la session si besoin,
    /// ajoute les segments manquants (un segment déjà présent, même phase et même début, est ignoré).
    @MainActor
    public func merge(into context: ModelContext) {
        let id = self.id
        var descriptor = FetchDescriptor<SessionRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        let session: SessionRecord
        if let existing = try? context.fetch(descriptor).first {
            session = existing
        } else {
            session = SessionRecord(id: id, startedAt: startedAt, config: config ?? SessionConfig())
            context.insert(session)
        }
        session.startedAt = min(session.startedAt, startedAt)
        if let endedAt { session.endedAt = max(session.endedAt ?? endedAt, endedAt) }
        session.completed = session.completed || completed
        if session.intention.isEmpty { session.intention = intention }
        if session.tagRaw == nil { session.tagRaw = tagRaw }
        session.unconfirmedSeconds = max(session.unconfirmedSeconds, unconfirmedSeconds ?? 0)
        let existing = session.segments ?? []
        for segment in segments {
            let duplicate = existing.contains { $0.phaseRaw == segment.phaseRaw && abs($0.startedAt.timeIntervalSince(segment.startedAt)) < 1 }
            guard !duplicate else { continue }
            let record = SegmentRecord(SegmentEvent(sessionID: id, phase: Phase(rawValue: segment.phaseRaw) ?? .focus, title: segment.title, stepID: segment.stepID, startedAt: segment.startedAt, endedAt: segment.endedAt, duration: segment.duration, planned: segment.planned, skipped: segment.skipped))
            context.insert(record)
            record.session = session
        }
        try? context.save()
    }
}
