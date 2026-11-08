import AppKit
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ScheduleWeekSlideTests {
    @Test func draggingFollowsTheFingerAndReversesWithoutChangingTheSelectedWeek() throws {
        let selection = ScheduleSelection(), slide = ScheduleWeekSlide(), id = UUID()
        let original = selection.selectedDate
        selection.courseID = UUID(); selection.planFilter = .pending; selection.selectedEventID = "selected-plan"
        func send(_ phase: WeekSwipeGesture.Phase, _ translation: CGFloat) {
            slide.receive(WeekSwipeGesture(id: id, phase: phase, translation: translation, velocity: 0),
                          width: 800, selection: selection, state: LibraryState(), reduceMotion: false)
        }
        send(.began, 40); #expect(abs(slide.translation - 56) < 0.01)
        send(.changed, 180); #expect(abs(slide.translation - 252) < 0.01)
        send(.changed, -300); #expect(abs(slide.translation + 420) < 0.01)
        let drag = try #require(slide.drag)
        #expect(selection.selectedDate == original && selection.selectedEventID == "selected-plan")
        let before = try #require(drag.before?.selectedDate), after = try #require(drag.after?.selectedDate)
        #expect(before < original && after > original)
        #expect(drag.origin.courseID == selection.courseID && drag.origin.planFilter == .pending)
        send(.ended, -300)
        #expect(selection.selectedDate == original.addingTimeInterval(7 * 86400))
        #expect(drag.origin.selectedDate == original && selection.selectedEventID == nil)
    }

    @Test func releaseUsesDistanceAndSignedVelocityAndCanReturnHome() {
        let cases: [(CGFloat, Double, Int)] = [(-80, -100, 0), (-80, -1600, 1), (280, 0, -1),
            (-280, 1700, 0), (10, 3000, 0), (-2000, -3000, 1), (-150, .nan, 0),
            (-180, 0, 1), (180, 0, -1), (-120, 0, 0), (-80, -500, 1), (80, 500, -1)]
        for (distance, velocity, offset) in cases {
            let selection = ScheduleSelection(), slide = ScheduleWeekSlide(), id = UUID()
            let original = selection.selectedDate
            for phase in [WeekSwipeGesture.Phase.began, .ended] {
                slide.receive(WeekSwipeGesture(id: id, phase: phase, translation: distance, velocity: velocity),
                              width: 800, selection: selection, state: LibraryState(), reduceMotion: false)
                if phase == .began { #expect(selection.selectedDate == original) }
            }
            #expect(selection.selectedDate == original.addingTimeInterval(Double(offset) * 7 * 86400))
            // Repeated release or momentum cannot advance a second week.
            slide.receive(WeekSwipeGesture(id: id, phase: .ended, translation: distance, velocity: velocity),
                          width: 800, selection: selection, state: LibraryState(), reduceMotion: false)
            #expect(selection.selectedDate == original.addingTimeInterval(Double(offset) * 7 * 86400))
        }
    }

    @Test func dragCancellationStaleCallbacksAndExternalNavigationCannotCommitAWeek() {
        let selection = ScheduleSelection(), slide = ScheduleWeekSlide(), first = UUID(), second = UUID()
        let original = selection.selectedDate
        func send(_ id: UUID, _ phase: WeekSwipeGesture.Phase) {
            slide.receive(WeekSwipeGesture(id: id, phase: phase, translation: -300, velocity: -2000),
                          width: 800, selection: selection, state: LibraryState(), reduceMotion: false)
        }
        send(first, .began); send(first, .cancelled)
        #expect(selection.selectedDate == original)
        send(second, .began); slide.finish(first); send(first, .ended)
        #expect(slide.drag?.id == second && abs(slide.translation + 420) < 0.01 && selection.selectedDate == original)
        selection.setDate(original.addingTimeInterval(86400)); slide.reconcile(selection)
        #expect(slide.drag == nil && slide.translation == 0)
        send(second, .ended)
        #expect(selection.selectedDate == original.addingTimeInterval(86400))
    }

    @Test func disabledMotionStillWaitsForReleaseAndUndatedEdgesResistThenReturn() {
        for reduced in [false, true] {
            let selection = ScheduleSelection(), slide = ScheduleWeekSlide(), id = UUID()
            let original = selection.selectedDate
            var state = LibraryState(); state.animateWeekNavigation = reduced
            slide.receive(WeekSwipeGesture(id: id, phase: .began, translation: -300, velocity: 0),
                          width: 800, selection: selection, state: state, reduceMotion: reduced)
            #expect(slide.translation == 0 && selection.selectedDate == original)
            slide.receive(WeekSwipeGesture(id: id, phase: .ended, translation: -300, velocity: 0),
                          width: 800, selection: selection, state: state, reduceMotion: reduced)
            #expect(slide.drag == nil && selection.selectedDate == original.addingTimeInterval(7 * 86400))
        }
        let selection = ScheduleSelection(), slide = ScheduleWeekSlide()
        let term = TimetableTerm(name: "Undated", weekCount: 2)
        var state = LibraryState(); state.timetableTerms = [term]; selection.setTerm(term.id, in: state)
        for (distance, week) in [(CGFloat(300), 1), (-300, 2), (-300, 2)] {
            let id = UUID()
            slide.receive(WeekSwipeGesture(id: id, phase: .began, translation: distance, velocity: 0),
                          width: 800, selection: selection, state: state, reduceMotion: false)
            if selection.floatingWeek == week { #expect(abs(slide.translation) < 60) }
            slide.receive(WeekSwipeGesture(id: id, phase: .ended, translation: distance, velocity: 0),
                          width: 800, selection: selection, state: state, reduceMotion: false)
            #expect(selection.floatingWeek == week)
            slide.finish()
        }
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
        slide.shift(1, selection: selection, state: state, reduceMotion: false)
        #expect(slide.outgoing == nil && selection.selectedDate > original)
        state.animateWeekNavigation = true
        slide.shift(-1, selection: selection, state: state, reduceMotion: true)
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
        #expect(slide.outgoing == nil && slide.translation == 0)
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
            .background(Color(nsColor: .windowBackgroundColor))
            .environmentObject(store).environment(\.scenePhase, .active))
        window.contentView = host; window.orderFront(nil)
        for _ in 0..<100 {
            if slide.surface?.isPrepared == true { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(slide.surface?.isPrepared == true)
        for offset in [1, -1] {
            slide.shift(offset, selection: selection, state: store.state, reduceMotion: false)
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
        func capture(_ name: String) throws {
            if let output = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"],
               let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: bitmap)
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output).appendingPathComponent(name + ".png"))
            }
        }
        // Hold a partial drag: its position must remain under the finger, with
        // no automatic page transition until the native contact ends.
        let partial = UUID()
        slide.receive(WeekSwipeGesture(id: partial, phase: .began, translation: -120, velocity: -100),
                      width: 752, selection: selection, state: store.state, reduceMotion: false)
        try await Task.sleep(for: .milliseconds(150))
        #expect(selection.selectedDate == monday && abs(slide.translation + 168) < 0.01 && slide.drag?.settling == false)
        try capture("finger-following")
        slide.receive(WeekSwipeGesture(id: partial, phase: .ended, translation: -120, velocity: 0),
                      width: 752, selection: selection, state: store.state, reduceMotion: false)
        try await Task.sleep(for: .milliseconds(40))
        #expect(slide.drag?.settling == true, "Returning home must animate from the released position")
        try capture("returning-home")
        try await Task.sleep(for: .milliseconds(450))
        #expect(slide.drag == nil && slide.translation == 0 && selection.selectedDate == monday)
        try capture("returned-home")
        for (distance, velocity) in [(CGFloat(-280), 0.0), (60, 1500)] {
            let id = UUID(), original = selection.selectedDate
            slide.receive(WeekSwipeGesture(id: id, phase: .began, translation: distance, velocity: velocity),
                          width: 752, selection: selection, state: store.state, reduceMotion: false)
            try await Task.sleep(for: .milliseconds(100))
            #expect(selection.selectedDate == original)
            slide.receive(WeekSwipeGesture(id: id, phase: .ended, translation: distance, velocity: velocity),
                          width: 752, selection: selection, state: store.state, reduceMotion: false)
            try await Task.sleep(for: .milliseconds(40))
            #expect(slide.drag?.settling == true, "The neighboring week must settle from the finger position")
            try await Task.sleep(for: .milliseconds(450))
            #expect(slide.drag == nil && slide.translation == 0 && selection.selectedDate != original)
        }
        #expect(selection.selectedDate == monday)
        #expect(try Data(contentsOf: path.appendingPathComponent("library.json")) == before)
    }
}
