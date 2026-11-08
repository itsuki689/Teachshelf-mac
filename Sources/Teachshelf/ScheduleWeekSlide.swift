import SwiftUI
import TeachshelfCore

/// Motion is deliberately not Published. The compositor consumes scroll input
/// directly; publishing these values would rebuild the whole SwiftUI schedule.
@MainActor final class ScheduleWeekSlide: ObservableObject {
    private static let dragGain = 1.4
    struct Page: Identifiable {
        let id = UUID()
        let selection: ScheduleSelection
        let direction: CGFloat
        let destinationDate: Date
        let destinationWeek: Int
    }
    struct Drag: Identifiable {
        let id: UUID
        let origin: ScheduleSelection
        let before: ScheduleSelection?
        let after: ScheduleSelection?
        let width: CGFloat
        let animated: Bool
        let baseTranslation: CGFloat
        var destinationDate: Date
        var destinationWeek: Int
        var settling = false
    }
    weak var surface: WeekMotionView?
    private(set) var outgoing: Page?
    private(set) var drag: Drag?
    private(set) var translation: CGFloat = 0

    private func neighbor(_ offset: Int, of origin: ScheduleSelection, state: LibraryState) -> ScheduleSelection? {
        let copy = origin.copyForWeekTransition(); copy.shift(offset, in: state)
        return copy.selectedDate != origin.selectedDate || copy.floatingWeek != origin.floatingWeek ? copy : nil
    }

    func receive(_ event: WeekSwipeGesture, width: CGFloat, selection: ScheduleSelection,
                 state: LibraryState, reduceMotion: Bool) {
        guard selection.mode == .week, width.isFinite, width > 0, event.translation.isFinite else { finish(); return }
        if event.phase == .began {
            let origin = selection.copyForWeekTransition()
            let before = neighbor(-1, of: origin, state: state), after = neighbor(1, of: origin, state: state)
            let animates = state.animateWeekNavigation && !reduceMotion
            let resumed = animates ? surface?.begin(origin: origin, before: before, after: after) : nil
            if !animates { surface?.stop() }
            outgoing = nil
            // A cold cache must never render synchronously inside an input event.
            drag = Drag(id: event.id, origin: origin, before: before, after: after, width: width,
                        animated: animates && (surface == nil || resumed != nil), baseTranslation: resumed ?? 0,
                        destinationDate: selection.selectedDate, destinationWeek: selection.floatingWeek)
        }
        guard let drag, drag.id == event.id, !drag.settling else { return }
        guard abs(drag.width - width) < 1 else { finish(); return }
        reconcile(selection)
        guard self.drag != nil else { return }
        if event.phase == .cancelled {
            settle(offset: 0, velocity: 0, selection: selection, state: state)
            return
        }
        // The resumed offset is already in canvas points. Amplify only the new
        // finger input, and use the same gain for release velocity below.
        let displacement = drag.baseTranslation + event.translation * CGFloat(Self.dragGain)
        if !drag.animated { translation = 0 }
        else if displacement < 0 ? drag.after == nil : drag.before == nil {
            translation = (displacement < 0 ? -1 : 1) * min(56, abs(displacement) * 0.18)
        } else { translation = min(width, max(-width, displacement)) }
        surface?.move(to: translation)
        if event.phase == .ended {
            let velocity = event.velocity.isFinite ? min(3000, max(-3000, event.velocity * Self.dragGain)) : 0
            let projected = displacement + CGFloat(velocity) * 0.18
            let commits = abs(displacement) >= min(24, width * 0.08)
                && abs(projected) >= width * 0.28 && projected * displacement > 0
            settle(offset: commits ? (displacement < 0 ? 1 : -1) : 0,
                   velocity: velocity, selection: selection, state: state)
        }
    }

    private func settle(offset: Int, velocity: Double, selection: ScheduleSelection, state: LibraryState) {
        guard var drag, !drag.settling else { return }
        let destination = offset == 0 ? nil : (offset < 0 ? drag.before : drag.after)
        let target: CGFloat = destination == nil ? 0 : -CGFloat(offset) * drag.width
        drag.settling = true
        if let destination {
            drag.destinationDate = destination.selectedDate; drag.destinationWeek = destination.floatingWeek
        }
        self.drag = drag
        let animated = drag.animated && target != translation && surface?.moving == true
        if animated {
            let duration = min(0.30, max(0.12, Double(abs(target - translation)) / max(abs(velocity), Double(drag.width) * 3)))
            translation = target
            surface?.settle(to: target, velocity: velocity, duration: duration) { [weak self] in self?.finish(drag.id) }
        }
        // The compositor animation has already been submitted before any live
        // week or inspector rebuild can occupy the main thread.
        withoutAnimation { if destination != nil { selection.shift(offset, in: state) } }
        if !animated { finish(drag.id) }
    }

    private func withoutAnimation(_ action: () -> Void) {
        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
        withTransaction(transaction, action)
    }

    func shift(_ offset: Int, selection: ScheduleSelection, state: LibraryState, reduceMotion: Bool) {
        guard selection.mode == .week, [-1, 1].contains(offset) else { return }
        let previous = selection.copyForWeekTransition()
        guard let destination = neighbor(offset, of: previous, state: state) else { finish(); return }
        let animates = state.animateWeekNavigation && !reduceMotion
        let resumed = animates ? surface?.begin(origin: previous,
            before: neighbor(-1, of: previous, state: state), after: neighbor(1, of: previous, state: state)) : nil
        drag = nil; translation = 0; outgoing = nil
        if animates && (surface == nil || resumed != nil) {
            let page = Page(selection: previous, direction: offset > 0 ? 1 : -1,
                            destinationDate: destination.selectedDate, destinationWeek: destination.floatingWeek)
            outgoing = page
            if let surface {
                surface.settle(to: -CGFloat(offset) * surface.bounds.width, velocity: 0, duration: 0.24) { [weak self] in self?.finish(page.id) }
            }
        } else { surface?.stop() }
        withoutAnimation { selection.shift(offset, in: state) }
    }

    func finish(_ id: UUID? = nil) {
        guard id == nil || outgoing?.id == id || drag?.id == id else { return }
        outgoing = nil; drag = nil; translation = 0
        surface?.stop()
    }

    func reconcile(_ selection: ScheduleSelection) {
        let date = drag?.destinationDate ?? outgoing?.destinationDate
        let week = drag?.destinationWeek ?? outgoing?.destinationWeek
        if (date != nil && selection.selectedDate != date) || (week != nil && selection.floatingWeek != week)
            || selection.mode != .week || (drag != nil && drag?.origin.termID != selection.termID) {
            finish()
        }
    }
}
