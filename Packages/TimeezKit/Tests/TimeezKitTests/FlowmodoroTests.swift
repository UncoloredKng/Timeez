import XCTest
@testable import TimeezKit

final class FlowmodoroTests: XCTestCase {
    let strategy = FlowmodoroStrategy()
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func reduce(_ s: TimerSnapshot, _ a: TimerAction, at seconds: TimeInterval, device: String = "A") -> TimerSnapshot {
        TimerEngine.reduce(s, action: a, strategy: strategy, now: t0.addingTimeInterval(seconds), deviceID: device)
    }

    // MARK: - Stratégie

    func testFocusHasNoPlannedDurationAndCountsUp() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        XCTAssertEqual(s.mode, .flowmodoro)
        XCTAssertEqual(s.phase, .focus)
        XCTAssertNil(s.plannedDuration)
        s = reduce(s, .start, at: 0)
        XCTAssertNil(s.remaining(at: t0.addingTimeInterval(3600)))
        XCTAssertEqual(s.elapsed(at: t0.addingTimeInterval(3600)), 3600)
        XCTAssertFalse(s.isFinished(at: t0.addingTimeInterval(10 * 3600)))
        XCTAssertNil(s.endDate, "Pas de notification de fin pour un focus sans durée")
    }

    func testBreakIsFocusDividedByRatio() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .start, at: 0)
        s = reduce(s, .advance(autoStart: true), at: 50 * 60)
        XCTAssertEqual(s.phase, .shortBreak)
        XCTAssertEqual(s.plannedDuration, 10 * 60)
        XCTAssertEqual(s.completedFocusCount, 1)
        XCTAssertTrue(s.isRunning)
        XCTAssertEqual(s.endDate, t0.addingTimeInterval(60 * 60))
    }

    func testPausedTimeDoesNotCountAsFocus() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .start, at: 0)
        s = reduce(s, .pause, at: 20 * 60)
        s = reduce(s, .start, at: 60 * 60)
        s = reduce(s, .advance(autoStart: false), at: 90 * 60)
        // 20 + 30 = 50 min de focus effectif → 10 min de pause.
        XCTAssertEqual(s.plannedDuration, 10 * 60)
    }

    func testBreakIsClampedBetweenMinimumAndMaximum() {
        let settings = FlowmodoroSettings()
        XCTAssertEqual(settings.breakDuration(forFocus: 0), 2 * 60)
        XCTAssertEqual(settings.breakDuration(forFocus: 2 * 60), 2 * 60)
        XCTAssertEqual(settings.breakDuration(forFocus: 25 * 60), 5 * 60)
        XCTAssertEqual(settings.breakDuration(forFocus: 4 * 3600), 30 * 60)
    }

    func testCustomRatioAndRatioBounds() {
        XCTAssertEqual(FlowmodoroSettings(breakRatio: 3).breakDuration(forFocus: 30 * 60), 10 * 60)
        XCTAssertEqual(FlowmodoroSettings(breakRatio: 0).breakRatio, 2)
        XCTAssertEqual(FlowmodoroSettings(breakRatio: 50).breakRatio, 10)
    }

    func testAfterBreakComesAnOpenFocus() {
        var s = TimerEngine.initialSnapshot(strategy: strategy)
        s = reduce(s, .start, at: 0)
        s = reduce(s, .advance(autoStart: true), at: 25 * 60)
        s = reduce(s, .advance(autoStart: false), at: 30 * 60)
        XCTAssertEqual(s.phase, .focus)
        XCTAssertNil(s.plannedDuration)
        XCTAssertTrue(s.isIdle)
        XCTAssertEqual(s.completedFocusCount, 1)
    }

    func testMergeKeepsMostRecentFlowmodoroState() {
        var a = TimerEngine.initialSnapshot(strategy: strategy)
        a = reduce(a, .start, at: 0, device: "A")
        let b = reduce(a, .advance(autoStart: true), at: 40 * 60, device: "B")
        XCTAssertEqual(TimerEngine.merge(local: a, remote: b), b)
        XCTAssertEqual(TimerEngine.merge(local: b, remote: a), b)
        XCTAssertEqual(b.plannedDuration, 8 * 60)
    }

    // MARK: - Préférences

    func testOldPreferencesWithoutModeStillDecode() throws {
        let json = #"{"pomodoro":{"focusMinutes":30,"shortBreakMinutes":5,"longBreakMinutes":15,"focusesBeforeLongBreak":4},"autoStartNext":true,"updatedAt":0}"#
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        XCTAssertEqual(prefs.mode, .pomodoro)
        XCTAssertEqual(prefs.pomodoro.focusMinutes, 30)
        XCTAssertEqual(prefs.flowmodoro.breakRatio, 5)
        // L'ancien « Enchaîner automatiquement » est réparti sur les nouveaux réglages.
        XCTAssertTrue(prefs.pomodoro.autoStartBreak)
        XCTAssertTrue(prefs.pomodoro.autoStartFocus)
        XCTAssertTrue(prefs.flowmodoro.autoStartFocus)
    }

    func testPreferencesRoundTrip() throws {
        let prefs = Preferences(mode: .flowmodoro, flowmodoro: FlowmodoroSettings(breakRatio: 4), updatedAt: t0)
        let decoded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        XCTAssertEqual(decoded, prefs)
    }

    // MARK: - Store

    @MainActor
    private func makeStore() -> TimerStore {
        let suite = "timeez.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return TimerStore(preferencesStore: PreferencesStore(local: defaults, useICloud: false), notifier: nil, defaults: defaults)
    }

    @MainActor
    func testSwitchingModeWhileIdleAppliesImmediately() {
        let store = makeStore()
        XCTAssertEqual(store.snapshot.mode, .pomodoro)
        store.updatePreferences { $0.mode = .flowmodoro }
        XCTAssertEqual(store.snapshot.mode, .flowmodoro)
        XCTAssertNil(store.snapshot.plannedDuration)
    }

    @MainActor
    func testChangingQuickLaunchModeNeverInterruptsARunningSession() {
        let store = makeStore()
        store.send(.start, now: t0)
        store.updatePreferences { $0.mode = .flowmodoro }
        XCTAssertEqual(store.snapshot.mode, .pomodoro, "La session en cours n'est pas interrompue")
        store.send(.advance(autoStart: true), now: t0.addingTimeInterval(25 * 60))
        XCTAssertEqual(store.snapshot.mode, .pomodoro)
        // Le prochain lancement rapide utilise le nouveau mode.
        store.beginQuick(now: t0.addingTimeInterval(40 * 60))
        XCTAssertEqual(store.snapshot.mode, .flowmodoro)
        XCTAssertNil(store.snapshot.plannedDuration)
        XCTAssertTrue(store.snapshot.isRunning)
    }

    @MainActor
    func testPrimaryActionDuringFlowFocusStartsEarnedBreak() {
        let store = makeStore()
        store.updatePreferences { $0.mode = .flowmodoro }
        store.primaryAction(now: t0)
        XCTAssertTrue(store.snapshot.isRunning)
        XCTAssertEqual(store.earnedBreak(at: t0.addingTimeInterval(45 * 60)), 9 * 60)
        store.primaryAction(now: t0.addingTimeInterval(45 * 60))
        XCTAssertEqual(store.snapshot.phase, .shortBreak)
        XCTAssertEqual(store.snapshot.plannedDuration, 9 * 60)
        XCTAssertTrue(store.snapshot.isRunning)
        XCTAssertNil(store.earnedBreak())
    }
}
