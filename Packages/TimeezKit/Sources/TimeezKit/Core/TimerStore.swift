import Foundation
import Observation

/// Point d'entrée de l'interface : détient l'état courant, applique les actions,
/// persiste localement, programme les notifications et synchronise.
@MainActor
@Observable
public final class TimerStore {
    public private(set) var snapshot: TimerSnapshot
    public private(set) var syncStatus: SyncStatus = .idle
    public private(set) var preferences: Preferences

    /// Appelé quand la phase courante atteint sa fin pendant que l'app est ouverte
    /// (pour un retour haptique ou sonore côté interface).
    @ObservationIgnored public var onPhaseFinished: ((Phase) -> Void)?

    public let deviceID: String

    @ObservationIgnored private let sync: TimerSync
    @ObservationIgnored private let preferencesStore: PreferencesStore
    @ObservationIgnored private let notifier: PhaseNotifier?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var finishTask: Task<Void, Never>?

    private static let snapshotKey = "timeez.snapshot"
    private static let deviceIDKey = "timeez.deviceID"

    /// Stratégie de la session en cours (celle du mode du snapshot).
    /// Un changement de mode dans les réglages s'applique quand la phase est inactive,
    /// sinon au début du prochain focus.
    public var strategy: SessionStrategy {
        preferences.strategy(for: snapshot.mode)
    }

    /// Pause gagnée jusqu'ici pendant un focus Flowmodoro (`nil` dans les autres cas).
    public func earnedBreak(at now: Date = .now) -> TimeInterval? {
        guard snapshot.mode == .flowmodoro, snapshot.phase == .focus else { return nil }
        return preferences.flowmodoro.breakDuration(forFocus: snapshot.elapsed(at: now))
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
        if let data = defaults.data(forKey: Self.snapshotKey),
           let saved = try? JSONDecoder().decode(TimerSnapshot.self, from: data) {
            snapshot = saved
        } else {
            snapshot = TimerEngine.initialSnapshot(strategy: preferences.strategy(for: preferences.mode))
        }
        if snapshot.isIdle, snapshot.phase == .focus, snapshot.mode != preferences.mode {
            snapshot = TimerEngine.initialSnapshot(strategy: preferences.strategy(for: preferences.mode))
        }

        sync.onRemoteSnapshot = { [weak self] remote in self?.receiveRemote(remote) }
        sync.onStatusChange = { [weak self] status in self?.syncStatus = status }
        preferencesStore.onRemoteChange = { [weak self] remote in
            guard let self, remote.updatedAt > self.preferences.updatedAt else { return }
            self.preferences = remote
            self.applyPreferencesToIdlePhase()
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
        applyPreferencesToIdlePhase()
    }

    // MARK: - Actions

    public func send(_ action: TimerAction, now: Date = .now) {
        let preferred = preferences.strategy(for: preferences.mode)
        let active = action == .restartCycle ? preferred : strategy
        var next = TimerEngine.reduce(snapshot, action: action, strategy: active, now: now, deviceID: deviceID)
        // Changement de mode en attente : appliqué dès qu'un nouveau focus commence.
        let isAdvance = if case .advance = action { true } else { false }
        if next.mode != preferences.mode, next.phase == .focus, isAdvance || next.isIdle {
            next = switchedMode(next, to: preferred, now: now)
        }
        guard next != snapshot else { return }
        commit(next, push: true)
    }

    /// Bouton principal : démarre, met en pause, ou passe à la phase suivante si terminée.
    /// En Flowmodoro, « Pause » pendant le focus lance directement la pause calculée.
    public func primaryAction(now: Date = .now) {
        if snapshot.mode == .flowmodoro, snapshot.phase == .focus, snapshot.isRunning {
            send(.advance(autoStart: true), now: now)
        } else if snapshot.isFinished(at: now) {
            send(.advance(autoStart: true), now: now)
        } else if snapshot.isRunning {
            send(.pause, now: now)
        } else {
            send(.start, now: now)
        }
    }

    // MARK: - Interne

    private func receiveRemote(_ remote: TimerSnapshot) {
        let merged = TimerEngine.merge(local: snapshot, remote: remote)
        guard merged != snapshot else { return }
        commit(merged, push: false)
    }

    private func commit(_ newSnapshot: TimerSnapshot, push: Bool) {
        snapshot = newSnapshot
        if let data = try? JSONEncoder().encode(newSnapshot) {
            defaults.set(data, forKey: Self.snapshotKey)
        }
        notifier?.schedule(for: newSnapshot)
        if push { sync.push(newSnapshot) }
        scheduleFinishWatcher()
    }

    /// Si l'utilisateur change une durée alors que la phase n'a pas commencé,
    /// on l'applique tout de suite.
    private func applyPreferencesToIdlePhase() {
        guard snapshot.isIdle else { return }
        if snapshot.mode != preferences.mode {
            guard snapshot.phase == .focus else { return }
            commit(switchedMode(snapshot, to: preferences.strategy(for: preferences.mode), now: .now), push: true)
            return
        }
        guard snapshot.mode == .pomodoro else { return }
        let duration = preferences.pomodoro.duration(for: snapshot.phase)
        guard snapshot.plannedDuration != duration else { return }
        var updated = snapshot
        updated.plannedDuration = duration
        updated.updatedAt = .now
        updated.updatedBy = deviceID
        commit(updated, push: true)
    }

    /// Recommence un cycle dans le mode demandé, en gardant l'état démarré / arrêté.
    private func switchedMode(_ current: TimerSnapshot, to strategy: SessionStrategy, now: Date) -> TimerSnapshot {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s.startedAt = current.startedAt
        s.updatedAt = now
        s.updatedBy = deviceID
        return s
    }

    /// Réveille le store pile à la fin de la phase (sans tic chaque seconde).
    private func scheduleFinishWatcher() {
        finishTask?.cancel()
        guard let endDate = snapshot.endDate else { return }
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
        guard preferences.autoStartNext else { return }
        // On utilise l'heure de fin exacte (et non « maintenant ») : tous les appareils
        // calculent ainsi le même état suivant, sans dérive ni conflit.
        send(.advance(autoStart: true), now: endDate)
    }
}
