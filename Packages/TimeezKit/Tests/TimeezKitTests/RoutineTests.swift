import XCTest
@testable import TimeezKit

final class RoutineTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 3_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    let water = RoutineStep(kind: .check, name: "Eau", minutes: 1)
    let stretch = RoutineStep(kind: .timed, name: "Étirements", minutes: 5)
    let breath = RoutineStep(kind: .breath, name: "Respiration", minutes: 3)
    let manual = RoutineStep(kind: .timed, name: "Lecture", minutes: 10, endsAutomatically: false)

    private func reduce(_ s: TimerSnapshot, _ a: TimerAction, at seconds: TimeInterval) -> TimerSnapshot {
        TimerEngine.reduce(s, action: a, strategy: s.config.makeStrategy(), now: at(seconds), deviceID: "A")
    }

    private func snapshot(_ steps: [RoutineStep]) -> TimerSnapshot {
        let plan = RoutinePlan(name: "Matin", steps: steps)
        return TimerEngine.initialSnapshot(config: SessionConfig(mode: .routine, routine: plan, title: plan.name))
    }

    // MARK: - Dépliage

    func testExpandSimpleSteps() {
        let items = RoutinePlan.expand([water, stretch, breath, manual])
        XCTAssertEqual(items.map(\.phase), [.step, .step, .shortBreak, .step])
        XCTAssertEqual(items.map(\.duration), [nil, 300, 180, 600])
        XCTAssertEqual(items.map(\.endsAutomatically), [false, true, true, false])
        XCTAssertEqual(items[0].estimate, 60)
        XCTAssertEqual(RoutinePlan(steps: [water, stretch, breath, manual]).plannedDuration, 60 + 300 + 180 + 600)
    }

    func testPomodoroFocusBlockUnrollsSessionsAndBreaks() {
        let block = RoutineStep(kind: .focus, name: "Focus", focusMode: .pomodoro, focusPomodoro: PomodoroSettings(focusMinutes: 20, shortBreakMinutes: 4, totalSessions: 3))
        let items = RoutinePlan.expand([block])
        XCTAssertEqual(items.map(\.phase), [.focus, .shortBreak, .focus, .shortBreak, .focus])
        XCTAssertEqual(items.map(\.duration), [1200, 240, 1200, 240, 1200])
        XCTAssertTrue(items.allSatisfy { $0.stepID == block.id })
        XCTAssertEqual(block.plannedDuration, 3 * 1200 + 2 * 240)
    }

    func testFlowmodoroBlockComputesItsBreakAtRuntime() {
        let block = RoutineStep(kind: .focus, name: "Flow", minutes: 40, focusMode: .flowmodoro, focusFlowmodoro: FlowmodoroSettings(breakRatio: 5))
        var s = snapshot([block, water])
        XCTAssertEqual(s.phase, .focus)
        XCTAssertNil(s.plannedDuration)
        s = reduce(s, .start, at: 0)
        s = reduce(s, .advance(autoStart: true), at: 30 * 60)
        XCTAssertEqual(s.phase, .shortBreak)
        XCTAssertEqual(s.plannedDuration, 6 * 60)
        XCTAssertEqual(s.completedFocusCount, 1)
    }

    // MARK: - Exécution

    func testRoutineRunsStepByStepAndEnds() {
        var s = snapshot([water, stretch, breath])
        XCTAssertEqual(s.currentItem?.title, "Eau")
        XCTAssertEqual(s.nextItem?.title, "Étirements")
        s = reduce(s, .start, at: 0)
        s = reduce(s, .advance(autoStart: true), at: 30)
        XCTAssertEqual(s.currentItem?.title, "Étirements")
        XCTAssertEqual(s.plannedDuration, 300)
        XCTAssertTrue(s.isRunning)
        s = reduce(s, .advance(autoStart: true), at: 330)
        XCTAssertEqual(s.phase, .shortBreak)
        s = reduce(s, .advance(autoStart: true), at: 510)
        XCTAssertTrue(s.isOver)
    }

    func testScheduleDeltaAndEstimatedEnd() {
        var s = snapshot([water, stretch, breath])
        s = reduce(s, .start, at: 0)
        // Eau prévue 1 min, faite en 30 s : 30 s d'avance.
        s = reduce(s, .advance(autoStart: true), at: 30)
        XCTAssertEqual(s.scheduleDelta, 30)
        // Fin estimée : 5 min d'étirements + 3 min de respiration.
        XCTAssertEqual(s.estimatedEnd(at: at(30)), at(30 + 300 + 180))
        // +1 min : prolonge l'étape.
        s = reduce(s, .extend(60), at: 60)
        XCTAssertEqual(s.plannedDuration, 360)
        // Une étape sans durée qui déborde fait perdre l'avance.
        var late = snapshot([water, stretch])
        late = reduce(late, .start, at: 0)
        XCTAssertEqual(late.scheduleDelta(at: at(150)), -90)
    }

    func testPostponeMovesStepToTheEnd() {
        var s = snapshot([water, stretch, breath])
        s = reduce(s, .start, at: 0)
        s = reduce(s, .postpone, at: 10)
        XCTAssertEqual(s.routineItems.map(\.title), ["Étirements", "Respiration", "Eau"])
        XCTAssertEqual(s.currentItem?.title, "Étirements")
        XCTAssertEqual(s.plannedDuration, 300)
        XCTAssertTrue(s.isRunning)
        XCTAssertTrue(s.routineItems.last?.postponed ?? false)
        // La dernière étape ne peut pas être reportée.
        s = reduce(s, .advance(autoStart: true), at: 310)
        s = reduce(s, .advance(autoStart: true), at: 490)
        XCTAssertEqual(s.currentItem?.title, "Eau")
        XCTAssertEqual(reduce(s, .postpone, at: 500), s)
    }

    func testSkippedStepIsRecordedAsSkippedAndCompletionNoted() {
        var s = snapshot([water, stretch])
        s = reduce(s, .start, at: 0)
        let skipped = reduce(s, .skip(autoStart: true), at: 5)
        var events = HistoryLog.events(from: s, to: skipped, action: .skip(autoStart: true), now: at(5))
        guard case let .segment(first) = events.first else { return XCTFail() }
        XCTAssertTrue(first.skipped)
        XCTAssertEqual(first.stepID, water.id)
        XCTAssertEqual(first.planned, 60, "Une tâche à cocher garde sa durée estimée")
        // « Terminer » une étape minutée plus tôt n'est pas un saut.
        let done = reduce(skipped, .advance(autoStart: true), at: 200)
        events = HistoryLog.events(from: skipped, to: done, action: .advance(autoStart: true), now: at(200))
        guard case let .segment(second) = events.first else { return XCTFail() }
        XCTAssertFalse(second.skipped)
        XCTAssertEqual(second.duration, 195)
        XCTAssertEqual(events.last, .sessionEnded(id: s.sessionID, at: at(200), completed: true))
    }

    func testStoppedRoutineIsNotCompleted() {
        var s = snapshot([water, stretch])
        s = reduce(s, .start, at: 0)
        let stopped = reduce(s, .stop, at: 20)
        XCTAssertEqual(HistoryLog.events(from: s, to: stopped, action: .stop, now: at(20)).last, .sessionEnded(id: s.sessionID, at: at(20), completed: false))
    }

    func testEmptyRoutineIsImmediatelyOver() {
        XCTAssertTrue(snapshot([]).isOver)
    }

    // MARK: - Planification

    func testScheduleStartTimeFromTargetEnd() {
        let schedule = RoutineSchedule(weekdays: [2], anchor: .end, hour: 8, minute: 0)
        XCTAssertTrue(schedule.startTime(forDuration: 39 * 60) == (7, 21))
        XCTAssertFalse(schedule.startsPreviousDay(forDuration: 39 * 60))
        let early = RoutineSchedule(weekdays: [2], anchor: .end, hour: 0, minute: 10)
        XCTAssertTrue(early.startTime(forDuration: 30 * 60) == (23, 40))
        XCTAssertTrue(early.startsPreviousDay(forDuration: 30 * 60))
        let start = RoutineSchedule(anchor: .start, hour: 6, minute: 45)
        XCTAssertTrue(start.startTime(forDuration: 3600) == (6, 45))
    }

    // MARK: - Suivi

    private func run(daysAgo: Int, completed: Bool = true, steps: [RoutineStepResult] = []) -> RoutineRun {
        let day = Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!
        return RoutineRun(startedAt: day, endedAt: day.addingTimeInterval(600), completed: completed, steps: steps)
    }

    /// Un mercredi midi, pour des calculs de jours stables.
    let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 12))!

    func testStreakCountsConsecutiveCompletedDays() {
        let runs = [run(daysAgo: 0), run(daysAgo: 1), run(daysAgo: 2), run(daysAgo: 4)]
        XCTAssertEqual(RoutineAnalytics.streak(runs, now: now), 3)
        // Pas encore faite aujourd'hui : la série d'hier compte toujours.
        XCTAssertEqual(RoutineAnalytics.streak([run(daysAgo: 1), run(daysAgo: 2)], now: now), 2)
        // Une exécution arrêtée ne compte pas.
        XCTAssertEqual(RoutineAnalytics.streak([run(daysAgo: 0, completed: false)], now: now), 0)
    }

    func testStreakIgnoresUnscheduledDays() {
        // Planifiée en semaine seulement : le week-end ne casse pas la série.
        let weekdays = RoutineSchedule(weekdays: [2, 3, 4, 5, 6])
        // Mercredi 25, mardi 24, lundi 23, vendredi 20 (samedi 21 et dimanche 22 non prévus).
        let runs = [run(daysAgo: 0), run(daysAgo: 1), run(daysAgo: 2), run(daysAgo: 5)]
        XCTAssertEqual(RoutineAnalytics.streak(runs, schedule: weekdays, now: now), 4)
        XCTAssertEqual(RoutineAnalytics.streak(runs, now: now), 3)
    }

    func testCompletionRateOverThirtyDays() {
        let runs = (0..<15).map { run(daysAgo: $0 * 2) }
        XCTAssertEqual(RoutineAnalytics.completionRate(runs, now: now), 15.0 / 30.0, accuracy: 0.001)
        XCTAssertEqual(RoutineAnalytics.completionRate([], now: now), 0)
    }

    func testAverageDeviationPerStep() {
        let a = UUID(), b = UUID()
        let runs = [
            run(daysAgo: 0, steps: [RoutineStepResult(stepID: a, duration: 360, planned: 300, skipped: false), RoutineStepResult(stepID: b, duration: 0, planned: 60, skipped: true)]),
            run(daysAgo: 1, steps: [RoutineStepResult(stepID: a, duration: 240, planned: 300, skipped: false), RoutineStepResult(stepID: b, duration: 30, planned: 60, skipped: false)]),
        ]
        let deviation = RoutineAnalytics.averageDeviation(runs)
        XCTAssertEqual(deviation[a], 0)
        XCTAssertEqual(deviation[b], -30, "Les étapes passées ne comptent pas")
        XCTAssertEqual(runs[0].doneCount, 1)
        XCTAssertEqual(runs[0].skippedCount, 1)
    }
}
