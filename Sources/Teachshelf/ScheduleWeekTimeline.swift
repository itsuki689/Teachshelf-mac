import Foundation
import CoreGraphics
import TeachshelfCore

/// A whole day in a bounded canvas. Small breaks collapse to a shared boundary;
/// their former space belongs to lunch, with early and night hours still visible.
struct ScheduleWeekTimeline {
    struct Segment {
        let start: Double
        let end: Double
        let lower: CGFloat
        let upper: CGFloat
    }

    let height: CGFloat
    let times: [TimetableSectionTime]
    let segments: [Segment]
    let lunchBreak: Range<Int>?

    /// Collapsed ends share the next start's rule. Lunch and the final end keep
    /// separate boundaries, so neither the midday nor night region disappears.
    var gridMinutes: [Int] {
        Array(Set(times.map(\.startMinute) + [lunchBreak?.lowerBound, times.last?.endMinute].compactMap { $0 })).sorted()
    }

    init(height: CGFloat, sectionCount: Int, times supplied: [TimetableSectionTime], outerHoursExtraHeight: CGFloat = 0) {
        let resolvedHeight = height.isFinite ? max(0, height) : 0
        self.height = resolvedHeight
        let defaults = UndergraduateTimetableDefaults.sectionTimes
        var times: [TimetableSectionTime] = []
        for section in 1...max(1, sectionCount) {
            if let time = supplied.first(where: { $0.section == section }),
               time.startMinute >= 0, time.endMinute <= 1440, time.startMinute < time.endMinute {
                times.append(time)
            } else if let fallback = defaults.first(where: { $0.section == section }) {
                times.append(fallback)
            } else if let previous = times.last, previous.endMinute + 10 < 1440 {
                let start = previous.endMinute + 10
                times.append(.init(section: section, startMinute: start, endMinute: min(1440, start + 50)))
            }
        }
        self.times = times.sorted { $0.startMinute < $1.startMinute }
        let boundaries = Array(Set([0, 1440] + times.flatMap { [$0.startMinute, $0.endMinute] })).sorted()
        let first = times.map(\.startMinute).min() ?? 480
        let last = times.map(\.endMinute).max() ?? 1280
        let internalBreaks = zip(boundaries, boundaries.dropFirst()).compactMap { start, end -> Range<Int>? in
            guard start >= first, end <= last,
                  !times.contains(where: { $0.startMinute <= start && $0.endMinute >= end }) else { return nil }
            return start..<end
        }
        let lunch = internalBreaks.filter { $0.lowerBound < 840 && $0.upperBound > 720 }
            .max { $0.count < $1.count }
        self.lunchBreak = lunch
        // Preserve teaching/early/night heights: only move the old small-break
        // weights into the actual gap around noon, including custom clocks.
        let lunchWeight = internalBreaks.reduce(CGFloat.zero) {
            $0 + min(0.45, max(0.14, CGFloat($1.count) / 300))
        }
        let weighted = zip(boundaries, boundaries.dropFirst()).map { start, end -> (Double, Double, CGFloat) in
            let teaching = times.contains { $0.startMinute <= start && $0.endMinute >= end }
            let weight: CGFloat
            if teaching { weight = CGFloat(end - start) / 50 }
            else if end <= first || start >= last { weight = 0.65 }
            else { weight = lunch == (start..<end) ? lunchWeight : 0 }
            return (Double(start), Double(end), weight)
        }
        let total = max(1, weighted.reduce(CGFloat.zero) { $0 + $1.2 })
        let outerCount = weighted.filter { $0.1 <= Double(first) || $0.0 >= Double(last) }.count
        let extra = outerCount > 0 && outerHoursExtraHeight.isFinite ? min(resolvedHeight, max(0, outerHoursExtraHeight)) : 0
        var offset: CGFloat = 0
        self.segments = weighted.map { start, end, weight in
            let lower = offset
            offset += (resolvedHeight - extra) * weight / total
            if end <= Double(first) || start >= Double(last) {
                offset += extra / CGFloat(max(1, outerCount))
            }
            return Segment(start: start, end: end, lower: lower, upper: offset)
        }
    }

    func y(for minute: Double) -> CGFloat {
        guard minute.isFinite else { return 0 }
        let bounded = max(0, min(1440, minute))
        guard let segment = segments.first(where: { bounded <= $0.end }) else { return height }
        let ratio = (bounded - segment.start) / max(1, segment.end - segment.start)
        return segment.lower + (segment.upper - segment.lower) * CGFloat(ratio)
    }

    func minute(at y: CGFloat, snapping: Int = 15) -> Int? {
        guard y.isFinite, height > 0, y >= 0, y < height,
              let segment = segments.first(where: { y >= $0.lower && y < $0.upper }) else { return nil }
        let ratio = Double((y - segment.lower) / (segment.upper - segment.lower))
        let raw = segment.start + (segment.end - segment.start) * ratio
        let step = Double(max(1, snapping))
        return max(0, min(1439, Int((raw / step).rounded()) * max(1, snapping)))
    }

    func sectionRect(start: Int, count: Int) -> CGRect? {
        guard let first = times.first(where: { $0.section == start }),
              let last = times.first(where: { $0.section == start + count - 1 }) else { return nil }
        return intervalRect(start: Double(first.startMinute), end: Double(last.endMinute))
    }

    /// Teaching cells use their full configured period. Unscheduled hours use
    /// the clicked clock time and stop at midnight rather than spilling a day.
    func quickAddRange(at y: CGFloat) -> PlanTimeRange? {
        guard let minute = minute(at: y, snapping: 10) else { return nil }
        if let time = times.first(where: {
            y >= self.y(for: Double($0.startMinute)) && y < self.y(for: Double($0.endMinute))
        }) { return PlanTimeRange(start: time.startMinute, end: time.endMinute) }
        return PlanTimeRange(start: minute, end: min(1440, minute + 60))
    }

    /// Cards and their previews use the same coordinates as the clock ticks.
    /// A compact card may grow downward for readability within its visible
    /// segment, keeping early/lunch plans out of the next teaching period.
    func intervalRect(start: Double, end: Double, minimumHeight: CGFloat = 0) -> CGRect {
        let top = y(for: start), bottom = y(for: max(start, end))
        let containingSegment = segments.first {
            start >= $0.start && start < $0.end && end <= $0.end && $0.upper > $0.lower
        }
        let limit = containingSegment?.upper ?? height
        return CGRect(x: 0, y: top, width: 0,
                      height: min(max(0, limit - top), max(minimumHeight, bottom - top)))
    }

    func section(at y: CGFloat, duration: Int) -> Int? {
        guard y.isFinite, y >= 0, y < height, duration > 0 else { return nil }
        return times.filter { sectionRect(start: $0.section, count: duration) != nil }
            .min { abs(self.y(for: Double($0.startMinute)) - y) < abs(self.y(for: Double($1.startMinute)) - y) }?.section
    }
}

struct ScheduleWeekSpan: Identifiable {
    let id: String
    let top: CGFloat
    let bottom: CGFloat
}

struct ScheduleWeekLane: Identifiable {
    let id: String
    let lane: Int
    let laneCount: Int
}

enum ScheduleWeekLanes {
    /// Use the rendered bounds, so tiny activities in compressed breaks can
    /// never cover the neighbouring course's clickable card.
    static func placements(_ spans: [ScheduleWeekSpan]) -> [ScheduleWeekLane] {
        let sorted = spans.sorted {
            if $0.top != $1.top { return $0.top < $1.top }
            if $0.bottom != $1.bottom { return $0.bottom < $1.bottom }
            return $0.id < $1.id
        }
        var groups: [[ScheduleWeekSpan]] = []
        var end = -CGFloat.infinity
        for span in sorted {
            if groups.isEmpty || span.top >= end { groups.append([span]); end = span.bottom }
            else { groups[groups.count - 1].append(span); end = max(end, span.bottom) }
        }
        return groups.flatMap { group in
            var ends: [CGFloat] = []
            let laneNumbers = group.map { span -> Int in
                if let lane = ends.firstIndex(where: { $0 <= span.top }) {
                    ends[lane] = span.bottom; return lane
                }
                ends.append(span.bottom); return ends.count - 1
            }
            return zip(group, laneNumbers).map { ScheduleWeekLane(id: $0.0.id, lane: $0.1, laneCount: ends.count) }
        }
    }
}
