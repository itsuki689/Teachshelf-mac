import AppKit
import SwiftUI

struct ScheduleWeekSwipe: NSViewRepresentable {
    let isEnabled: Bool
    let onShift: (Int, Double?) -> Void

    func makeNSView(context: Context) -> WeekSwipeView { WeekSwipeView() }
    func updateNSView(_ view: WeekSwipeView, context: Context) {
        view.isEnabled = isEnabled
        view.onShift = onShift
    }
    static func dismantleNSView(_ view: WeekSwipeView, coordinator: ()) { view.stopMonitoring() }
}

struct ScheduleHierarchySwipe: NSViewRepresentable {
    let mode: ScheduleMode
    let isEnabled: Bool
    let onLevel: (Int) -> Void

    func makeNSView(context: Context) -> WeekSwipeView { WeekSwipeView() }
    func updateNSView(_ view: WeekSwipeView, context: Context) {
        view.isEnabled = isEnabled
        view.handlesHorizontal = false
        view.allowsUp = mode != .month
        view.allowsDown = mode != .agenda
        view.requiresBottomEdge = mode == .agenda
        view.onLevel = onLevel
    }
    static func dismantleNSView(_ view: WeekSwipeView, coordinator: ()) { view.stopMonitoring() }
}

/// Lock one axis and permit at most one navigation per touch gesture, including momentum.
struct WeekSwipeTracker {
    struct Result {
        var consumesEvent = false
        var weekOffset: Int?
        var levelOffset: Int?
        /// Recent horizontal finger speed in points per second, before momentum.
        var horizontalSpeed: Double?
    }
    private enum Axis { case undecided, horizontal, vertical }
    private var axis = Axis.undecided
    private var active = false
    private var triggered = false
    private var consumesAxis = false
    private var permitsHorizontal = true
    private var permitsUp = false
    private var permitsDown = false
    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private struct Sample { let time: TimeInterval; let position: CGFloat }
    private var samples: [Sample] = []

    mutating func reset() { self = Self() }

    mutating func read(x deltaX: CGFloat, y deltaY: CGFloat, phase: NSEvent.Phase,
                       momentum: NSEvent.Phase, precise: Bool, inverted: Bool,
                       horizontal: Bool = true, up: Bool = false, down: Bool = false,
                       timestamp: TimeInterval? = nil) -> Result {
        guard precise, deltaX.isFinite, deltaY.isFinite else { reset(); return Result() }
        if !momentum.isEmpty { return Result(consumesEvent: consumesAxis) }
        if phase.contains(.cancelled) { reset(); return Result() }
        if phase.contains(.began) {
            reset(); active = true
            permitsHorizontal = horizontal; permitsUp = up; permitsDown = down
        }
        guard active else { return Result() }
        // Normalize to finger movement so left/right keep their meaning with
        // either setting of macOS natural scrolling.
        let fingerDeltaX = inverted ? deltaX : -deltaX
        x += fingerDeltaX
        y += inverted ? deltaY : -deltaY
        let speed = recordSpeed(delta: fingerDeltaX, timestamp: timestamp)
        if axis == .undecided {
            if abs(x) >= 8 && abs(x) > abs(y) * 1.4 {
                axis = .horizontal; consumesAxis = permitsHorizontal
            } else if abs(y) >= 8 && abs(y) > abs(x) * 1.4 {
                axis = .vertical; consumesAxis = y < 0 ? permitsUp : permitsDown
            }
        }
        var result = Result(consumesEvent: consumesAxis)
        if axis == .horizontal, consumesAxis, !triggered, abs(x) >= 60 {
            triggered = true
            result.weekOffset = x < 0 ? 1 : -1
            result.horizontalSpeed = speed
        }
        if axis == .vertical, consumesAxis, !triggered, abs(y) >= 70,
           (y < 0 ? permitsUp : permitsDown) {
            triggered = true
            result.levelOffset = y < 0 ? -1 : 1
        }
        if phase.contains(.ended) { active = false }
        return result
    }

    private mutating func recordSpeed(delta: CGFloat, timestamp: TimeInterval?) -> Double? {
        guard let timestamp, timestamp.isFinite, timestamp >= 0,
              samples.last.map({ timestamp > $0.time }) ?? true else {
            samples.removeAll(keepingCapacity: true)
            return nil
        }
        // A new contact (or a pause) has no previous event interval. Estimate its
        // first sample at 60 Hz, then use the actual monotonic event timestamps.
        if samples.isEmpty || timestamp - samples.last!.time > 0.16 {
            samples = [Sample(time: timestamp - 1 / 60.0, position: x - delta)]
        }
        samples.append(Sample(time: timestamp, position: x))
        // Keep an anchor just before the recent 100 ms, rather than averaging
        // over the whole gesture and letting an earlier pause dilute a flick.
        while samples.count > 2 && (samples[1].time < timestamp - 0.1 || samples.count > 32) {
            samples.removeFirst()
        }
        guard let first = samples.first else { return nil }
        return abs(Double(x - first.position)) / max(timestamp - first.time, 0.001)
    }
}

final class WeekSwipeView: NSView {
    var isEnabled = true { didSet { if !isEnabled { tracker.reset() } } }
    var onShift: ((Int, Double?) -> Void)?
    var onLevel: ((Int) -> Void)?
    var handlesHorizontal = true
    var allowsUp = false
    var allowsDown = false
    var requiresBottomEdge = false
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
                                  precise: event.hasPreciseScrollingDeltas, inverted: event.isDirectionInvertedFromDevice,
                                  horizontal: handlesHorizontal,
                                  up: allowsUp && (!requiresBottomEdge || !event.phase.contains(.began) || isAtBottom(event)), down: allowsDown,
                                  timestamp: event.timestamp)
        if let offset = result.weekOffset { onShift?(offset, result.horizontalSpeed) }
        if let offset = result.levelOffset { onLevel?(offset) }
        return result.consumesEvent ? nil : event
    }

    private func isAtBottom(_ event: NSEvent) -> Bool {
        guard let root = window?.contentView else { return false }
        func scrollView(in view: NSView) -> NSScrollView? {
            guard !view.isHiddenOrHasHiddenAncestor,
                  view.bounds.contains(view.convert(event.locationInWindow, from: nil)) else { return nil }
            for child in view.subviews.reversed() {
                if let found = scrollView(in: child) { return found }
            }
            return view as? NSScrollView
        }
        guard let scroll = scrollView(in: root), let document = scroll.documentView else { return false }
        let visible = scroll.documentVisibleRect
        return document.isFlipped ? visible.maxY >= document.bounds.maxY - 1 : visible.minY <= document.bounds.minY + 1
    }

    func stopMonitoring() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        tracker.reset()
    }

    deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
}
