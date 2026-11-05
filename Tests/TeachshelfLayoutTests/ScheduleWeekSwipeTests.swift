import AppKit
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor struct ScheduleWeekSwipeTests {
    @Test func leftAndRightAdvanceOneWeekWithEitherNaturalScrollSetting() {
        for inverted in [true, false] {
            var tracker = WeekSwipeTracker()
            let sign: CGFloat = inverted ? 1 : -1
            #expect(tracker.read(x: -20 * sign, y: 1, phase: .began, momentum: [], precise: true, inverted: inverted).weekOffset == nil)
            #expect(tracker.read(x: -45 * sign, y: 1, phase: .changed, momentum: [], precise: true, inverted: inverted).weekOffset == 1)
            #expect(tracker.read(x: -400 * sign, y: 0, phase: .changed, momentum: [], precise: true, inverted: inverted).weekOffset == nil)
            #expect(tracker.read(x: 0, y: 0, phase: .ended, momentum: [], precise: true, inverted: inverted).consumesEvent)
            for phase in [NSEvent.Phase.began, .changed, .ended] {
                let result = tracker.read(x: -100 * sign, y: 0, phase: [], momentum: phase, precise: true, inverted: inverted)
                #expect(result.weekOffset == nil && result.consumesEvent)
            }
            #expect(tracker.read(x: 65 * sign, y: 0, phase: .began, momentum: [], precise: true, inverted: inverted).weekOffset == -1)
        }
    }

    @Test func verticalSmallCancelledAndUnphasedMouseScrollsDoNotNavigate() {
        var tracker = WeekSwipeTracker()
        func read(_ x: CGFloat, _ y: CGFloat, _ phase: NSEvent.Phase, precise: Bool = true) -> WeekSwipeTracker.Result {
            tracker.read(x: x, y: y, phase: phase, momentum: [], precise: precise, inverted: true)
        }
        #expect(!read(3, 20, .began).consumesEvent)
        #expect(!read(-120, 0, .changed).consumesEvent) // Direction remains vertical for this gesture.
        #expect(read(0, 0, .ended).weekOffset == nil)
        #expect(read(-20, 1, .began).weekOffset == nil)
        #expect(read(0, 0, .ended).weekOffset == nil)
        #expect(read(-20, 1, .began).weekOffset == nil)
        #expect(read(-100, 0, .cancelled).weekOffset == nil)
        #expect(read(-100, 0, .changed).weekOffset == nil)
        #expect(read(-200, 0, []).weekOffset == nil)
        #expect(read(-200, 0, .began, precise: false).weekOffset == nil)
    }

    @Test func diagonalNoiseWaitsForClearDirectionAndReversingBeforeThresholdDoesNotNavigate() {
        var tracker = WeekSwipeTracker()
        #expect(!tracker.read(x: -15, y: 14, phase: .began, momentum: [], precise: true, inverted: true).consumesEvent)
        #expect(tracker.read(x: -25, y: 0, phase: .changed, momentum: [], precise: true, inverted: true).weekOffset == nil)
        #expect(tracker.read(x: 35, y: 0, phase: .changed, momentum: [], precise: true, inverted: true).weekOffset == nil)
        #expect(tracker.read(x: 0, y: 0, phase: .ended, momentum: [], precise: true, inverted: true).weekOffset == nil)
    }

    @Test func nativeAdapterRestrictsSwipesToCanvasAndLeavesLibraryAndFiltersUntouched() async throws {
        _ = NSApplication.shared
        let window = FocusedTestWindow(contentRect: NSRect(x: 100, y: 100, width: 800, height: 600),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let view = WeekSwipeView(frame: NSRect(x: 0, y: 0, width: 550, height: 600))
        root.addSubview(view); window.contentView = root; window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(100))
        let calendar = TimetableTerm.academicCalendar
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 5)))
        let selection = ScheduleSelection(selectedDate: date)
        let course = Course(name: "保留课程筛选")
        var state = LibraryState(); state.courses = [course]
        selection.courseID = course.id; selection.planFilter = .pending
        let original = state
        view.onShift = { selection.shift($0, in: state) }
        let event = TrackpadEvent()
        event.target = window
        event.point = NSPoint(x: 200, y: 200)
        event.dx = -70
        #expect(view.handle(event) == nil)
        #expect(selection.selectedDate == calendar.date(byAdding: .day, value: 7, to: date))
        event.point = NSPoint(x: 650, y: 200) // Right inspector.
        #expect(view.handle(event) != nil)
        event.point = NSPoint(x: 200, y: 200)
        event.keys = .command
        #expect(view.handle(event) != nil)
        event.keys = []
        window.focusedForTest = false
        #expect(view.handle(event) != nil)
        window.focusedForTest = true
        view.isEnabled = false // A card drag or edit is in progress.
        #expect(view.handle(event) != nil)
        view.isEnabled = true
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        sheet.isReleasedWhenClosed = false
        window.beginSheet(sheet, completionHandler: nil)
        #expect(view.handle(event) != nil)
        window.endSheet(sheet); sheet.close()
        #expect(selection.selectedDate == calendar.date(byAdding: .day, value: 7, to: date))
        #expect(selection.courseID == course.id && selection.planFilter == .pending)
        #expect(state == original)
        #expect(view.hitTest(NSPoint(x: 100, y: 100)) == nil)
        view.removeFromSuperview()
        #expect(view.handle(event) != nil)
    }

    // The Swift Testing process is not the user's active application. Supply
    // focus explicitly rather than stealing it merely to test event routing.
    private final class FocusedTestWindow: NSWindow {
        var focusedForTest = true
        override var isKeyWindow: Bool { focusedForTest }
    }

    private final class TrackpadEvent: NSEvent {
        weak var target: NSWindow?
        var point = NSPoint.zero
        var dx: CGFloat = 0
        var keys: NSEvent.ModifierFlags = []
        override var type: NSEvent.EventType { .scrollWheel }
        override var window: NSWindow? { target }
        override var locationInWindow: NSPoint { point }
        override var scrollingDeltaX: CGFloat { dx }
        override var scrollingDeltaY: CGFloat { 0 }
        override var phase: NSEvent.Phase { .began }
        override var momentumPhase: NSEvent.Phase { [] }
        override var hasPreciseScrollingDeltas: Bool { true }
        override var isDirectionInvertedFromDevice: Bool { true }
        override var modifierFlags: NSEvent.ModifierFlags { keys }
    }
}
