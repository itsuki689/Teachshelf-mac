import AppKit
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor struct ScheduleWeekSwipeTests {
    @Test func sameDistanceProducesFasterSpeedWithShorterEventIntervalsInBothDirections() throws {
        func speed(interval: TimeInterval, direction: CGFloat, inverted: Bool) throws -> Double {
            var tracker = WeekSwipeTracker()
            var result = WeekSwipeTracker.Result()
            for index in 0..<4 {
                result = tracker.read(x: 16 * direction * (inverted ? 1 : -1), y: 0,
                                      phase: index == 0 ? .began : .changed, momentum: [], precise: true,
                                      inverted: inverted, timestamp: 10 + Double(index) * interval)
                #expect(result.horizontal?.translation == 16 * direction * CGFloat(index + 1))
                #expect(result.horizontal?.phase == (index == 0 ? .began : .changed))
            }
            return abs(try #require(result.horizontal?.velocity))
        }
        for direction: CGFloat in [-1, 1] {
            let fast = try speed(interval: 0.01, direction: direction, inverted: true)
            let slow = try speed(interval: 0.08, direction: direction, inverted: true)
            #expect(fast > slow * 4 && slow > 0)
            #expect(try speed(interval: 0.01, direction: direction, inverted: false) == fast)
        }
    }

    @Test func pausesMomentumAndInvalidTimestampsCannotLeakAnEarlierSpeed() throws {
        var tracker = WeekSwipeTracker()
        func read(_ x: CGFloat, _ time: TimeInterval, _ phase: NSEvent.Phase, momentum: NSEvent.Phase = []) -> WeekSwipeTracker.Result {
            tracker.read(x: x, y: 0, phase: phase, momentum: momentum, precise: true, inverted: true, timestamp: time)
        }
        _ = read(-15, 1, .began)
        _ = read(-10, 1.02, .changed)
        // A flick after a pause uses recent movement, not time spent stationary.
        let flick = read(-40, 2, .changed)
        let flickSpeed = try #require(flick.horizontal?.velocity)
        #expect(flick.horizontal?.translation == -65 && flickSpeed < -1500)
        let momentum = read(-200, 2.01, [], momentum: .began)
        #expect(momentum.horizontal?.phase == .ended && momentum.horizontal?.translation == -65)
        #expect(read(-200, 2.02, [], momentum: .changed).horizontal == nil)
        _ = read(20, 3, .began)
        let slow = read(45, 3.15, .changed)
        let slowSpeed = try #require(slow.horizontal?.velocity)
        #expect(slow.horizontal?.translation == 65 && slowSpeed < 500)
        #expect(read(0, 3.5, .ended).horizontal?.velocity == 0) // Holding still removes flick velocity.
        _ = read(20, 4, .began)
        #expect(read(0, 4.01, .cancelled).horizontal?.phase == .cancelled)
        #expect(read(80, 4.02, .changed).horizontal == nil)
        for badTime in [Double.nan, 1, 0.5] {
            _ = read(-20, 1, .began)
            let invalid = read(-45, badTime, .changed)
            #expect(invalid.horizontal?.translation == -65 && invalid.horizontal?.velocity == 0)
        }
    }

    @Test func verticalGesturesChangeOneLevelWithEitherNaturalScrollSetting() {
        for inverted in [true, false] {
            var tracker = WeekSwipeTracker()
            let sign: CGFloat = inverted ? 1 : -1
            func read(_ y: CGFloat, _ phase: NSEvent.Phase, momentum: NSEvent.Phase = []) -> WeekSwipeTracker.Result {
                tracker.read(x: 0, y: y * sign, phase: phase, momentum: momentum, precise: true,
                             inverted: inverted, horizontal: false, up: true, down: true)
            }
            #expect(read(-30, .began).levelOffset == nil)
            #expect(read(-45, .changed).levelOffset == -1)
            #expect(read(-200, .changed).levelOffset == nil)
            #expect(read(0, .ended).consumesEvent)
            #expect(read(-200, [], momentum: .began).levelOffset == nil)
            #expect(read(80, .began).levelOffset == 1)
            #expect(read(100, .cancelled).levelOffset == nil)
            #expect(read(100, .changed).levelOffset == nil)
            #expect(read(-200, []).levelOffset == nil)
        }
        let selection = ScheduleSelection()
        let date = selection.selectedDate
        let state = LibraryState()
        selection.showsCourses = false; selection.planFilter = .pending
        selection.shiftLevel(-1, in: state); #expect(selection.mode == .month)
        selection.shiftLevel(-1, in: state); #expect(selection.mode == .month)
        selection.shiftLevel(1, in: state); #expect(selection.mode == .week)
        selection.shiftLevel(1, in: state); #expect(selection.mode == .agenda)
        selection.shiftLevel(1, in: state); #expect(selection.mode == .agenda)
        selection.shiftLevel(-1, in: state); #expect(selection.mode == .week)
        #expect(selection.selectedDate == date && !selection.showsCourses && selection.planFilter == .pending)
    }

    @Test func dayRequiresANewGestureAtTheBottomAndKeepsDownwardScrolling() {
        _ = NSApplication.shared
        let window = FocusedTestWindow(contentRect: NSRect(x: 100, y: 100, width: 550, height: 600),
                                      styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 550, height: 600))
        let scroll = NSScrollView(frame: root.bounds)
        let document = FlippedDocument(frame: NSRect(x: 0, y: 0, width: 550, height: 1200))
        scroll.documentView = document; root.addSubview(scroll)
        let view = WeekSwipeView(frame: root.bounds); root.addSubview(view); window.contentView = root
        view.handlesHorizontal = false; view.allowsUp = true; view.requiresBottomEdge = true
        var levels: [Int] = []; view.onLevel = { levels.append($0) }
        let event = TrackpadEvent(); event.target = window; event.point = NSPoint(x: 200, y: 200); event.dy = -90
        #expect(view.handle(event) != nil && levels.isEmpty)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 600))
        event.touchPhase = .changed
        #expect(view.handle(event) != nil && levels.isEmpty)
        event.touchPhase = .began
        #expect(view.handle(event) == nil && levels == [-1])
        event.touchPhase = .changed
        #expect(view.handle(event) == nil && levels == [-1])
        event.touchPhase = .began; event.dy = 90
        #expect(view.handle(event) != nil && levels == [-1])
        view.isEnabled = false; event.dy = -90
        #expect(view.handle(event) != nil && levels == [-1])
    }

    private final class FlippedDocument: NSView { override var isFlipped: Bool { true } }
    @Test func horizontalContactReportsMovementAndOneReleaseBeforeIgnoringMomentum() throws {
        for inverted in [true, false] {
            var tracker = WeekSwipeTracker()
            let sign: CGFloat = inverted ? 1 : -1
            #expect(tracker.read(x: -3 * sign, y: 1, phase: .began, momentum: [], precise: true, inverted: inverted).horizontal == nil)
            let began = try #require(tracker.read(x: -17 * sign, y: 1, phase: .changed, momentum: [], precise: true, inverted: inverted).horizontal)
            #expect(began.phase == .began && began.translation == -20)
            let moved = try #require(tracker.read(x: -400 * sign, y: 0, phase: .changed, momentum: [], precise: true, inverted: inverted).horizontal)
            #expect(moved.id == began.id && moved.phase == .changed && moved.translation == -420)
            let released = tracker.read(x: 0, y: 0, phase: .ended, momentum: [], precise: true, inverted: inverted)
            #expect(released.consumesEvent && released.horizontal?.phase == .ended && released.horizontal?.id == began.id)
            #expect(tracker.read(x: 0, y: 0, phase: .ended, momentum: [], precise: true, inverted: inverted).horizontal == nil)
            for phase in [NSEvent.Phase.began, .changed, .ended] {
                let result = tracker.read(x: -100 * sign, y: 0, phase: [], momentum: phase, precise: true, inverted: inverted)
                #expect(result.horizontal == nil && result.consumesEvent)
            }
            let next = tracker.read(x: 65 * sign, y: 0, phase: .began, momentum: [], precise: true, inverted: inverted).horizontal
            #expect(next?.translation == 65 && next?.phase == .began && next?.id != began.id)
        }
    }

    @Test func verticalSmallCancelledAndUnphasedMouseScrollsDoNotNavigate() {
        var tracker = WeekSwipeTracker()
        func read(_ x: CGFloat, _ y: CGFloat, _ phase: NSEvent.Phase, precise: Bool = true) -> WeekSwipeTracker.Result {
            tracker.read(x: x, y: y, phase: phase, momentum: [], precise: precise, inverted: true)
        }
        #expect(!read(3, 20, .began).consumesEvent)
        #expect(!read(-120, 0, .changed).consumesEvent) // Direction remains vertical for this gesture.
        #expect(read(0, 0, .ended).horizontal == nil)
        #expect(read(-3, 1, .began).horizontal == nil)
        #expect(read(0, 0, .ended).horizontal == nil)
        #expect(read(-20, 1, .began).horizontal?.phase == .began)
        #expect(read(-100, 0, .cancelled).horizontal?.phase == .cancelled)
        #expect(read(-100, 0, .changed).horizontal == nil)
        #expect(read(-200, 0, []).horizontal == nil)
        #expect(read(-200, 0, .began, precise: false).horizontal == nil)
    }

    @Test func diagonalNoiseWaitsForClearDirectionAndReversingBeforeThresholdDoesNotNavigate() {
        var tracker = WeekSwipeTracker()
        #expect(!tracker.read(x: -15, y: 14, phase: .began, momentum: [], precise: true, inverted: true).consumesEvent)
        #expect(tracker.read(x: -25, y: 0, phase: .changed, momentum: [], precise: true, inverted: true).horizontal?.phase == .began)
        #expect(tracker.read(x: 35, y: 0, phase: .changed, momentum: [], precise: true, inverted: true).horizontal?.translation == -5)
        #expect(tracker.read(x: 0, y: 0, phase: .ended, momentum: [], precise: true, inverted: true).horizontal?.translation == -5)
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
        let slide = ScheduleWeekSlide()
        var phases: [WeekSwipeGesture.Phase] = []
        view.onSwipe = { swipe, width in
            phases.append(swipe.phase)
            slide.receive(swipe, width: width, selection: selection, state: state, reduceMotion: false)
        }
        let event = TrackpadEvent()
        event.target = window
        event.point = NSPoint(x: 200, y: 200)
        event.dx = -20; event.time = 1
        #expect(view.handle(event) == nil)
        event.dx = -170; event.time = 1.03; event.touchPhase = .changed
        #expect(view.handle(event) == nil)
        #expect(abs(slide.translation + 266) < 0.01 && selection.selectedDate == date)
        event.dx = 0; event.time = 1.08; event.touchPhase = .ended
        #expect(view.handle(event) == nil)
        #expect(selection.selectedDate == calendar.date(byAdding: .day, value: 7, to: date))
        event.touchPhase = .began; event.dx = 20; event.time = 2
        #expect(view.handle(event) == nil)
        event.point = NSPoint(x: 650, y: 200) // Leaving the canvas cancels the drag.
        #expect(view.handle(event) != nil)
        #expect(phases.last == .cancelled)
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
        event.touchPhase = .began; event.dx = 20; event.time = 3
        #expect(view.handle(event) == nil)
        event.touchPhase = .changed; event.dx = 180; event.time = 3.15
        #expect(view.handle(event) == nil)
        event.touchPhase = .ended; event.dx = 0; event.time = 3.2
        #expect(view.handle(event) == nil)
        #expect(selection.selectedDate == date)
        event.touchPhase = .began; event.dx = -80; event.time = 4
        #expect(view.handle(event) == nil)
        view.isEnabled = false
        await Task.yield()
        #expect(phases.last == .cancelled && selection.selectedDate == date)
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
        var dy: CGFloat = 0
        var touchPhase: NSEvent.Phase = .began
        var time: TimeInterval = 1
        var keys: NSEvent.ModifierFlags = []
        override var type: NSEvent.EventType { .scrollWheel }
        override var window: NSWindow? { target }
        override var locationInWindow: NSPoint { point }
        override var scrollingDeltaX: CGFloat { dx }
        override var scrollingDeltaY: CGFloat { dy }
        override var phase: NSEvent.Phase { touchPhase }
        override var timestamp: TimeInterval { time }
        override var momentumPhase: NSEvent.Phase { [] }
        override var hasPreciseScrollingDeltas: Bool { true }
        override var isDirectionInvertedFromDevice: Bool { true }
        override var modifierFlags: NSEvent.ModifierFlags { keys }
    }
}
