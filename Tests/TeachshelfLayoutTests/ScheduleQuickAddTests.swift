import AppKit
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ScheduleQuickAddTests {
    private let calendar = TimetableTerm.academicCalendar
    private func date(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    @Test func clickedCellsUseTheirConfiguredPeriodAndCorrectDay() throws {
        let timeline = ScheduleWeekTimeline(height: 700, sectionCount: 11,
            times: [.init(section: 1, startMinute: 485, endMinute: 535)])
        let metrics = ScheduleWeekMetrics(viewport: CGSize(width: 1000, height: 760), sectionCount: 11)
        let days = (2...8).map { date($0) }
        for day in 0..<7 {
            for minute in [485.0, 510, 534.9] {
                let point = CGPoint(x: metrics.labelWidth + (CGFloat(day) + 0.5) * metrics.columnWidth, y: timeline.y(for: minute))
                let interval = try #require(ScheduleQuickAdd.interval(at: point, days: days, metrics: metrics, timeline: timeline, isUndated: false))
                #expect(interval.start == date(day + 2, 8, 5) && interval.end == date(day + 2, 8, 55))
            }
        }
        // The collapsed break belongs to the following cell, not the prior one.
        let range = try #require(timeline.quickAddRange(at: timeline.y(for: 540)))
        #expect(range.start == 540 && range.end == 590)
        for point in [CGPoint(x: metrics.labelWidth - 1, y: 200), CGPoint(x: metrics.labelWidth + metrics.columnWidth * 7, y: 200),
                      CGPoint(x: 400, y: -1), CGPoint(x: 400, y: 700), CGPoint(x: CGFloat.nan, y: 200)] {
            #expect(ScheduleQuickAdd.interval(at: point, days: days, metrics: metrics, timeline: timeline, isUndated: false) == nil)
        }
        #expect(ScheduleQuickAdd.interval(at: CGPoint(x: 400, y: 200), days: days, metrics: metrics, timeline: timeline, isUndated: true) == nil)
    }

    @Test func untaughtHoursUseOneHourAndKeepTheMidnightEndExclusive() throws {
        let timeline = ScheduleWeekTimeline(height: 700, sectionCount: 11, times: UndergraduateTimetableDefaults.sectionTimes)
        for minute in [360, 750, 1320, 1410] {
            let range = try #require(timeline.quickAddRange(at: timeline.y(for: Double(minute))))
            #expect(range.start == minute && range.end == min(1440, minute + 60))
        }
        let metrics = ScheduleWeekMetrics(viewport: CGSize(width: 1000, height: 760), sectionCount: 11)
        let interval = try #require(ScheduleQuickAdd.interval(at: CGPoint(x: metrics.labelWidth + 10, y: timeline.y(for: 1410)),
            days: (2...8).map { date($0) }, metrics: metrics, timeline: timeline, isUndated: false))
        #expect(interval.start == date(2, 23, 30) && interval.end == date(3))
    }

    @Test func onlyConfirmedValidDraftsPersistTheirTimeLocationAndColorAndCanBeUndone() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("quick-add-\(UUID())")
        defer { try? FileManager.default.removeItem(at: path) }
        let repository = try LibraryRepository(root: path)
        let course = Course(name: "选中的课程")
        try repository.saveCourse(course)
        let store = AppStore(repository: repository, remembersLocation: false)
        let before = try Data(contentsOf: path.appendingPathComponent("library.json"))
        var draft = ScheduleQuickPlanDraft(interval: DateInterval(start: date(2, 8), end: date(2, 8, 50)),
            courseID: course.id, colorHex: "#A25789")
        draft.title = " \n "
        #expect(!draft.save(in: store))
        draft.title = "  自习  "; draft.location = " 图书馆 "
        draft.colorHex = "invalid"; #expect(!draft.save(in: store))
        #expect(try Data(contentsOf: path.appendingPathComponent("library.json")) == before)
        draft.colorHex = "#A25789"
        #expect(draft.save(in: store))
        let saved = try #require(repository.state.tasks.first)
        #expect(saved.id == draft.id && saved.title == "自习" && saved.location == "图书馆")
        #expect(saved.startsAt == date(2, 8) && saved.endsAt == date(2, 8, 50))
        #expect(!saved.isAllDay && saved.hasExecutionTime && !saved.completionRequired && saved.origin == .activity)
        #expect(saved.colorHex == "#A25789" && saved.courseID == course.id && saved.courseNameSnapshot == course.name)
        let persisted = try JSONDecoder().decode(LibraryState.self, from: Data(contentsOf: path.appendingPathComponent("library.json")))
        #expect(persisted.tasks == [saved])
        #expect(store.canUndoPlanChange)
        store.undoPlanChange()
        #expect(repository.state.tasks.isEmpty && repository.state.courses == [course])
    }
}
