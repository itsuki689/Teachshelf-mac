import Foundation
import Testing
@testable import Teachshelf

struct CoursePixelTideTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)

    @Test func selectedPixelsKeepBreathingAfterTheFrontReachesTheDivider() throws {
        let entering = CoursePixelTide(phase: .selecting, startedAt: start)
        let filledAt = start.addingTimeInterval(try #require(entering.finishAfter))
        let selected = entering.settled(at: filledAt, breathing: true)
        #expect(selected.progress(at: filledAt) == 1)
        #expect(selected.elapsed(at: filledAt.addingTimeInterval(8)) - selected.elapsed(at: filledAt) == 8)
        #expect(selected.finishAfter == nil)
        #expect(selected.animationInterval == 1.0 / 12)
    }

    @Test func disablingAndReenablingFreezesAndResumesTheSameBreathingPhase() throws {
        let selected = CoursePixelTide(phase: .selected, startedAt: start)
        let frozen = selected.settled(at: start.addingTimeInterval(5))
        #expect(frozen.elapsed(at: start.addingTimeInterval(100)) == 5)
        #expect(frozen.animationInterval == nil)
        #expect(frozen.progress(at: start.addingTimeInterval(100)) == 1)
        let resumed = frozen.settled(at: start.addingTimeInterval(100), breathing: true)
        #expect(resumed.elapsed(at: start.addingTimeInterval(100)) == 5)
        #expect(resumed.elapsed(at: start.addingTimeInterval(103)) == 8)
        #expect(resumed.animationInterval != nil)
    }

    @Test func hoverCompletionSharesTheSelectedEffectSetting() throws {
        let hover = CoursePixelTide(phase: .hover, startedAt: start)
        let filledAt = start.addingTimeInterval(try #require(hover.finishAfter))
        for enabled in [true, false] {
            let hovered = hover.finished(at: filledAt, selected: false, hovered: true, breathing: enabled)
            let selected = hover.finished(at: filledAt, selected: true, hovered: false, breathing: enabled)
            #expect(hovered == selected)
            #expect(hovered.progress(at: filledAt) == 1)
            #expect(hovered.finishAfter == nil)
            #expect(hovered.animationInterval == (enabled ? 1.0 / 12 : nil))
            #expect(hovered.elapsed(at: filledAt.addingTimeInterval(60)) - hovered.elapsed(at: filledAt) == (enabled ? 60 : 0))
        }
        let departed = hover.finished(at: filledAt, selected: false, hovered: false, breathing: true)
        #expect(departed.animationInterval == nil && departed.phase == .idle)
    }

    @Test func quickCourseSwitchesRetractFromTheirActualProgressAndRespectHoverOnCompletion() throws {
        let entering = CoursePixelTide(phase: .selecting, startedAt: start)
        let switchedAt = start.addingTimeInterval(0.5)
        let retracting = CoursePixelTide(phase: .retracting, startedAt: switchedAt,
                                        initialProgress: entering.progress(at: switchedAt))
        #expect(retracting.progress(at: switchedAt) == entering.progress(at: switchedAt))
        #expect(retracting.progress(at: switchedAt.addingTimeInterval(1)) == 0)
        let finishedAt = switchedAt.addingTimeInterval(1)
        let hovered = retracting.finished(at: finishedAt, selected: false, hovered: true, breathing: true)
        #expect(hovered.phase == .hover && hovered.progress(at: finishedAt) == 0)
        let disabled = retracting.finished(at: finishedAt, selected: false, hovered: true, breathing: false)
        #expect(disabled.phase == .settled && disabled.animationInterval == nil)
        let departed = retracting.finished(at: finishedAt, selected: false, hovered: false, breathing: true)
        #expect(departed.phase == .idle && departed.animationInterval == nil)
        #expect(CoursePixelTide().animationInterval == nil)
    }
}
