import XCTest
import SwiftData
@testable import TimeezKit

final class FocusCheckTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 6_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    private func flowFocus(startedAt minutes: Double = 0) -> TimerSnapshot {
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .flowmodoro, title: "Deep work"))
        s = TimerEngine.reduce(s, action: .start, strategy: s.config.makeStrategy(), now: at(minutes), deviceID: "A")
        return s
    }

    func testCheckSchedule() {
        let check = FocusCheck(intervalMinutes: 25)
        let s = flowFocus()
        XCTAssertEqual(check.checkTime(for: s), at(25))
        XCTAssertEqual(check.notificationTimes(for: s), [at(25), at(30)])
        XCTAssertEqual(check.status(of: s, now: at(10)), .nextCheck(at(25)))
        XCTAssertEqual(check.status(of: s, now: at(26)), .awaitingAnswer(since: at(25)))
        XCTAssertEqual(check.status(of: s, now: at(35)), .forgotten(since: at(25)))
    }

    func testConfirmationPushesTheNextCheck() {
        let check = FocusCheck(intervalMinutes: 25)
        var s = flowFocus()
        s = TimerEngine.reduce(s, action: .confirmFocus, strategy: s.config.makeStrategy(), now: at(27), deviceID: "A")
        XCTAssertEqual(s.focusConfirmedAt, at(27))
        XCTAssertEqual(check.checkTime(for: s), at(52))
        XCTAssertEqual(check.status(of: s, now: at(40)), .nextCheck(at(52)))
    }

    func testNoCheckOutsideFocusOrBeforeAPomodoroEnds() {
        let check = FocusCheck(intervalMinutes: 25)
        var pomodoro = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro))
        pomodoro = TimerEngine.reduce(pomodoro, action: .start, strategy: pomodoro.config.makeStrategy(), now: t0, deviceID: "A")
        XCTAssertNil(check.checkTime(for: pomodoro), "Le focus de 25 min se termine avant la question")
        var long = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro, pomodoro: PomodoroSettings(focusMinutes: 50)))
        long = TimerEngine.reduce(long, action: .start, strategy: long.config.makeStrategy(), now: t0, deviceID: "A")
        XCTAssertEqual(check.checkTime(for: long), at(25))
        var paused = flowFocus()
        paused = TimerEngine.reduce(paused, action: .pause, strategy: paused.config.makeStrategy(), now: at(5), deviceID: "A")
        XCTAssertNil(check.checkTime(for: paused))
    }

    @MainActor
    func testForgottenSessionIsStoppedAtTheQuestionAndMarked() throws {
        let defaults = UserDefaults(suiteName: "timeez.tests.\(UUID().uuidString)")!
        let store = TimerStore(preferencesStore: PreferencesStore(local: defaults, useICloud: false), notifier: nil, defaults: defaults)
        let container = TimeezDatabase.makeContainer(inMemory: true)
        let history = HistoryStore(context: container.mainContext)
        store.recorder = history
        store.begin(SessionConfig(mode: .flowmodoro, title: "Deep work"), now: t0)

        store.evaluateFocusCheck(now: at(26))
        XCTAssertTrue(store.asksFocusCheck)
        store.answerFocusCheck(keepGoing: true, now: at(27))
        XCTAssertFalse(store.asksFocusCheck)
        XCTAssertTrue(store.snapshot.isRunning)

        // Plus de réponse : à 1 h 30, la session est arrêtée à l'heure de la question (52 min).
        store.evaluateFocusCheck(now: at(90))
        XCTAssertTrue(store.snapshot.isOver)
        let session = try XCTUnwrap(history.session(store.snapshot.sessionID))
        XCTAssertEqual(session.focusDuration, 52 * 60, accuracy: 1)
        XCTAssertEqual(session.unconfirmedSeconds, 38 * 60, accuracy: 1)
        XCTAssertEqual(session.endedAt, at(52))
        XCTAssertFalse(session.completed)
    }

    @MainActor
    func testFocusCheckCanBeDisabled() {
        let defaults = UserDefaults(suiteName: "timeez.tests.\(UUID().uuidString)")!
        let store = TimerStore(preferencesStore: PreferencesStore(local: defaults, useICloud: false), notifier: nil, defaults: defaults)
        store.updatePreferences { $0.focusCheckEnabled = false }
        store.begin(SessionConfig(mode: .flowmodoro), now: t0)
        store.evaluateFocusCheck(now: at(200))
        XCTAssertFalse(store.asksFocusCheck)
        XCTAssertTrue(store.snapshot.isRunning)
        XCTAssertEqual(Preferences().focusCheckMinutes, 25)
    }
}
