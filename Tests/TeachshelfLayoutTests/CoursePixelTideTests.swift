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

    @Test func hoverStillStopsAndQuickCourseSwitchesRetractFromTheirActualProgress() throws {
        let hover = CoursePixelTide(phase: .hover, startedAt: start)
        let filledAt = start.addingTimeInterval(try #require(hover.finishAfter))
        let settled = hover.settled(at: filledAt)
        #expect(settled.animationInterval == nil)
        #expect(settled.elapsed(at: filledAt.addingTimeInterval(60)) == settled.elapsed(at: filledAt))
        let entering = CoursePixelTide(phase: .selecting, startedAt: start)
        let switchedAt = start.addingTimeInterval(0.5)
        let retracting = CoursePixelTide(phase: .retracting, startedAt: switchedAt,
                                        initialProgress: entering.progress(at: switchedAt))
        #expect(retracting.progress(at: switchedAt) == entering.progress(at: switchedAt))
        #expect(retracting.progress(at: switchedAt.addingTimeInterval(1)) == 0)
        #expect(CoursePixelTide().animationInterval == nil)
    }
}
