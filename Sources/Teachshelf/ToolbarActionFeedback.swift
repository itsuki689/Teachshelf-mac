import SwiftUI

/// Import opens alongside its animation; heavier update sheets can wait for feedback.
@MainActor final class ToolbarActionFeedback: ObservableObject {
    enum PresentationTiming { case afterAnimation, immediate }
    @Published private(set) var progress: Double = 0
    private var requestID: UUID?

    func start(reduceMotion: Bool, timing: PresentationTiming = .afterAnimation, present: @escaping () -> Void) {
        guard requestID == nil else { return }
        guard !reduceMotion else { present(); return }
        let id = UUID()
        requestID = id
        withAnimation(.linear(duration: 0.4), completionCriteria: .removed) {
            progress += 1
        } completion: { [weak self] in
            guard let self, self.requestID == id else { return }
            self.requestID = nil
            if timing == .afterAnimation { present() }
        }
        if timing == .immediate { present() }
    }

    func cancel() { requestID = nil }
}
