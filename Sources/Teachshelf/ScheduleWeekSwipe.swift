import AppKit
import SwiftUI

struct ScheduleWeekSwipe: NSViewRepresentable {
    let isEnabled: Bool
    let onShift: (Int) -> Void

    func makeNSView(context: Context) -> WeekSwipeView { WeekSwipeView() }
    func updateNSView(_ view: WeekSwipeView, context: Context) {
        view.isEnabled = isEnabled
        view.onShift = onShift
    }
    static func dismantleNSView(_ view: WeekSwipeView, coordinator: ()) { view.stopMonitoring() }
}

/// Track only a deliberate horizontal touch gesture; a single gesture, including
/// its momentum tail, can advance at most one week.
struct WeekSwipeTracker {
    struct Result {
        var consumesEvent = false
        var weekOffset: Int?
    }
    private enum Axis { case undecided, horizontal, vertical }
    private var axis = Axis.undecided
    private var active = false
    private var triggered = false
    private var x: CGFloat = 0
    private var y: CGFloat = 0

    mutating func reset() { self = Self() }

    mutating func read(x deltaX: CGFloat, y deltaY: CGFloat, phase: NSEvent.Phase,
                       momentum: NSEvent.Phase, precise: Bool, inverted: Bool) -> Result {
        guard precise, deltaX.isFinite, deltaY.isFinite else { reset(); return Result() }
        if !momentum.isEmpty { return Result(consumesEvent: axis == .horizontal) }
        if phase.contains(.cancelled) { reset(); return Result() }
        if phase.contains(.began) { reset(); active = true }
        guard active else { return Result() }
        // Normalize to finger movement so left/right keep their meaning with
        // either setting of macOS natural scrolling.
        x += inverted ? deltaX : -deltaX
        y += deltaY
        if axis == .undecided {
            if abs(x) >= 8 && abs(x) > abs(y) * 1.4 { axis = .horizontal }
            else if abs(y) >= 8 && abs(y) > abs(x) * 1.4 { axis = .vertical }
        }
        var result = Result(consumesEvent: axis == .horizontal)
        if axis == .horizontal, !triggered, abs(x) >= 60 {
            triggered = true
            result.weekOffset = x < 0 ? 1 : -1
        }
        if phase.contains(.ended) { active = false }
        return result
    }
}

final class WeekSwipeView: NSView {
    var isEnabled = true { didSet { if !isEnabled { tracker.reset() } } }
    var onShift: ((Int) -> Void)?
    private var tracker = WeekSwipeTracker()
    private var monitor: Any?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopMonitoring()
        guard window != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    func handle(_ event: NSEvent) -> NSEvent? {
        guard event.type == .scrollWheel, isEnabled, !isHiddenOrHasHiddenAncestor,
              let window, window.isKeyWindow, event.window === window,
              window.attachedSheet == nil, NSApp.modalWindow == nil,
              NSEvent.pressedMouseButtons == 0,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              bounds.contains(convert(event.locationInWindow, from: nil)) else {
            tracker.reset()
            return event
        }
        let result = tracker.read(x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                                  phase: event.phase, momentum: event.momentumPhase,
                                  precise: event.hasPreciseScrollingDeltas, inverted: event.isDirectionInvertedFromDevice)
        if let offset = result.weekOffset { onShift?(offset) }
        return result.consumesEvent ? nil : event
    }

    func stopMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        tracker.reset()
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}
