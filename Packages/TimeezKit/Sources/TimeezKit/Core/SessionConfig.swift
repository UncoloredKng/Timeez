import Foundation

/// Étiquette d'une session (héritée du template, modifiable après coup).
public enum SessionTag: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case work
    case study
    case personal
    case sport

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .work: String(localized: "Travail")
        case .study: String(localized: "Études")
        case .personal: String(localized: "Perso")
        case .sport: String(localized: "Sport")
        }
    }

    public var symbol: String {
        switch self {
        case .work: "briefcase.fill"
        case .study: "book.fill"
        case .personal: "heart.fill"
        case .sport: "figure.run"
        }
    }
}

/// Tout ce qu'il faut pour lancer une session : le mode, ses réglages, l'intention et l'étiquette.
/// Une copie figée en est gardée dans l'historique : modifier un template ne réécrit pas le passé.
public struct SessionConfig: Codable, Equatable, Hashable, Sendable {
    public var mode: TimerMode
    public var pomodoro: PomodoroSettings
    public var flowmodoro: FlowmodoroSettings
    /// Routine à dérouler (mode `.routine`).
    public var routine: RoutinePlan?
    /// Nom affiché (nom du template, de la routine, ou « Lancement rapide »).
    public var title: String
    public var intention: String
    public var tag: SessionTag?
    public var templateID: UUID?

    public init(
        mode: TimerMode = .pomodoro,
        pomodoro: PomodoroSettings = .standard,
        flowmodoro: FlowmodoroSettings = .standard,
        routine: RoutinePlan? = nil,
        title: String = "",
        intention: String = "",
        tag: SessionTag? = nil,
        templateID: UUID? = nil
    ) {
        self.mode = mode
        self.pomodoro = pomodoro
        self.flowmodoro = flowmodoro
        self.routine = routine
        self.title = title
        self.intention = intention
        self.tag = tag
        self.templateID = templateID
    }

    /// Session lancée sans template.
    public var isQuickLaunch: Bool { templateID == nil && routine == nil }

    public func makeStrategy() -> SessionStrategy {
        switch mode {
        case .pomodoro: PomodoroStrategy(settings: pomodoro)
        case .flowmodoro: FlowmodoroStrategy(settings: flowmodoro)
        case .routine: RoutineStrategy(plan: routine ?? RoutinePlan())
        }
    }

    private enum CodingKeys: String, CodingKey {
        case mode, pomodoro, flowmodoro, routine, title, intention, tag, templateID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            mode: try c.decodeIfPresent(TimerMode.self, forKey: .mode) ?? .pomodoro,
            pomodoro: try c.decodeIfPresent(PomodoroSettings.self, forKey: .pomodoro) ?? .standard,
            flowmodoro: try c.decodeIfPresent(FlowmodoroSettings.self, forKey: .flowmodoro) ?? .standard,
            routine: try c.decodeIfPresent(RoutinePlan.self, forKey: .routine),
            title: try c.decodeIfPresent(String.self, forKey: .title) ?? "",
            intention: try c.decodeIfPresent(String.self, forKey: .intention) ?? "",
            tag: try? c.decodeIfPresent(SessionTag.self, forKey: .tag),
            templateID: try c.decodeIfPresent(UUID.self, forKey: .templateID)
        )
    }
}
