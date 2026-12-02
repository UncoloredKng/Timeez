import XCTest
@testable import TimeezKit

/// Colonne « À suivre » de l'écran partagé en paysage.
final class UpNextTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 7_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    func testPomodoroShowsNextPhasesWithTheirStartTimes() {
        let config = SessionConfig(mode: .pomodoro, pomodoro: PomodoroSettings(focusMinutes: 25, shortBreakMinutes: 5))
        var s = TimerEngine.initialSnapshot(config: config)
        s = TimerEngine.reduce(s, action: .start, strategy: config.makeStrategy(), now: t0, deviceID: "A")

        let entries = UpNext.entries(for: s, strategy: config.makeStrategy(), now: at(10))
        XCTAssertEqual(entries.count, 4)
        XCTAssertEqual(entries[0].phase, .shortBreak)
        XCTAssertEqual(entries[0].startsAt, at(25))
        XCTAssertEqual(entries[1].phase, .focus)
        XCTAssertEqual(entries[1].startsAt, at(30))
        XCTAssertEqual(entries[2].startsAt, at(55))
    }

    func testPausedTimerShowsNoTimes() {
        let config = SessionConfig(mode: .pomodoro)
        let s = TimerEngine.initialSnapshot(config: config)
        let entries = UpNext.entries(for: s, strategy: config.makeStrategy(), now: t0)
        XCTAssertFalse(entries.isEmpty)
        XCTAssertTrue(entries.allSatisfy { $0.startsAt == nil })
    }

    func testLastPomodoroHasNothingAfter() {
        let config = SessionConfig(mode: .pomodoro, pomodoro: PomodoroSettings(totalSessions: 1))
        var s = TimerEngine.initialSnapshot(config: config)
        s = TimerEngine.reduce(s, action: .start, strategy: config.makeStrategy(), now: t0, deviceID: "A")
        XCTAssertTrue(UpNext.entries(for: s, strategy: config.makeStrategy(), now: at(1)).isEmpty)
    }

    func testFlowmodoroFocusShowsTheEarnedBreak() {
        let config = SessionConfig(mode: .flowmodoro)
        var s = TimerEngine.initialSnapshot(config: config)
        s = TimerEngine.reduce(s, action: .start, strategy: config.makeStrategy(), now: t0, deviceID: "A")
        let entries = UpNext.entries(for: s, strategy: config.makeStrategy(), now: at(50))
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].phase, .shortBreak)
        XCTAssertNil(entries[0].startsAt)
    }

    func testRoutineListsRemainingSteps() {
        let items = (1...6).map {
            RoutineItem(stepID: UUID(), title: "Étape \($0)", symbol: "sun.max", phase: .step, duration: 120, estimate: 120, endsAutomatically: true)
        }
        var s = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro))
        s.mode = .routine
        s.phase = .step
        s.plannedDuration = 120
        s.routineItems = items
        s.itemIndex = 1
        s.startedAt = t0
        let entries = UpNext.entries(for: s, strategy: PomodoroStrategy(), now: at(1))
        XCTAssertEqual(entries.map(\.title), ["Étape 3", "Étape 4", "Étape 5", "Étape 6"])
        XCTAssertEqual(entries[0].startsAt, at(2))
        XCTAssertEqual(entries[1].startsAt, at(4))
    }
}
