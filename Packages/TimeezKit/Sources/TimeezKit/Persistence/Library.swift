import Foundation
import SwiftData

/// Conteneur SwiftData de l'app (local ; la synchro CloudKit viendra plus tard).
public enum TimeezDatabase {
    public static let schema = Schema([TemplateRecord.self, RoutineRecord.self, SessionRecord.self, SegmentRecord.self])

    public static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Base illisible : on repart d'une base en mémoire plutôt que de planter.
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return try! ModelContainer(for: schema, configurations: [fallback])
        }
    }
}

/// Écrit l'historique (sessions et segments) dans SwiftData.
@MainActor
public final class HistoryStore: HistoryRecorder {
    public let context: ModelContext
    /// Appelé après chaque modification d'une session (la montre l'envoie à l'iPhone).
    public var onSessionChanged: ((SessionRecord) -> Void)?

    public init(context: ModelContext) {
        self.context = context
    }

    public func record(_ event: HistoryEvent) {
        switch event {
        case let .sessionStarted(id, config, at):
            if let existing = session(id) {
                existing.apply(config)
            } else {
                context.insert(SessionRecord(id: id, startedAt: at, config: config))
            }
        case let .segment(segment):
            guard let session = session(segment.sessionID) else { return }
            // Les deux appareils peuvent enregistrer la même fin de phase automatique.
            let duplicate = (session.segments ?? []).contains { $0.phase == segment.phase && abs($0.startedAt.timeIntervalSince(segment.startedAt)) < 1 }
            guard !duplicate else { return }
            let record = SegmentRecord(segment)
            context.insert(record)
            record.session = session
        case let .sessionEnded(id, at, completed):
            session(id)?.endedAt = at
            session(id)?.completed = completed
        case let .unconfirmedTime(id, seconds):
            session(id)?.unconfirmedSeconds += seconds
        }
        try? context.save()
        if let onSessionChanged, let changed = session(event.sessionID) { onSessionChanged(changed) }
    }

    public func session(_ id: UUID) -> SessionRecord? {
        var descriptor = FetchDescriptor<SessionRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }
}

/// Contenu fourni au premier lancement.
@MainActor
public enum LibrarySeeder {
    private static let seededKey = "timeez.library.seeded.v1"
    /// Ajout de la routine du soir pour les installations déjà initialisées.
    private static let eveningSeededKey = "timeez.library.seeded.evening.v1"

    public static func seedIfNeeded(_ context: ModelContext, defaults: UserDefaults = .standard) {
        if !defaults.bool(forKey: seededKey) {
            let existing = (try? context.fetchCount(FetchDescriptor<TemplateRecord>())) ?? 0
            if existing == 0 {
                for template in defaultTemplates() { context.insert(template) }
                for routine in defaultRoutines() { context.insert(routine) }
                try? context.save()
            }
            defaults.set(true, forKey: seededKey)
            defaults.set(true, forKey: eveningSeededKey)
        }
        if !defaults.bool(forKey: eveningSeededKey) {
            let name = eveningRoutine().name
            let descriptor = FetchDescriptor<RoutineRecord>(predicate: #Predicate { $0.name == name })
            let alreadyThere = ((try? context.fetchCount(descriptor)) ?? 0) > 0
            if !alreadyThere {
                let count = (try? context.fetchCount(FetchDescriptor<RoutineRecord>())) ?? 0
                let routine = eveningRoutine()
                routine.sortIndex = count
                context.insert(routine)
                try? context.save()
            }
            defaults.set(true, forKey: eveningSeededKey)
        }
    }

    public static func defaultTemplates() -> [TemplateRecord] {
        [
            TemplateRecord(name: String(localized: "Deep work"), symbol: "brain.head.profile", colorHex: 0xD9704F, tag: .work, mode: .flowmodoro, flowmodoro: FlowmodoroSettings(breakRatio: 5), isFavorite: true, sortIndex: 0),
            TemplateRecord(name: String(localized: "Révisions"), symbol: "book.fill", colorHex: 0x6F92A8, tag: .study, mode: .pomodoro, pomodoro: PomodoroSettings(focusMinutes: 25, shortBreakMinutes: 5, totalSessions: 4), isFavorite: true, sortIndex: 1),
            TemplateRecord(name: String(localized: "Mails"), symbol: "envelope.fill", colorHex: 0x7FA287, tag: .work, mode: .pomodoro, pomodoro: PomodoroSettings(focusMinutes: 15, shortBreakMinutes: 3, totalSessions: 2), sortIndex: 2),
        ]
    }

    public static func defaultRoutines() -> [RoutineRecord] {
        [
            RoutineRecord(
                name: String(localized: "Routine du matin"),
                symbol: "sun.max.fill",
                colorHex: 0xC0954F,
                tag: .personal,
                steps: [
                    RoutineStep(kind: .check, name: String(localized: "Boire un verre d'eau"), symbol: "drop.fill", minutes: 1),
                    RoutineStep(kind: .timed, name: String(localized: "Étirements"), symbol: "figure.yoga", minutes: 5),
                    RoutineStep(kind: .breath, name: String(localized: "Respiration"), symbol: "wind", minutes: 3),
                    RoutineStep(kind: .check, name: String(localized: "Planifier la journée"), symbol: "list.bullet", minutes: 5),
                    RoutineStep(kind: .focus, name: String(localized: "Premier focus"), symbol: "flame.fill", minutes: 25, focusPomodoro: PomodoroSettings(focusMinutes: 25, totalSessions: 1)),
                ],
                schedule: RoutineSchedule(weekdays: [2, 3, 4, 5, 6], anchor: .start, hour: 7, minute: 0, reminderEnabled: false)
            ),
            eveningRoutine(sortIndex: 1),
        ]
    }

    /// Shutdown du soir : coupure à 22 h 45, lumière éteinte vers 23 h 45.
    public static func eveningRoutine(sortIndex: Int = 1) -> RoutineRecord {
        RoutineRecord(
            name: String(localized: "Shutdown du soir"),
            symbol: "moon.stars.fill",
            colorHex: 0x6F7FA8,
            tag: .personal,
            steps: [
                RoutineStep(kind: .check, name: String(localized: "Couper l'ordi et noter ce qui reste pour demain"), symbol: "laptopcomputer", minutes: 5),
                RoutineStep(kind: .check, name: String(localized: "Ranger le bureau"), symbol: "tray.full.fill", minutes: 5),
                RoutineStep(kind: .timed, name: String(localized: "Flashcards de coréen"), symbol: "character.book.closed.fill", minutes: 5),
                RoutineStep(kind: .check, name: String(localized: "Téléphone en charge hors de la chambre"), symbol: "iphone", minutes: 1, note: String(localized: "Le réveil passe par l'enceinte Google Home.")),
                RoutineStep(kind: .check, name: String(localized: "Préparer le sac et l'outfit de demain"), symbol: "bag.fill", minutes: 10, note: String(localized: "Sac : ordi et souris. Lundi : rapporter les affaires propres au casier.")),
                RoutineStep(kind: .check, name: String(localized: "Verre d'eau sur la table de nuit"), symbol: "drop.fill", minutes: 1, note: String(localized: "À boire dès le réveil.")),
                RoutineStep(kind: .timed, name: String(localized: "Douche rapide"), symbol: "shower.fill", minutes: 5, note: String(localized: "Les jours sans salle (lundi), vraie douche.")),
                RoutineStep(kind: .check, name: String(localized: "Dents"), symbol: "mouth.fill", minutes: 3),
                RoutineStep(kind: .timed, name: String(localized: "Lecture au lit"), symbol: "book.fill", minutes: 30),
            ],
            schedule: RoutineSchedule(weekdays: [1, 2, 3, 4, 5, 6, 7], anchor: .start, hour: 22, minute: 45, reminderEnabled: true),
            sortIndex: sortIndex
        )
    }
}
