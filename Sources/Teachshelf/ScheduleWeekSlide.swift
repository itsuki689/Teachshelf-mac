import SwiftUI
import TeachshelfCore

@MainActor final class ScheduleWeekSlide: ObservableObject {
    struct Page: Identifiable {
        let id = UUID()
        let selection: ScheduleSelection
        let direction: CGFloat
        let destinationDate: Date
        let destinationWeek: Int
        let duration: TimeInterval
    }
    @Published private(set) var outgoing: Page?
    @Published private(set) var progress: CGFloat = 0

    func shift(_ offset: Int, selection: ScheduleSelection, state: LibraryState, reduceMotion: Bool, swipeSpeed: Double? = nil) {
        guard selection.mode == .week, [-1, 1].contains(offset) else { return }
        let previous = selection.copyForWeekTransition()
        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
        withTransaction(transaction) {
            finish()
            selection.shift(offset, in: state)
            guard previous.selectedDate != selection.selectedDate || previous.floatingWeek != selection.floatingWeek,
                  state.animateWeekNavigation, !reduceMotion else { return }
            outgoing = Page(selection: previous, direction: offset > 0 ? 1 : -1,
                            destinationDate: selection.selectedDate, destinationWeek: selection.floatingWeek,
                            duration: Self.duration(for: swipeSpeed))
        }
    }

    func play(_ id: UUID) {
        guard let page = outgoing, page.id == id, progress == 0 else { return }
        withAnimation(.easeInOut(duration: page.duration), completionCriteria: .removed) {
            progress = 1
        } completion: { [weak self] in self?.finish(id) }
    }

    private static func duration(for speed: Double?) -> TimeInterval {
        guard let speed, speed.isFinite, speed > 0 else { return 0.24 }
        // Compress the speed range so slow drags stay responsive and quick
        // flicks still leave enough frames to follow the direction of travel.
        return min(0.42, max(0.14, 0.24 * sqrt(600 / speed)))
    }

    func finish(_ id: UUID? = nil) {
        guard id == nil || outgoing?.id == id else { return }
        var transaction = Transaction(animation: nil); transaction.disablesAnimations = true
        withTransaction(transaction) { outgoing = nil; progress = 0 }
    }

    func reconcile(_ selection: ScheduleSelection) {
        guard let outgoing else { return }
        if selection.selectedDate != outgoing.destinationDate || selection.floatingWeek != outgoing.destinationWeek {
            finish()
        }
    }
}

/// Only the two week canvases move; the event monitor, toolbar and inspector stay put.
struct ScheduleWeekSlidingCanvas<Current: View, Previous: View>: View {
    @ObservedObject var slide: ScheduleWeekSlide
    @ViewBuilder let current: () -> Current
    @ViewBuilder let previous: (ScheduleSelection) -> Previous

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                current()
                    .offset(x: (slide.outgoing?.direction ?? 0) * geometry.size.width * (1 - slide.progress))
                    .allowsHitTesting(slide.outgoing == nil)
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
        }
    }
}
