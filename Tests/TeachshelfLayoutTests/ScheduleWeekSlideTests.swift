import AppKit
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ScheduleWeekSlideTests {
    @Test func fasterSwipesShortenTheSlideAndMissingSpeedKeepsTheButtonTiming() throws {
        let selection = ScheduleSelection(), slide = ScheduleWeekSlide()
        func duration(_ speed: Double?) throws -> TimeInterval {
            slide.shift(1, selection: selection, state: LibraryState(), reduceMotion: false, swipeSpeed: speed)
            return try #require(slide.outgoing?.duration)
        }
        let button = try duration(nil), fast = try duration(1800), slow = try duration(150)
        #expect(fast < button && button < slow)
        #expect(try duration(1) <= 0.42)
        #expect(try duration(100_000) >= 0.14)
        for missing in [0, -100, Double.nan, .infinity] { #expect(try duration(missing) == button) }
    }

    @Test func bothDirectionsKeepAnIndependentOutgoingWeekAndIgnoreStaleCompletion() throws {
        let selection = ScheduleSelection(), slide = ScheduleWeekSlide(), state = LibraryState()
        selection.courseID = UUID(); selection.showsCourses = false; selection.planFilter = .pending
        let original = selection.selectedDate
        slide.shift(1, selection: selection, state: state, reduceMotion: false)
        let first = try #require(slide.outgoing)
        #expect(first.direction == 1 && first.selection.selectedDate == original)
        #expect(selection.selectedDate == original.addingTimeInterval(7 * 86400))
        #expect(first.selection.courseID == selection.courseID && !first.selection.showsCourses && first.selection.planFilter == .pending)
        slide.reconcile(selection); #expect(slide.outgoing?.id == first.id)
        slide.shift(-1, selection: selection, state: state, reduceMotion: false)
        let second = try #require(slide.outgoing)
        #expect(second.direction == -1 && second.selection.selectedDate == original.addingTimeInterval(7 * 86400))
        #expect(first.selection.selectedDate == original && selection.selectedDate == original)
        slide.finish(first.id); #expect(slide.outgoing?.id == second.id)
        slide.finish(second.id); #expect(slide.outgoing == nil)
    }

    @Test func disabledReducedMotionAndUndatedBoundariesDoNotAnimateButStillNavigate() {
        let selection = ScheduleSelection(), slide = ScheduleWeekSlide()
        var state = LibraryState(); let original = selection.selectedDate
        state.animateWeekNavigation = false
        slide.shift(1, selection: selection, state: state, reduceMotion: false, swipeSpeed: 2000)
        #expect(slide.outgoing == nil && selection.selectedDate > original)
        state.animateWeekNavigation = true
        slide.shift(-1, selection: selection, state: state, reduceMotion: true, swipeSpeed: 150)
        #expect(slide.outgoing == nil && selection.selectedDate == original)
        let term = TimetableTerm(name: "未定日期", weekCount: 2)
        state.timetableTerms = [term]; selection.setTerm(term.id, in: state)
        slide.shift(-1, selection: selection, state: state, reduceMotion: false)
        #expect(slide.outgoing == nil && selection.floatingWeek == 1)
        slide.shift(1, selection: selection, state: state, reduceMotion: false)
        #expect(slide.outgoing?.selection.floatingWeek == 1 && selection.floatingWeek == 2)
        slide.shift(1, selection: selection, state: state, reduceMotion: false)
        #expect(slide.outgoing == nil && selection.floatingWeek == 2 && selection.selectedDate == original)
    }

    @Test func changingDateDuringAnimationClearsTheOutgoingPage() {
        let selection = ScheduleSelection(), slide = ScheduleWeekSlide()
        slide.shift(1, selection: selection, state: LibraryState(), reduceMotion: false)
        selection.setDate(selection.selectedDate.addingTimeInterval(86400))
        slide.reconcile(selection)
        #expect(slide.outgoing == nil && slide.progress == 0)
    }

    @Test func actualWeekCanvasAnimatesThenRemovesTheOldPageWithoutWritingLibrary() async throws {
        _ = NSApplication.shared
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("week-slide-\(UUID())")
        defer { try? FileManager.default.removeItem(at: path) }
        let repository = try LibraryRepository(root: path)
        let monday = try #require(TimetableTerm.academicCalendar.date(from: DateComponents(year: 2026, month: 11, day: 2)))
        try repository.saveTimetableTerm(TimetableTerm(name: "动画验证", weekOneMonday: monday, weekCount: 4,
            meetings: [TimetableMeeting(title: "第一周", weeks: [1], weekday: 2, startSection: 1, sectionCount: 2),
                       TimetableMeeting(title: "第二周", weeks: [2], weekday: 4, startSection: 4, sectionCount: 2)]))
        let store = AppStore(repository: repository, remembersLocation: false)
        let selection = ScheduleSelection(selectedDate: monday), slide = ScheduleWeekSlide()
        selection.reconcile(store.state)
        let before = try Data(contentsOf: path.appendingPathComponent("library.json"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 752, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: ScheduleWeekView(selection: selection, adjusting: .constant(false),
            onMeeting: { _ in }, onPlan: { _ in }, onCreate: { _, _ in }, slide: slide)
            .environmentObject(store).environment(\.scenePhase, .active))
        window.contentView = host; window.orderFront(nil)
        try await Task.sleep(for: .milliseconds(150))
        for (offset, speed) in [(1, 150.0), (-1, 2000.0)] {
            slide.shift(offset, selection: selection, state: store.state, reduceMotion: false, swipeSpeed: speed)
            try await Task.sleep(for: .milliseconds(80))
            #expect(slide.outgoing != nil, "The outgoing week must remain during the slide")
            if let output = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"],
               let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output).appendingPathComponent("week-slide-\(offset).png"))
            }
            try await Task.sleep(for: .milliseconds(500))
            #expect(slide.outgoing == nil)
        }
        #expect(selection.selectedDate == monday)
        #expect(try Data(contentsOf: path.appendingPathComponent("library.json")) == before)
    }
}
