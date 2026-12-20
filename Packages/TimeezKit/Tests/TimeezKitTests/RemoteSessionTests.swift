import XCTest
import SwiftData
@testable import TimeezKit

/// Synchro : réponses aux notifications sur un état en retard, et session remplacée
/// par l'autre appareil (retours de Fabio du 1er décembre).
final class RemoteSessionTests: XCTestCase {
    private final class FakeSync: TimerSync {
        var onRemoteSnapshot: (@MainActor (TimerSnapshot) -> Void)?
        var onStatusChange: (@MainActor (SyncStatus) -> Void)?
        var pushed: [TimerSnapshot] = []
        var refreshes = 0
        func start() {}
        func push(_ snapshot: TimerSnapshot) { pushed.append(snapshot) }
        func refresh() { refreshes += 1 }
    }

    /// Garde le conteneur SwiftData en vie pendant tout le test : s'il est libéré à la fin de
    /// `makeStore()`, lire une session de l'historique fait planter la suite (signal 5).
    private var container: ModelContainer?

    override func tearDown() {
        container = nil
        super.tearDown()
    }

    @MainActor
    private func makeStore() -> (TimerStore, FakeSync, HistoryStore) {
        let sync = FakeSync()
        let defaults = UserDefaults(suiteName: "timeez.tests.\(UUID().uuidString)")!
        let store = TimerStore(sync: sync, preferencesStore: PreferencesStore(local: defaults, useICloud: false), notifier: nil, defaults: defaults)
        let container = TimeezDatabase.makeContainer(inMemory: true)
        self.container = container
        let history = HistoryStore(context: container.mainContext)
        store.recorder = history
        return (store, sync, history)
    }

    private func runningFlow(at date: Date, device: String = "watch", previous: UUID? = nil) -> TimerSnapshot {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .flowmodoro, title: "Deep work"))
        s.previousSessionID = previous
        return TimerEngine.reduce(s, action: .start, strategy: s.config.makeStrategy(), now: date, deviceID: device)
    }

    // MARK: - Session remplacée

    /// La montre, pas à jour, relance « Deep work » : la longue session de l'iPhone
    /// doit rester dans le bilan, clôturée au moment de la relance.
    @MainActor
    func testUnknownSessionReplacedByOtherDeviceIsKeptInHistory() throws {
        let (store, _, history) = makeStore()
        let start = Date.now.addingTimeInterval(-3 * 3600)
        store.begin(SessionConfig(mode: .flowmodoro, title: "Deep work"), now: start)
        let phoneSession = store.snapshot.sessionID

        let restart = start.addingTimeInterval(80 * 60)
        let remote = runningFlow(at: restart, previous: UUID())
        store.receiveRemote(remote)

        XCTAssertEqual(store.snapshot.sessionID, remote.sessionID)
        let closed = try XCTUnwrap(history.session(phoneSession))
        XCTAssertEqual(closed.endedAt, restart)
        XCTAssertEqual(closed.focusDuration, 80 * 60, accuracy: 1)
        XCTAssertNotNil(history.session(remote.sessionID))
    }

    /// L'autre appareil connaissait la session et l'a déjà clôturée : rien en double.
    @MainActor
    func testKnownSessionReplacedByOtherDeviceIsNotClosedTwice() throws {
        let (store, _, history) = makeStore()
        let start = Date.now.addingTimeInterval(-3 * 3600)
        store.begin(SessionConfig(mode: .flowmodoro, title: "Deep work"), now: start)
        let phoneSession = store.snapshot.sessionID

        let remote = runningFlow(at: start.addingTimeInterval(80 * 60), previous: phoneSession)
        store.receiveRemote(remote)

        XCTAssertEqual(store.snapshot.sessionID, remote.sessionID)
        XCTAssertNil(history.session(phoneSession)?.endedAt)
    }

    @MainActor
    func testBeginRemembersThePreviousSession() {
        let (store, _, _) = makeStore()
        let first = store.snapshot.sessionID
        store.begin(SessionConfig(mode: .flowmodoro), now: .now)
        XCTAssertEqual(store.snapshot.previousSessionID, first)
        let second = store.snapshot.sessionID
        store.send(.restartCycle)
        XCTAssertEqual(store.snapshot.previousSessionID, second)
    }

    func testPreviousSessionSurvivesEncoding() throws {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro))
        s.previousSessionID = UUID()
        let decoded = try JSONDecoder().decode(TimerSnapshot.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(decoded.previousSessionID, s.previousSessionID)
    }

    // MARK: - Réponse à une notification sur un état en retard

    /// La montre ouvre la notification sans connaître la session : « Oui, je continue »
    /// est gardé et appliqué dès que l'état de l'iPhone arrive.
    @MainActor
    func testContinueAnswerWaitsForTheOtherDeviceState() {
        let (store, sync, _) = makeStore()
        XCTAssertFalse(store.snapshot.isRunning)

        store.answerFocusCheck(keepGoing: true, now: .now)
        XCTAssertGreaterThan(sync.refreshes, 0, "L'état de l'autre appareil est demandé")
        XCTAssertTrue(sync.pushed.isEmpty)

        let remote = runningFlow(at: .now.addingTimeInterval(-30 * 60), device: "phone")
        store.receiveRemote(remote)

        XCTAssertEqual(store.snapshot.sessionID, remote.sessionID)
        XCTAssertTrue(store.snapshot.isRunning, "La session continue")
        XCTAssertNotNil(store.snapshot.focusConfirmedAt)
        XCTAssertEqual(sync.pushed.last?.focusConfirmedAt, store.snapshot.focusConfirmedAt, "La confirmation repart vers l'iPhone")
    }

    /// « Arrêter » gardé en attente n'arrête pas une session qui n'a pas encore posé la question.
    @MainActor
    func testPendingStopDoesNotStopAFreshSession() {
        let (store, _, _) = makeStore()
        store.answerFocusCheck(keepGoing: false, now: .now)
        store.receiveRemote(runningFlow(at: .now.addingTimeInterval(-60), device: "phone"))
        XCTAssertTrue(store.snapshot.isRunning)
        XCTAssertFalse(store.snapshot.isOver)
    }

    /// Une réponse explicite, même tardive, l'emporte sur l'abandon automatique.
    @MainActor
    func testLateContinueAnswerWinsOverForgottenSession() {
        let (store, _, _) = makeStore()
        let start = Date.now.addingTimeInterval(-50 * 60)
        store.begin(SessionConfig(mode: .flowmodoro, title: "Deep work"), now: start)
        // Question à 25 min, abandon à 35 min : il est 50 min, mais l'utilisateur répond « oui ».
        store.answerFocusCheckFromNotification(keepGoing: true, now: .now)
        store.evaluateFocusCheck(now: .now)
        XCTAssertTrue(store.snapshot.isRunning)
        XCTAssertFalse(store.snapshot.isOver)
        XCTAssertNotNil(store.snapshot.focusConfirmedAt)
    }
}
