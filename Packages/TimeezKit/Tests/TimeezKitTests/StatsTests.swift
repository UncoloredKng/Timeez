import XCTest
@testable import TimeezKit

final class StatsTests: XCTestCase {
    var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Paris")!
        c.firstWeekday = 2
        return c
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    private func focus(_ day: Int, _ hour: Int, _ minutes: Double, from minute: Int = 0, tag: SessionTag? = .work) -> StatSegment {
        let start = date(day, hour, minute)
        return StatSegment(phase: .focus, start: start, end: start.addingTimeInterval(minutes * 60), duration: minutes * 60, tag: tag)
    }

    private func pause(_ day: Int, _ hour: Int, _ minutes: Double, skipped: Bool = false) -> StatSegment {
        let start = date(day, hour)
        return StatSegment(phase: .shortBreak, start: start, end: start.addingTimeInterval(minutes * 60), duration: minutes * 60, skipped: skipped)
    }

    func testDaySummaryTotalsAndRatio() {
        let segments = [focus(25, 9, 50), pause(25, 10, 10), focus(25, 14, 25, tag: .study), pause(25, 15, 0, skipped: true), focus(24, 9, 60)]
        let day = StatsPeriod.day.interval(containing: date(25, 12), calendar: calendar)
        let s = StatsEngine.summarize(segments, in: day, calendar: calendar)
        XCTAssertEqual(s.focus, 75 * 60)
        XCTAssertEqual(s.breaks, 10 * 60)
        XCTAssertEqual(s.skippedBreaks, 1)
        XCTAssertEqual(s.breakRatio, 10.0 / 75.0, accuracy: 0.0001)
        XCTAssertEqual(s.focusByTag[.work], 50 * 60)
        XCTAssertEqual(s.focusByTag[.study], 25 * 60)
        XCTAssertEqual(s.focusByHour[9], 50 * 60)
        XCTAssertEqual(s.focusByHour[14], 25 * 60)
    }

    func testSegmentsAreSplitAcrossHoursAndPeriodEdges() {
        // 9 h 40 → 10 h 20 : 20 min sur 9 h, 20 min sur 10 h.
        let s = StatsEngine.summarize([focus(25, 9, 40, from: 40)], in: StatsPeriod.day.interval(containing: date(25, 12), calendar: calendar), calendar: calendar)
        XCTAssertEqual(s.focusByHour[9], 20 * 60)
        XCTAssertEqual(s.focusByHour[10], 20 * 60)
        // 23 h 30 → 0 h 30 : seule la moitié compte pour le 25.
        let night = focus(25, 23, 60, from: 30)
        let d25 = StatsEngine.summarize([night], in: StatsPeriod.day.interval(containing: date(25, 12), calendar: calendar), calendar: calendar)
        let d26 = StatsEngine.summarize([night], in: StatsPeriod.day.interval(containing: date(26, 12), calendar: calendar), calendar: calendar)
        XCTAssertEqual(d25.focus, 30 * 60)
        XCTAssertEqual(d26.focus, 30 * 60)
    }

    func testFrozenTimeIsSpreadProRata() {
        // 1 h d'horloge mais 30 min de focus réel (pause du timer au milieu).
        let start = date(25, 9)
        let segment = StatSegment(phase: .focus, start: start, end: start.addingTimeInterval(3600), duration: 1800)
        let s = StatsEngine.summarize([segment], in: StatsPeriod.day.interval(containing: start, calendar: calendar), calendar: calendar)
        XCTAssertEqual(s.focus, 1800, accuracy: 0.001)
    }

    func testWeekAndMonthAggregateByDay() {
        let segments = [focus(23, 9, 240), focus(24, 9, 120), focus(25, 9, 300), focus(2, 9, 60)]
        let week = StatsPeriod.week.interval(containing: date(25, 12), calendar: calendar)
        let w = StatsEngine.summarize(segments, in: week, calendar: calendar)
        XCTAssertEqual(w.focus, (240 + 120 + 300) * 60)
        XCTAssertEqual(w.focusByDay.count, 3)
        XCTAssertEqual(w.daysReachingGoal(240 * 60), 2)
        let month = StatsPeriod.month.interval(containing: date(25, 12), calendar: calendar)
        XCTAssertEqual(StatsEngine.summarize(segments, in: month, calendar: calendar).focus, (240 + 120 + 300 + 60) * 60)
        XCTAssertEqual(StatsPeriod.week.shifted(date(25, 12), by: -1, calendar: calendar), date(18, 12))
    }

    func testRoutineStepsAreNotCountedAsFocus() {
        let start = date(25, 7)
        let step = StatSegment(phase: .step, start: start, end: start.addingTimeInterval(300), duration: 300)
        XCTAssertEqual(StatsEngine.summarize([step], in: StatsPeriod.day.interval(containing: start, calendar: calendar), calendar: calendar).focus, 0)
    }

    func testDailyGoalStatus() {
        XCTAssertEqual(DailyGoalStatus.evaluate(focus: 2 * 3600, goalMinutes: 240, capMinutes: 360), .inProgress(0.5))
        XCTAssertEqual(DailyGoalStatus.evaluate(focus: 4 * 3600, goalMinutes: 240, capMinutes: 360), .goalReached)
        XCTAssertEqual(DailyGoalStatus.evaluate(focus: 6 * 3600, goalMinutes: 240, capMinutes: 360), .overCap)
        XCTAssertEqual(DailyGoalStatus.evaluate(focus: 9 * 3600, goalMinutes: 240, capMinutes: nil), .goalReached)
        XCTAssertNil(DailyGoalStatus.inProgress(0.2).message)
        XCTAssertNotNil(DailyGoalStatus.overCap.message)
    }

    func testPreferencesGoalAndCapRoundTrip() throws {
        let prefs = Preferences(dailyGoalMinutes: 300, dailyCapMinutes: nil, breakReminderEnabled: false)
        let decoded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        XCTAssertEqual(decoded, prefs)
        XCTAssertEqual(Preferences().dailyGoalMinutes, 240)
        XCTAssertEqual(Preferences().dailyCapMinutes, 360)
    }
}
