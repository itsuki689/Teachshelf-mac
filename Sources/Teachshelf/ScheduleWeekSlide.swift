import SwiftUI
import TeachshelfCore

@MainActor final class ScheduleWeekSlide: ObservableObject {
    struct Page: Identifiable {
        let id = UUID()
        let selection: ScheduleSelection
        let direction: CGFloat
        let destinationDate: Date
        let destinationWeek: Int
    }
    @Published private(set) var outgoing: Page?
    @Published private(set) var progress: CGFloat = 0
    struct Drag: Identifiable {
        let id: UUID
        let origin: ScheduleSelection
        let before: ScheduleSelection?
        let after: ScheduleSelection?
        let width: CGFloat
        let animated: Bool
        var destinationDate: Date
        var destinationWeek: Int
        var settling = false
    }
    @Published private(set) var drag: Drag?
    @Published private(set) var translation: CGFloat = 0

    func receive(_ event: WeekSwipeGesture, width: CGFloat, selection: ScheduleSelection,
                 state: LibraryState, reduceMotion: Bool) {
        guard selection.mode == .week, width.isFinite, width > 0, event.translation.isFinite else { finish(); return }
        if event.phase == .began {
            withoutAnimation {
                finish()
                let origin = selection.copyForWeekTransition()
                @MainActor func neighbor(_ offset: Int) -> ScheduleSelection? {
                    let copy = origin.copyForWeekTransition(); copy.shift(offset, in: state)
                    return copy.selectedDate != origin.selectedDate || copy.floatingWeek != origin.floatingWeek ? copy : nil
                }
                drag = Drag(id: event.id, origin: origin, before: neighbor(-1), after: neighbor(1), width: width,
                            animated: state.animateWeekNavigation && !reduceMotion,
                            destinationDate: selection.selectedDate, destinationWeek: selection.floatingWeek)
            }
        }
        guard let drag, drag.id == event.id, !drag.settling else { return }
        guard abs(drag.width - width) < 1 else { finish(); return }
        reconcile(selection)
        guard self.drag != nil else { return }
        if event.phase == .cancelled {
            settle(offset: 0, velocity: 0, selection: selection, state: state)
            return
        }
        withoutAnimation {
            if !drag.animated { translation = 0 }
            else if event.translation < 0 ? drag.after == nil : drag.before == nil {
                translation = (event.translation < 0 ? -1 : 1) * min(56, abs(event.translation) * 0.18)
            } else { translation = min(width, max(-width, event.translation)) }
        }
        if event.phase == .ended {
            let velocity = event.velocity.isFinite ? min(3000, max(-3000, event.velocity)) : 0
            let projected = event.translation + CGFloat(velocity) * 0.18
            // Short, slow movements return home. A flick can cross the threshold
            // by projection, but a reversal cannot jump to the unseen opposite week.
            let commits = abs(event.translation) >= min(24, width * 0.08)
                && abs(projected) >= width * 0.28 && projected * event.translation > 0
            let offset = commits ? (event.translation < 0 ? 1 : -1) : 0
            settle(offset: offset, velocity: velocity, selection: selection, state: state)
        }
    }

    private func settle(offset: Int, velocity: Double, selection: ScheduleSelection, state: LibraryState) {
        guard var drag, !drag.settling else { return }
        let neighbor = offset < 0 ? drag.before : drag.after
        let destination = offset != 0 ? neighbor : nil
        let target: CGFloat = destination == nil ? 0 : -CGFloat(offset) * drag.width
        drag.settling = true
        if let destination {
            drag.destinationDate = destination.selectedDate; drag.destinationWeek = destination.floatingWeek
        }
        withoutAnimation {
            self.drag = drag
            if destination != nil { selection.shift(offset, in: state) }
        }
        guard drag.animated, target != translation else { finish(drag.id); return }
        let duration = min(0.30, max(0.12, Double(abs(target - translation)) / max(abs(velocity), Double(drag.width) * 3)))
        withAnimation(.easeOut(duration: duration), completionCriteria: .removed) {
            translation = target
        } completion: { [weak self] in self?.finish(drag.id) }
    }

    private func withoutAnimation(_ action: () -> Void) {
        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
        withTransaction(transaction, action)
    }

    func shift(_ offset: Int, selection: ScheduleSelection, state: LibraryState, reduceMotion: Bool) {
        guard selection.mode == .week, [-1, 1].contains(offset) else { return }
        let previous = selection.copyForWeekTransition()
        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
        withTransaction(transaction) {
            finish()
            selection.shift(offset, in: state)
            guard previous.selectedDate != selection.selectedDate || previous.floatingWeek != selection.floatingWeek,
                  state.animateWeekNavigation, !reduceMotion else { return }
            outgoing = Page(selection: previous, direction: offset > 0 ? 1 : -1,
                            destinationDate: selection.selectedDate, destinationWeek: selection.floatingWeek)
        }
    }

    func play(_ id: UUID) {
        guard let page = outgoing, page.id == id, progress == 0 else { return }
        withAnimation(.easeInOut(duration: 0.24), completionCriteria: .removed) {
            progress = 1
        } completion: { [weak self] in self?.finish(id) }
    }

    func finish(_ id: UUID? = nil) {
        guard id == nil || outgoing?.id == id || drag?.id == id else { return }
        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
        withTransaction(transaction) { outgoing = nil; progress = 0; drag = nil; translation = 0 }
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

/// Only the week canvases move; the event monitor, toolbar and inspector stay put.
struct ScheduleWeekSlidingCanvas<Current: View, Previous: View>: View {
    @ObservedObject var slide: ScheduleWeekSlide
    @ViewBuilder let current: () -> Current
    @ViewBuilder let previous: (ScheduleSelection) -> Previous

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                current()
                    .offset(x: (slide.outgoing?.direction ?? 0) * geometry.size.width * (1 - slide.progress))
                    .opacity(slide.drag?.animated == true ? 0 : 1)
                    .allowsHitTesting(slide.outgoing == nil && slide.drag == nil)
                    .accessibilityHidden(slide.drag?.animated == true)
                if let drag = slide.drag, drag.animated {
                    ZStack(alignment: .topLeading) {
                        previous(drag.origin).offset(x: slide.translation)
                        if let before = drag.before { previous(before).offset(x: slide.translation - drag.width) }
                        if let after = drag.after { previous(after).offset(x: slide.translation + drag.width) }
                    }.allowsHitTesting(false).accessibilityHidden(true)
                }
                if let page = slide.outgoing {
                    previous(page.selection)
                        .offset(x: -page.direction * geometry.size.width * slide.progress)
                        .allowsHitTesting(false).accessibilityHidden(true)
                        .task(id: page.id) {
                            await Task.yield()
                            guard !Task.isCancelled else { return }
                            slide.play(page.id)
                        }
                }
            }.frame(width: geometry.size.width, height: geometry.size.height).clipped()
                .onChange(of: geometry.size) { _, _ in slide.finish() }
        }
    }
}
