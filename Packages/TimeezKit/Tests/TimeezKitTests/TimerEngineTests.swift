import XCTest
@testable import TimeezKit

final class TimerEngineTests: XCTestCase {
    let strategy = PomodoroStrategy()
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func reduce(_ s: TimerSnapshot, _ a: TimerAction, at seconds: TimeInterval, device: String = "A") -> TimerSnapshot {
        TimerEngine.reduce(s, action: a, strategy: strategy, now: t0.addingTimeInterval(seconds), deviceID: device)
    }

    func testInitialSnapshotIsIdleFocus() {
        let s = TimerEngine.initialSnapshot(strategy: strategy)
        XCTAssertEqual(s.phase, .focus)
        XCTAssertEqual(s.plannedDuration, 25 * 60)
        XCTAssertTrue(s.isIdle)
    }

    func testRemainingIsComputedFromTimestamps() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .start, at: 0)
        XCTAssertTrue(s.isRunning)
        XCTAssertEqual(s.remaining(at: t0.addingTimeInterval(60)), 24 * 60)
        XCTAssertEqual(s.endDate, t0.addingTimeInterval(25 * 60))
    }

    func testPauseAndResumeKeepElapsedTime() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .start, at: 0)
        s = reduce(s, .pause, at: 100)
        XCTAssertTrue(s.isPaused)
        // Le temps ne s'écoule pas pendant la pause.
        XCTAssertEqual(s.remaining(at: t0.addingTimeInterval(10_000)), 1500 - 100)
        s = reduce(s, .start, at: 500)
        XCTAssertEqual(s.remaining(at: t0.addingTimeInterval(600)), 1500 - 200)
        XCTAssertEqual(s.endDate, t0.addingTimeInterval(500 + 1400))
    }

    func testFinishedPhaseCannotRestart() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .start, at: 0)
        XCTAssertTrue(s.isFinished(at: t0.addingTimeInterval(1500)))
        s = reduce(s, .pause, at: 2000)
        XCTAssertEqual(s.accumulated, 1500)
        let restarted = reduce(s, .start, at: 2100)
        XCTAssertFalse(restarted.isRunning)
    }

    func testPomodoroCycle() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        var phases: [Phase] = []
        for i in 0..<8 {
            s = reduce(s, .advance(autoStart: false), at: Double(i))
            phases.append(s.phase)
        }
        XCTAssertEqual(phases, [.shortBreak, .focus, .shortBreak, .focus, .shortBreak, .focus, .longBreak, .focus])
        // Le compteur couvre toute la session (sert au nombre total de sessions).
        XCTAssertEqual(s.completedFocusCount, 4)
    }

    func testAdvanceWithAutoStart() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .advance(autoStart: true), at: 42)
        XCTAssertEqual(s.phase, .shortBreak)
        XCTAssertEqual(s.startedAt, t0.addingTimeInterval(42))
        XCTAssertEqual(s.plannedDuration, 5 * 60)
    }

    func testResetKeepsPhase() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .advance(autoStart: true), at: 0)
        s = reduce(s, .reset, at: 30)
        XCTAssertEqual(s.phase, .shortBreak)
        XCTAssertTrue(s.isIdle)
    }

    func testMergeLastWriterWins() {
        let base = TimerEngine.initialSnapshot(strategy: strategy)
        let fromA = reduce(base, .start, at: 10, device: "A")
        let fromB = reduce(base, .advance(autoStart: false), at: 20, device: "B")
        XCTAssertEqual(TimerEngine.merge(local: fromA, remote: fromB), fromB)
        XCTAssertEqual(TimerEngine.merge(local: fromB, remote: fromA), fromB)
    }

    func testMergeTieIsDeterministic() {
        let base = TimerEngine.initialSnapshot(strategy: strategy)
        let a = reduce(base, .start, at: 10, device: "A")
        let b = reduce(base, .pause, at: 10, device: "B")
        XCTAssertEqual(TimerEngine.merge(local: a, remote: b), TimerEngine.merge(local: b, remote: a))
    }

    func testSnapshotRoundTripsThroughJSON() throws {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .start, at: 0)
        let data = try JSONEncoder().encode(s)
        XCTAssertEqual(try JSONDecoder().decode(TimerSnapshot.self, from: data), s)
    }
}
