import XCTest
@testable import TimeezKit

final class NotificationTests: XCTestCase {
    func testPhaseEndKinds() {
        var pomodoro = TimerEngine.initialSnapshot(config: SessionConfig(mode: .pomodoro))
        XCTAssertEqual(PhaseEndKind.of(pomodoro), .focusEnded)
        pomodoro = TimerEngine.reduce(pomodoro, action: .advance(autoStart: false), strategy: pomodoro.config.makeStrategy(), now: .now, deviceID: "A")
        XCTAssertEqual(PhaseEndKind.of(pomodoro), .breakEnded)

        let plan = RoutinePlan(name: "Matin", steps: [RoutineStep(kind: .timed, name: "A"), RoutineStep(kind: .timed, name: "B")])
        var routine = TimerEngine.initialSnapshot(config: SessionConfig(mode: .routine, routine: plan, title: "Matin"))
        XCTAssertEqual(PhaseEndKind.of(routine), .stepEnded)
        routine = TimerEngine.reduce(routine, action: .advance(autoStart: true), strategy: routine.config.makeStrategy(), now: .now, deviceID: "A")
        XCTAssertEqual(PhaseEndKind.of(routine), .routineEnded)
        XCTAssertEqual(PhaseNotifier.endTitle(for: routine), "Matin terminée")
        XCTAssertNotEqual(PhaseEndKind.focusEnded.notificationCategory, PhaseEndKind.breakEnded.notificationCategory)
    }

    // MARK: - Session trop longue

    private let t0 = Date(timeIntervalSince1970: 5_000_000)
    private func at(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }
    private func segment(_ phase: Phase, from start: Double, minutes: Double, skipped: Bool = false) -> SegmentEvent {
        SegmentEvent(sessionID: UUID(), phase: phase, title: "", stepID: nil, startedAt: at(start), endedAt: at(start + minutes), duration: minutes * 60, planned: nil, skipped: skipped)
    }

    func testLongFocusAlertIsScheduledTwoHoursAfterStart() {
        var tracker = BreakTracker()
        // Flowmodoro : un focus commence, l'alerte est prévue 2 h plus tard (app fermée ou non).
        XCTAssertEqual(tracker.nextAlert(focusStart: at(0), now: at(0)), at(120))
        // Replanifiée à l'identique tant que la période continue.
        XCTAssertEqual(tracker.nextAlert(focusStart: at(0), now: at(30)), at(120))
    }

    func testPomodoroCyclesWithShortBreaksStillTriggerTheAlert() {
        var tracker = BreakTracker()
        // 25/5 : les pauses de 5 min ne sont pas de vraies pauses.
        var start = 0.0
        for _ in 0..<4 {
            tracker.observe(segment(.focus, from: start, minutes: 25))
            tracker.observe(segment(.shortBreak, from: start + 25, minutes: 5))
            start += 30
        }
        // 5e focus à 2 h : les 2 h sont tombées pendant une pause → rattrapage une minute après.
        XCTAssertEqual(tracker.nextAlert(focusStart: at(120), now: at(120)), at(121))
        // Une seule fois par période.
        XCTAssertNil(tracker.nextAlert(focusStart: at(120), now: at(125)))
        XCTAssertNil(tracker.nextAlert(focusStart: at(126), now: at(126)))
    }

    func testAlertAlreadyDeliveredDuringFocusIsNotRepeated() {
        var tracker = BreakTracker()
        _ = tracker.nextAlert(focusStart: at(0), now: at(0))
        // Le focus a continué au-delà de 2 h : la notification est partie, pas de doublon.
        XCTAssertNil(tracker.nextAlert(focusStart: at(0), now: at(130)))
    }

    func testRealBreakStartsANewPeriod() {
        var tracker = BreakTracker()
        tracker.observe(segment(.focus, from: 0, minutes: 130))
        XCTAssertNil(tracker.nextAlert(focusStart: at(0), now: at(130)))
        tracker.observe(segment(.longBreak, from: 130, minutes: 15))
        XCTAssertEqual(tracker.nextAlert(focusStart: at(145), now: at(145)), at(265))
    }

    @MainActor
    func testStoreSchedulesAlertWhenFocusStarts() {
        let defaults = UserDefaults(suiteName: "timeez.tests.\(UUID().uuidString)")!
        let store = TimerStore(preferencesStore: PreferencesStore(local: defaults, useICloud: false), notifier: nil, defaults: defaults)
        store.begin(SessionConfig(mode: .flowmodoro), now: .now)
        let alert = try? XCTUnwrap(store.pendingNoBreakAlert)
        XCTAssertNotNil(alert)
        XCTAssertEqual(alert?.timeIntervalSinceNow ?? 0, 2 * 3600, accuracy: 5)
        store.updatePreferences { $0.breakReminderEnabled = false }
        XCTAssertNil(store.pendingNoBreakAlert)
    }
}
