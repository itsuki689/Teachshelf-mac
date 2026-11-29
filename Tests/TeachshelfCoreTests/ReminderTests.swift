import Foundation
import Testing
@testable import TeachshelfCore

@Suite struct ReminderTests {
    private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    @Test func legacyLibraryGetsStableDefaultsAndExplicitEmptyRulesStayEmpty() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(LibraryState())) as! [String: Any]
        json.removeValue(forKey: "reminders")
        let data = try JSONSerialization.data(withJSONObject: json)
        let first = try LibraryRepository.decode(data), second = try LibraryRepository.decode(data)
        #expect(first.reminders == second.reminders)
        #expect(first.reminders.enabled)
        #expect(first.reminders.rules.map(\.minutesBefore) == [30, 0])
        var empty = first; empty.reminders = ReminderSettings(rules: [])
        #expect(try LibraryRepository.decode(JSONEncoder().encode(empty)).reminders.rules.isEmpty)
    }

    @Test func remindersCrossMidnightIgnoreCalendarVisibilityAndSkipInactivePlans() {
        let now = date("2026-11-29T23:00:00+08:00"), start = date("2026-11-30T00:10:00+08:00")
        let active = StudyTask(title: "跨日计划", startsAt: start, isAllDay: false, showOnCalendar: false)
        var done = active; done.id = UUID(); done.completedAt = now
        var cancelled = active; cancelled.id = UUID(); cancelled.cancelledAt = now
        var archived = done; archived.id = UUID(); archived.archivedAt = now
        var untimed = active; untimed.id = UUID(); untimed.hasExecutionTime = false; untimed.deadline = start
        var state = LibraryState(); state.tasks = [active, done, cancelled, archived, untimed]
        let items = ReminderPlanner.upcoming(in: state, now: now)
        #expect(items.map(\.fireAt) == [start.addingTimeInterval(-1800), start])
        #expect(items.allSatisfy { $0.title == active.title })
        #expect(ReminderPlanner.upcoming(in: state, now: start).isEmpty)
    }

    @Test func movedAndCancelledOccurrencesFollowTheEffectiveStartOnlyOnce() {
        let now = date("2026-11-29T08:00:00+08:00"), start = date("2026-11-29T10:00:00+08:00")
        let moved = date("2026-11-30T12:00:00+08:00")
        var plan = StudyTask(title: "重复计划", startsAt: start, isAllDay: false,
            repeatRule: PlanRepeatRule(frequency: .daily, until: date("2026-12-01T23:59:00+08:00")))
        plan.exceptions = [PlanException(originalDate: start, startsAt: moved),
            PlanException(originalDate: start.addingTimeInterval(86400), cancelledAt: now),
            PlanException(originalDate: start.addingTimeInterval(172800), completedAt: now)]
        var state = LibraryState(); state.tasks = [plan]
        let items = ReminderPlanner.upcoming(in: state, now: now)
        #expect(items.map(\.fireAt) == [moved.addingTimeInterval(-1800), moved])
        #expect(Set(items.map(\.id)).count == 2)
    }

    @Test func timetablesUseSectionTimesAndRespectCancellationAndRescheduling() {
        let monday = date("2026-11-30T00:00:00+08:00"), now = monday.addingTimeInterval(3600)
        let meeting = TimetableMeeting(title: "课程", weeks: [1], weekday: 1, startSection: 1, sectionCount: 1)
        var term = TimetableTerm(name: "学期", weekOneMonday: monday, weekCount: 2,
            sectionTimes: [TimetableSectionTime(section: 1, startMinute: 480, endMinute: 530)], meetings: [meeting])
        var state = LibraryState(); state.timetableTerms = [term]
        #expect(ReminderPlanner.upcoming(in: state, now: now).map(\.fireAt) == [monday.addingTimeInterval(450 * 60), monday.addingTimeInterval(480 * 60)])
        term.reschedules = [TimetableReschedule(meetingID: meeting.id, originalDate: monday, date: monday.addingTimeInterval(86400), meeting: meeting)]
        state.timetableTerms = [term]
        #expect(ReminderPlanner.upcoming(in: state, now: now).first?.fireAt == monday.addingTimeInterval(86400 + 450 * 60))
        term.cancellations = [TimetableCancellation(meetingID: meeting.id, date: monday, title: meeting.title)]
        state.timetableTerms = [term]
        #expect(ReminderPlanner.upcoming(in: state, now: now).isEmpty)
    }

    @Test func explicitSchedulesCatchUpWithoutReplayingAndAreBoundedAndOrdered() {
        let now = date("2026-11-29T12:00:00+08:00")
        var rule = ReminderRule(name: "喝水", kind: .date)
        rule.fireAt = now.addingTimeInterval(-10000); rule.repeatMinutes = 1
        var state = LibraryState(); state.reminders = ReminderSettings(rules: [rule])
        let items = ReminderPlanner.upcoming(in: state, now: now)
        #expect(items.count == 60)
        #expect(items.first!.fireAt > now)
        #expect(items.first!.fireAt.timeIntervalSince(now) <= 60)
        #expect(items.map(\.fireAt) == items.map(\.fireAt).sorted())
        state.reminders.enabled = false
        #expect(ReminderPlanner.upcoming(in: state, now: now).isEmpty)
    }

    @Test func offsetsCanRunAfterStartAndFilterOnePlan() {
        let now = date("2026-11-29T12:00:00+08:00")
        let plan = StudyTask(title: "已开始", startsAt: now.addingTimeInterval(-300), isAllDay: false)
        var rule = ReminderRule(name: "开始后检查"); rule.minutesBefore = -10; rule.planID = plan.id
        var state = LibraryState(); state.tasks = [plan, StudyTask(title: "其他", startsAt: now)]
        state.reminders = ReminderSettings(rules: [rule])
        #expect(ReminderPlanner.upcoming(in: state, now: now).map(\.fireAt) == [now.addingTimeInterval(300)])
    }

    @Test func persistedRulesRoundTripAndInvalidEditsAreAtomic() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Reminders-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = try LibraryRepository(root: root)
        var rule = ReminderRule(name: "条件", kind: .python); rule.pythonSource = "print('{\"trigger\":false}')"
        try repo.saveReminder(rule)
        let before = repo.state
        rule.checkIntervalSeconds = 1
        #expect(throws: (any Error).self) { try repo.saveReminder(rule) }
        #expect(repo.state == before)
        #expect(try LibraryRepository.decode(Data(contentsOf: root.appendingPathComponent("library.json"))).reminders == before.reminders)
        try repo.deleteReminder(id: rule.id)
        #expect(repo.state.reminders.rules.count == 2)
    }

    @Test func pythonOutputIsStrictAndHistorySurvivesRestart() throws {
        #expect(throws: (any Error).self) { try ReminderPythonResult.parse(Data("{\"trigger\":1}".utf8)) }
        #expect(throws: (any Error).self) { try ReminderPythonResult.parse(Data("{\"trigger\":true,\"title\":10}".utf8)) }
        let yes = try ReminderPythonResult.parse(Data("{\"trigger\":true,\"key\":\"event-1\"}".utf8))
        let no = try ReminderPythonResult.parse(Data("{\"trigger\":false}".utf8)), now = Date()
        var history = ReminderPythonHistory()
        #expect(history.shouldSend(yes, now: now, cooldown: 60))
        history.record(yes, sent: true, at: now)
        history = try JSONDecoder().decode(ReminderPythonHistory.self, from: JSONEncoder().encode(history))
        #expect(!history.shouldSend(yes, now: now.addingTimeInterval(100), cooldown: 60))
        var next = yes; next.key = "event-2"
        #expect(!history.shouldSend(next, now: now.addingTimeInterval(30), cooldown: 60))
        #expect(history.shouldSend(next, now: now.addingTimeInterval(60), cooldown: 60))
        next.key = nil
        #expect(!history.shouldSend(next, now: now.addingTimeInterval(60), cooldown: 0))
        history.record(no, sent: false, at: now)
        #expect(history.shouldSend(next, now: now.addingTimeInterval(60), cooldown: 0))
    }

    @Test func realPythonReadsContextAndHandlesFailureTimeoutAndCancellation() async throws {
        var rule = ReminderRule(name: "脚本", kind: .python)
        rule.pythonSource = "import json, sys\nc = json.load(sys.stdin)\nprint(json.dumps({'trigger': c['timezone'] == 'Asia/Shanghai', 'title': '测试'}))"
        let input = try ReminderPython.context(state: LibraryState(), now: Date(), lastSent: nil)
        let result = try await ReminderPython.evaluate(rule: rule, input: input)
        #expect(result.trigger && result.title == "测试")
        var state = LibraryState()
        state.tasks = [StudyTask(title: "示例计划", startsAt: Date().addingTimeInterval(300), isAllDay: false)]
        rule.pythonSource = ReminderRule.examplePython
        let sample = try await ReminderPython.evaluate(rule: rule, input: ReminderPython.context(state: state, now: Date(), lastSent: nil))
        #expect(sample.trigger && sample.title == "示例计划")
        rule.pythonSource = "print('x' * 1100000)"
        await #expect(throws: (any Error).self) { try await ReminderPython.evaluate(rule: rule, input: input) }
        rule.pythonSource = "raise RuntimeError('测试错误')"
        await #expect(throws: (any Error).self) { try await ReminderPython.evaluate(rule: rule, input: input) }
        rule.pythonSource = "import time\ntime.sleep(30)"
        let began = Date()
        await #expect(throws: (any Error).self) { try await ReminderPython.evaluate(rule: rule, input: input, timeout: 0.2) }
        #expect(Date().timeIntervalSince(began) < 3)
        let task = Task { try await ReminderPython.evaluate(rule: rule, input: input) }
        try await Task.sleep(for: .milliseconds(100)); task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}
