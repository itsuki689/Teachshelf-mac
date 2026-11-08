import AppKit
import QuartzCore
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ScheduleWeekPerformanceTests {
    @Test func denseWeekDragRenderingBudget() async throws {
        _ = NSApplication.shared
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("week-performance-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let repository = try LibraryRepository(root: root)
        let monday = try #require(TimetableTerm.academicCalendar.date(from: DateComponents(year: 2026, month: 11, day: 2)))
        let meetings = (0..<42).map { index in
            TimetableMeeting(title: "Course \(index + 1)", weeks: Array(1...16), weekday: index % 7 + 1,
                             startSection: index / 7 * 2 + 1, sectionCount: 1)
        }
        try repository.saveTimetableTerm(TimetableTerm(name: "Performance", weekOneMonday: monday, weekCount: 16,
            sectionTimes: UndergraduateTimetableDefaults.sectionTimes, meetings: meetings))
        let store = AppStore(repository: repository, remembersLocation: false)
        let selection = ScheduleSelection(selectedDate: monday), slide = ScheduleWeekSlide()
        selection.reconcile(store.state)
        let before = try Data(contentsOf: root.appendingPathComponent("library.json"))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 760), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: ScheduleWeekView(selection: selection, adjusting: .constant(false),
            onMeeting: { _ in }, onPlan: { _ in }, onCreate: { _, _ in }, slide: slide)
            .environmentObject(store).environment(\.scenePhase, .active).background(Color.white))
        window.orderFront(nil)
        try await Task.sleep(for: .milliseconds(700))
        for _ in 0..<100 {
            if slide.surface?.isPrepared == true { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let surface = try #require(slide.surface)
        #expect(surface.isPrepared)
        let rasterizations = surface.rasterizationCount
        var publications = 0
        let subscription = slide.objectWillChange.sink { publications += 1 }
        defer { subscription.cancel() }
        var costs: [Double] = [], intervals: [Double] = []
        var last = CACurrentMediaTime()
        let id = UUID()
        for index in 0..<120 {
            let started = CACurrentMediaTime()
            if index > 0 { intervals.append((started - last) * 1000) }; last = started
            slide.receive(WeekSwipeGesture(id: id, phase: index == 0 ? .began : .changed,
                translation: -160 - 100 * sin(Double(index) / 20), velocity: 0),
                width: 1100, selection: selection, state: store.state, reduceMotion: false)
            window.contentView?.layoutSubtreeIfNeeded(); window.displayIfNeeded(); CATransaction.flush()
            let elapsed = CACurrentMediaTime() - started
            costs.append(elapsed * 1000)
            let remaining = 1 / 120.0 - elapsed
            if remaining > 0 { try await Task.sleep(for: .seconds(remaining)) }
            else { await Task.yield() }
        }
        func percentile(_ values: [Double], _ fraction: Double) -> Double {
            values.sorted()[min(values.count - 1, Int(Double(values.count) * fraction))]
        }
        let metrics: [String: Double] = ["eventP50MS": percentile(Array(costs.dropFirst()), 0.50),
            "eventP95MS": percentile(Array(costs.dropFirst()), 0.95), "firstEventMS": costs[0],
            "cadenceP95MS": percentile(intervals, 0.95), "swiftUIPublications": Double(publications)]
        if let output = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"] {
            try JSONSerialization.data(withJSONObject: metrics, options: [.prettyPrinted, .sortedKeys])
                .write(to: URL(fileURLWithPath: output).appendingPathComponent("performance.json"))
        }
        print("Week drag performance: \(metrics)")
        #expect(publications == 0, "Scroll samples must not invalidate SwiftUI")
        #expect(surface.rasterizationCount == rasterizations, "Scroll samples must not rasterize a week")
        #expect(percentile(Array(costs.dropFirst()), 0.95) < 8.33, "Drag processing must fit a 120 Hz CPU frame budget")
        slide.finish()
        #expect(selection.selectedDate == monday)
        #expect(try Data(contentsOf: root.appendingPathComponent("library.json")) == before)
    }
}
