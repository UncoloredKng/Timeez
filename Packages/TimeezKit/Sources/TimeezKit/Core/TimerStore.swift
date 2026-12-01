import Foundation
import Observation

/// Point d'entrée de l'interface : détient l'état courant, applique les actions,
/// persiste localement, programme les notifications, alimente l'historique et synchronise.
@MainActor
@Observable
public final class TimerStore {
    public private(set) var snapshot: TimerSnapshot
    public private(set) var syncStatus: SyncStatus = .idle
    public private(set) var preferences: Preferences
    public private(set) var breakTracker: BreakTracker

    /// Appelé quand la phase courante atteint sa fin pendant que l'app est ouverte
    /// (pour un retour haptique ou sonore côté interface).
    @ObservationIgnored public var onPhaseFinished: ((Phase) -> Void)?
    /// Comme `onPhaseFinished`, avec la nature de la fin (vibration distincte sur la montre).
    @ObservationIgnored public var onPhaseEnded: ((PhaseEndKind) -> Void)?

    /// Appelés après chaque changement d'état (widgets, Live Activity…).
    @ObservationIgnored public var commitObservers: [(TimerSnapshot) -> Void] = []

    /// Historique (SwiftData côté app). Optionnel : le moteur fonctionne sans.
    @ObservationIgnored public weak var recorder: HistoryRecorder?

    public let deviceID: String

    @ObservationIgnored private let sync: TimerSync
    @ObservationIgnored private let preferencesStore: PreferencesStore
    @ObservationIgnored private let notifier: PhaseNotifier?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var finishTask: Task<Void, Never>?

    private static let snapshotKey = "timeez.snapshot"
    private static let deviceIDKey = "timeez.deviceID"
    private static let breakTrackerKey = "timeez.breakTracker"

    /// Stratégie de la session en cours (déduite de ses réglages figés).
    public var strategy: SessionStrategy {
        snapshot.config.makeStrategy()
    }

    /// Pause gagnée jusqu'ici pendant un focus Flowmodoro (`nil` dans les autres cas).
    public func earnedBreak(at now: Date = .now) -> TimeInterval? {
        guard snapshot.mode == .flowmodoro, snapshot.phase == .focus, !snapshot.isOver else { return nil }
        return snapshot.config.flowmodoro.breakDuration(forFocus: snapshot.elapsed(at: now))
    }

    /// Temps sans vraie pause, pendant un focus en cours (`nil` sinon).
    public func timeWithoutBreak(at now: Date = .now) -> TimeInterval? {
        guard snapshot.phase == .focus, snapshot.isRunning, !snapshot.isOver,
              let start = snapshot.phaseStartedAt else { return nil }
        return breakTracker.timeWithoutBreak(focusStart: start, now: now)
    }

    public init(
        sync: TimerSync = LocalOnlySync(),
        preferencesStore: PreferencesStore = PreferencesStore(useICloud: false),
        notifier: PhaseNotifier? = PhaseNotifier(),
        defaults: UserDefaults = .standard
    ) {
        self.sync = sync
        self.preferencesStore = preferencesStore
        self.notifier = notifier
        self.defaults = defaults

        if let id = defaults.string(forKey: Self.deviceIDKey) {
            deviceID = id
        } else {
            deviceID = UUID().uuidString
            defaults.set(deviceID, forKey: Self.deviceIDKey)
        }

        let preferences = preferencesStore.load()
        self.preferences = preferences
        breakTracker = defaults.data(forKey: Self.breakTrackerKey)
            .flatMap { try? JSONDecoder().decode(BreakTracker.self, from: $0) } ?? BreakTracker()
        if let data = defaults.data(forKey: Self.snapshotKey),
           var saved = try? JSONDecoder().decode(TimerSnapshot.self, from: data) {
            // État d'une version précédente, sans réglages figés : on reprend ceux du lancement rapide.
            if saved.config.title.isEmpty, saved.config.isQuickLaunch, saved.mode != .routine {
                let mode = saved.config.mode
                saved.config = preferences.quickConfig
                saved.config.mode = mode
            }
            snapshot = saved
        } else {
            snapshot = TimerEngine.initialSnapshot(config: preferences.quickConfig)
        }

        sync.onRemoteSnapshot = { [weak self] remote in self?.receiveRemote(remote) }
        sync.onStatusChange = { [weak self] status in self?.syncStatus = status }
        preferencesStore.onRemoteChange = { [weak self] remote in
            guard let self, remote.updatedAt > self.preferences.updatedAt else { return }
            self.preferences = remote
            self.applyPreferencesToUnstartedQuickSession()
        }
        scheduleFinishWatcher()
    }

    /// À appeler une fois au lancement de l'app.
    public func start() {
        notifier?.requestAuthorization()
        sync.start()
    }

    /// À appeler au retour au premier plan.
    public func refresh() {
        sync.refresh()
    }

    // MARK: - Préférences

    /// Modifie les préférences (synchronisées sur tous les appareils).
    public func updatePreferences(_ body: (inout Preferences) -> Void) {
        var updated = preferences
        body(&updated)
        guard updated != preferences else { return }
        updated.updatedAt = .now
        preferences = updated
        preferencesStore.save(updated)
        applyPreferencesToUnstartedQuickSession()
    }

    // MARK: - Sessions

    /// Lance une nouvelle session (template, lancement rapide, routine).
    /// La session en cours, si elle a commencé, est arrêtée et enregistrée.
    public func begin(_ config: SessionConfig, autoStart: Bool = true, now: Date = .now) {
        if !snapshot.isOver, snapshot.sessionStartedAt != nil {
            send(.stop, now: now)
        }
        var next = TimerEngine.initialSnapshot(config: config)
        next.previousSessionID = snapshot.sessionID
        next.updatedAt = now
        next.updatedBy = deviceID
        if autoStart {
            next = TimerEngine.reduce(next, action: .start, strategy: config.makeStrategy(), now: now, deviceID: deviceID)
        }
        // Les événements de la nouvelle session partent d'un état vierge.
        let blank = TimerEngine.initialSnapshot(config: config, sessionID: next.sessionID)
        record(HistoryLog.events(from: blank, to: next, action: .start, now: now))
        commit(next, push: true)
    }

    /// Lancement rapide avec les réglages par défaut.
    public func beginQuick(mode: TimerMode? = nil, autoStart: Bool = true, now: Date = .now) {
        var config = preferences.quickConfig
        if let mode { config.mode = mode }
        begin(config, autoStart: autoStart, now: now)
    }

    /// Modifie l'intention et l'étiquette de la session en cours.
    public func updateSessionDetails(intention: String, tag: SessionTag?) {
        guard snapshot.config.intention != intention || snapshot.config.tag != tag else { return }
        var updated = snapshot
        updated.config.intention = intention
        updated.config.tag = tag
        updated.updatedAt = .now
        updated.updatedBy = deviceID
        if updated.sessionStartedAt != nil {
            recorder?.record(.sessionStarted(id: updated.sessionID, config: updated.config, at: updated.sessionStartedAt ?? .now))
        }
        commit(updated, push: true)
    }

    // MARK: - Actions

    public func send(_ action: TimerAction, now: Date = .now) {
        let next = TimerEngine.reduce(snapshot, action: action, strategy: strategy, now: now, deviceID: deviceID)
        guard next != snapshot else { return }
        record(HistoryLog.events(from: snapshot, to: next, action: action, now: now))
        commit(next, push: true)
    }

    /// Bouton principal : démarre, met en pause, termine l'étape, ou passe à la phase suivante si terminée.
    public func primaryAction(now: Date = .now) {
        if snapshot.isOver {
            send(.restartCycle, now: now)
            send(.start, now: now)
        } else if primaryEndsPhase {
            send(.advance(autoStart: true), now: now)
        } else if snapshot.isFinished(at: now) {
            send(.advance(autoStart: true), now: now)
        } else if snapshot.isRunning {
            send(.pause, now: now)
        } else {
            send(.start, now: now)
        }
    }

    /// Le bouton principal termine la phase en cours plutôt que de la figer :
    /// focus Flowmodoro (« Pause ») et étapes de routine sans durée (« Terminer »).
    public var primaryEndsPhase: Bool {
        guard snapshot.isRunning, !snapshot.isOver, snapshot.plannedDuration == nil else { return false }
        return snapshot.mode == .flowmodoro || snapshot.mode == .routine
    }

    // MARK: - « Toujours concentré ? »

    /// Une question « Toujours concentré ? » attend une réponse dans l'app.
    public private(set) var asksFocusCheck = false

    /// À appeler quand l'utilisateur revient sur l'app (premier plan, déverrouillage) et
    /// régulièrement tant qu'elle est ouverte : pose la question, ou arrête une session oubliée.
    public func evaluateFocusCheck(now: Date = .now) {
        // Une réponse donnée depuis une notification passe avant tout abandon automatique.
        if pendingAnswer != nil {
            applyPendingAnswer(now: now)
            if pendingAnswer != nil { return }
        }
        guard let check = preferences.focusCheck, let status = check.status(of: snapshot, now: now) else {
            asksFocusCheck = false
            return
        }
        switch status {
        case .nextCheck:
            asksFocusCheck = false
        case .awaitingAnswer:
            asksFocusCheck = true
        case let .forgotten(since):
            stopForgottenSession(since: since, now: now)
        }
    }

    /// Réponse venue d'une notification alors que l'état local n'est peut-être pas à jour
    /// (montre réveillée par la notification envoyée par l'iPhone, par exemple).
    @ObservationIgnored private var pendingAnswer: (keepGoing: Bool, at: Date)?
    /// Durée pendant laquelle une réponse peut encore s'appliquer à l'état reçu de l'autre appareil.
    static let pendingAnswerLifetime: TimeInterval = 2 * 60

    /// Réponse à la question : continuer, ou arrêter maintenant.
    ///
    /// Une réponse explicite l'emporte toujours, même arrivée après le délai d'abandon.
    /// Si la session n'est pas (encore) connue ici, la réponse est gardée quelques minutes
    /// et appliquée dès que l'état de l'autre appareil arrive.
    public func answerFocusCheck(keepGoing: Bool, now: Date = .now) {
        asksFocusCheck = false
        guard Self.isRunningFocus(snapshot) else {
            pendingAnswer = (keepGoing, now)
            sync.refresh()
            return
        }
        pendingAnswer = nil
        if keepGoing {
            send(.confirmFocus, now: now)
        } else {
            send(.stop, now: now)
        }
    }

    /// Réponse donnée depuis une notification : l'app vient peut-être d'être réveillée avec
    /// un état en retard. On demande d'abord l'état de l'autre appareil, puis on applique
    /// la réponse dès qu'il arrive (ou au bout de quelques secondes avec l'état local).
    public func answerFocusCheckFromNotification(keepGoing: Bool, now: Date = .now) {
        asksFocusCheck = false
        pendingAnswer = (keepGoing, now)
        sync.refresh()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            self?.applyPendingAnswer(now: .now)
        }
    }

    private static func isRunningFocus(_ s: TimerSnapshot) -> Bool {
        s.phase == .focus && s.isRunning && !s.isOver
    }

    /// Une question « Toujours concentré ? » a été posée (ou la session est jugée oubliée).
    private func isAwaitingFocusAnswer(_ s: TimerSnapshot, now: Date) -> Bool {
        guard let check = preferences.focusCheck, let status = check.status(of: s, now: now) else { return false }
        if case .nextCheck = status { return false }
        return true
    }

    /// Applique une réponse gardée en attente si l'état reçu la concerne.
    private func applyPendingAnswer(now: Date) {
        guard let pending = pendingAnswer else { return }
        guard now.timeIntervalSince(pending.at) < Self.pendingAnswerLifetime else {
            pendingAnswer = nil
            return
        }
        // « Continuer » vaut pour un focus en cours ; « Arrêter » seulement si la question
        // concerne bien cette session (pour ne pas arrêter une session lancée entre-temps).
        let applies = pending.keepGoing ? Self.isRunningFocus(snapshot) : isAwaitingFocusAnswer(snapshot, now: now)
        guard applies else { return }
        pendingAnswer = nil
        asksFocusCheck = false
        send(pending.keepGoing ? .confirmFocus : .stop, now: now)
    }

    /// Session oubliée : arrêtée à l'heure de la question, le temps écoulé depuis est marqué non confirmé.
    func stopForgottenSession(since: Date, now: Date) {
        asksFocusCheck = false
        let id = snapshot.sessionID
        var next = TimerEngine.reduce(snapshot, action: .stop, strategy: strategy, now: since, deviceID: deviceID)
        guard next != snapshot else { return }
        // L'arrêt date de la question, mais la modification est d'aujourd'hui (pour la synchro).
        next.updatedAt = max(now, snapshot.updatedAt)
        record(HistoryLog.events(from: snapshot, to: next, action: .stop, now: since))
        recorder?.record(.unconfirmedTime(id: id, seconds: max(0, now.timeIntervalSince(since))))
        commit(next, push: true)
    }

    // MARK: - Interne

    private func record(_ events: [HistoryEvent]) {
        for event in events {
            if case let .segment(segment) = event {
                breakTracker.observe(segment)
                saveBreakTracker()
            }
            recorder?.record(event)
        }
    }

    private func saveBreakTracker() {
        if let data = try? JSONEncoder().encode(breakTracker) {
            defaults.set(data, forKey: Self.breakTrackerKey)
        }
    }

    /// Heure de l'alerte « session trop longue » qui serait programmée maintenant (pour les tests).
    public var pendingNoBreakAlert: Date? {
        guard preferences.breakReminderEnabled, snapshot.phase == .focus, snapshot.isRunning, let start = snapshot.phaseStartedAt else { return nil }
        var copy = breakTracker
        return copy.nextAlert(focusStart: start, now: .now)
    }

    func receiveRemote(_ remote: TimerSnapshot, now: Date = .now) {
        let merged = TimerEngine.merge(local: snapshot, remote: remote)
        guard merged != snapshot else { return }
        closeReplacedSession(by: merged, now: now)
        // Session lancée sur l'autre appareil : on la crée aussi dans l'historique local,
        // pour que les phases faites ici s'y rattachent.
        if let start = merged.sessionStartedAt, merged.sessionID != snapshot.sessionID || snapshot.sessionStartedAt == nil {
            recorder?.record(.sessionStarted(id: merged.sessionID, config: merged.config, at: start))
        }
        commit(merged, push: false)
        applyPendingAnswer(now: now)
    }

    /// Une session lancée sur l'autre appareil remplace celle qui tournait ici, alors que
    /// cet appareil ne la connaissait pas (état pas à jour) : on clôture la session locale
    /// dans l'historique, au moment où la nouvelle a commencé, pour ne pas la perdre du bilan.
    private func closeReplacedSession(by merged: TimerSnapshot, now: Date) {
        let local = snapshot
        guard merged.sessionID != local.sessionID, !local.isOver, local.sessionStartedAt != nil,
              merged.previousSessionID != local.sessionID else { return }
        var end = merged.sessionStartedAt ?? merged.updatedAt
        end = min(max(end, local.updatedAt), now)
        let stopped = TimerEngine.reduce(local, action: .stop, strategy: strategy, now: end, deviceID: deviceID)
        record(HistoryLog.events(from: local, to: stopped, action: .stop, now: end))
    }

    private func commit(_ newSnapshot: TimerSnapshot, push: Bool) {
        snapshot = newSnapshot
        if let data = try? JSONEncoder().encode(newSnapshot) {
            defaults.set(data, forKey: Self.snapshotKey)
        }
        // Alerte « session trop longue » : programmée dès le début du focus, pour arriver
        // même app fermée ; replanifiée ou annulée à chaque changement d'état.
        var noBreakAlert: Date?
        if preferences.breakReminderEnabled, newSnapshot.phase == .focus, newSnapshot.isRunning, !newSnapshot.isOver,
           let start = newSnapshot.phaseStartedAt {
            noBreakAlert = breakTracker.nextAlert(focusStart: start, now: .now)
            saveBreakTracker()
        }
        let checks = preferences.focusCheck?.notificationTimes(for: newSnapshot) ?? []
        notifier?.schedule(for: newSnapshot, noBreakAlert: noBreakAlert, focusChecks: checks)
        if push { sync.push(newSnapshot) }
        scheduleFinishWatcher()
        for observer in commitObservers { observer(newSnapshot) }
    }

    /// Une session rapide pas encore lancée suit les réglages du lancement rapide.
    private func applyPreferencesToUnstartedQuickSession() {
        guard snapshot.isSessionUnstarted, snapshot.isIdle, snapshot.config.isQuickLaunch else { return }
        var config = preferences.quickConfig
        config.intention = snapshot.config.intention
        config.tag = snapshot.config.tag
        guard config != snapshot.config else { return }
        var updated = TimerEngine.initialSnapshot(config: config, sessionID: snapshot.sessionID)
        updated.updatedAt = .now
        updated.updatedBy = deviceID
        commit(updated, push: true)
    }

    /// Réveille le store pile à la fin de la phase (sans tic chaque seconde).
    private func scheduleFinishWatcher() {
        finishTask?.cancel()
        guard let endDate = snapshot.endDate, !snapshot.isOver else { return }
        let watched = snapshot
        finishTask = Task { [weak self] in
            let delay = endDate.timeIntervalSinceNow
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled, let self, self.snapshot == watched else { return }
            self.phaseDidFinish(watched, at: endDate)
        }
    }

    private func phaseDidFinish(_ finished: TimerSnapshot, at endDate: Date) {
        onPhaseFinished?(finished.phase)
        onPhaseEnded?(PhaseEndKind.of(finished))
        guard let auto = shouldAutoAdvance(finished) else { return }
        // On utilise l'heure de fin exacte (et non « maintenant ») : tous les appareils
        // calculent ainsi le même état suivant, sans dérive ni conflit.
        send(.advance(autoStart: auto), now: endDate)
    }

    /// `nil` = attendre l'utilisateur ; sinon passer à la suite (en démarrant ou non).
    private func shouldAutoAdvance(_ s: TimerSnapshot) -> Bool? {
        let config = s.config
        switch s.mode {
        case .routine:
            return s.endsAutomatically ? true : nil
        case .pomodoro:
            if s.phase == .focus {
                // Dernière session : la session se termine d'elle-même.
                if config.makeStrategy().next(after: s, focusElapsed: s.plannedDuration ?? 0) == nil { return false }
                return config.pomodoro.autoStartBreak ? true : nil
            }
            return config.pomodoro.autoStartFocus ? true : nil
        case .flowmodoro:
            return s.phase.isBreak && config.flowmodoro.autoStartFocus ? true : nil
        }
    }
}
