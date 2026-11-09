import AppKit
import QuartzCore
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ScheduleWeekSurfaceTests {
    @Test func releasingBeforePagesAreReadyNeverCommitsWithoutAnAnimation() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        let original = fixture.selection.selectedDate, id = UUID()
        fixture.send(id, .began, -8)
        fixture.send(id, .changed, -80)
        fixture.send(id, .ended, -280)
        #expect(fixture.selection.selectedDate == original, "A cache miss must wait, not jump to the next week")
        #expect(fixture.view.rasterizationCount == 0, "Input handling must not render synchronously")
        for _ in 0..<100 {
            if fixture.selection.selectedDate != original { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(fixture.selection.selectedDate == original.addingTimeInterval(7 * 86400))
        #expect(fixture.view.moving && fixture.view.strip.animation(forKey: "week.settle") != nil)
        let motion = try #require(fixture.view.strip.animation(forKey: "week.settle") as? CABasicAnimation)
        #expect((motion.fromValue as? CGFloat) == 0, "A deferred release must start at the held frame")
        try await Task.sleep(for: .milliseconds(400))
        #expect(!fixture.view.moving && fixture.slide.drag == nil)
    }

    @Test func immediateReversalWithAMissingDeselectedPageKeepsThePresentedPosition() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        fixture.selection.selectedEventID = "selected-event"; fixture.configure()
        try await fixture.ready()
        fixture.slide.shift(1, selection: fixture.selection, state: LibraryState(), reduceMotion: false)
        // No configure/warm-up between navigation and the next input: a real
        // event can precede SwiftUI's next updateNSView. The old week is cached
        // with a selected card; reversing requires its deselected variant.
        try await Task.sleep(for: .milliseconds(45))
        let original = fixture.selection.selectedDate
        let presented = try #require(fixture.view.strip.presentation()).transform.m41
        let id = UUID()
        fixture.send(id, .began, 8)
        #expect(fixture.view.moving && !fixture.view.strip.isHidden)
        #expect(abs(fixture.view.strip.transform.m41 - presented) < 25,
                "Missing pages must not hide or snap the interrupted animation")
        fixture.send(id, .ended, 8, velocity: 1800)
        #expect(fixture.selection.selectedDate == original)
        for _ in 0..<100 {
            if fixture.selection.selectedDate != original { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(fixture.selection.selectedDate == original.addingTimeInterval(-7 * 86400))
        #expect(fixture.view.moving && fixture.view.strip.animation(forKey: "week.settle") != nil)
    }

    @Test func rapidButtonsCannotOutrunPagePreparationAndJump() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        try await fixture.ready()
        for offset in [1, 1, 1, -1, -1, -1, -1, -1, 1, 1, 1, 1] {
            let original = fixture.selection.selectedDate
            fixture.slide.shift(offset, selection: fixture.selection, state: LibraryState(), reduceMotion: false)
            for _ in 0..<100 {
                if fixture.selection.selectedDate != original { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(fixture.selection.selectedDate == original.addingTimeInterval(Double(offset) * 7 * 86400))
            #expect(fixture.view.moving && fixture.view.strip.animation(forKey: "week.settle") != nil)
            fixture.configure()
            // Deliberately start the next transition without waiting for a
            // rendering turn, including beyond the five-page cache horizon.
        }
    }

    @Test func cancelledPreparationCannotNavigateAfterTheViewIsDetached() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        let original = fixture.selection.selectedDate, id = UUID()
        fixture.send(id, .began, -280); fixture.send(id, .ended, -280)
        fixture.view.detach()
        try await Task.sleep(for: .milliseconds(100))
        #expect(fixture.selection.selectedDate == original && !fixture.view.moving && fixture.slide.drag == nil)
    }

    @Test func aNewGestureReplacesPendingInputAndCancellationDoesNotCommitIt() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        let original = fixture.selection.selectedDate, first = UUID(), second = UUID()
        fixture.send(first, .began, -280); fixture.send(first, .ended, -280)
        fixture.send(second, .began, 100); fixture.send(second, .cancelled, 100)
        fixture.send(first, .ended, -280)
        try await Task.sleep(for: .milliseconds(500))
        #expect(fixture.selection.selectedDate == original && fixture.slide.drag == nil && !fixture.view.moving)
    }

    @Test func changingAppearanceCancelsPendingInputWithoutLeavingThePagerWaiting() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        let original = fixture.selection.selectedDate, id = UUID()
        fixture.send(id, .began, -280); fixture.send(id, .ended, -280)
        fixture.configure(dark: true)
        try await Task.sleep(for: .milliseconds(150))
        #expect(fixture.selection.selectedDate == original && fixture.slide.drag == nil && !fixture.view.moving)
        #expect(fixture.view.isPrepared)
    }

    @Test func rapidAlternatingContactEventsKeepEveryCommittedWeekAnimated() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        fixture.selection.selectedEventID = "selected-event"; fixture.configure()
        try await fixture.ready()
        var commits = 0
        for distance in [-280.0, 140, -320, 260, 280, -300, -300, 220, -280, 280, 280, -280] {
            let original = fixture.selection.selectedDate, id = UUID()
            fixture.send(id, .began, distance / 20)
            fixture.send(id, .changed, distance)
            let reachedEndpointUnderFinger = abs(fixture.slide.translation) >= fixture.view.bounds.width
            fixture.send(id, .ended, distance, velocity: distance * 3)
            // Let only missing-page work finish, never wait for the animation
            // or the outer week prefetch before interrupting it again.
            for _ in 0..<100 {
                if fixture.slide.drag?.ready != false { break }
                try await Task.sleep(for: .milliseconds(5))
            }
            if fixture.selection.selectedDate != original {
                commits += 1
                #expect(reachedEndpointUnderFinger || (fixture.view.moving && fixture.view.strip.animation(forKey: "week.settle") != nil),
                        "Only a page already fully moved under the finger may finish without a remaining transition")
            }
            fixture.configure()
        }
        #expect(commits >= 4, "Exercise repeated commits as well as interrupted returns")
        try await Task.sleep(for: .milliseconds(450))
        #expect(fixture.slide.drag == nil && !fixture.view.moving)
    }

    @Test func releasingImmediatelyAfterRebasingUsesTheNewCoordinateSystem() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        try await fixture.ready()
        let view = fixture.view
        _ = view.begin(origin: fixture.selection, before: fixture.neighbor(-1), after: fixture.neighbor(1))
        view.move(to: -180); CATransaction.flush()
        view.settle(to: -800, velocity: -900, duration: 0.3) {}
        fixture.selection.shift(1, in: LibraryState())
        try await Task.sleep(for: .milliseconds(40))
        let resumed = try #require(view.begin(origin: fixture.selection, before: fixture.neighbor(-1), after: fixture.neighbor(1)))
        view.move(to: resumed - 20)
        // Release in the same run-loop turn, before the render server can
        // publish the new strip coordinate system to presentation().
        view.settle(to: 0, velocity: 400, duration: 0.24) {}
        let motion = try #require(view.strip.animation(forKey: "week.settle") as? CABasicAnimation)
        let from = try #require(motion.fromValue as? CGFloat)
        #expect(abs(from - (resumed - 20)) < 0.01)
    }

    @Test func successiveTransitionsPrepareTheNextWeekBeforeTheAnimationFinishes() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        try await fixture.ready()
        for _ in 0..<5 {
            let view = fixture.view
            #expect(view.begin(origin: fixture.selection, before: fixture.neighbor(-1), after: fixture.neighbor(1)) != nil)
            view.settle(to: -800, velocity: -1200, duration: 1) {}
            fixture.selection.shift(1, in: LibraryState()); fixture.configure()
            // A second swipe may start before the first transition has finished.
            for _ in 0..<20 {
                if view.isPrepared { break }
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(view.isPrepared, "The next gesture must not wait for the current animation to finish")
        }
    }

    @Test func minuteRefreshKeepsPreparedPagesAvailableForImmediateInput() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        try await fixture.ready()
        fixture.configure(minute: 2)
        #expect(fixture.view.begin(origin: fixture.selection, before: fixture.neighbor(-1), after: fixture.neighbor(1)) != nil)
    }

    @Test func temporarilyReattachingTheViewRestoresItsPreparationWithoutAnotherSwiftUIUpdate() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        try await fixture.ready()
        fixture.window.contentView = NSView()
        fixture.window.contentView = fixture.view
        fixture.window.setContentSize(NSSize(width: 900, height: 600))
        fixture.view.layoutSubtreeIfNeeded()
        try await fixture.ready()
    }

    @Test func neighboringWeeksStayInsideTheCanvasDuringDragAndSettlement() async throws {
        let fixture = Fixture(sidebarWidth: 160); defer { fixture.close() }
        try await fixture.ready()
        let view = fixture.view
        _ = view.begin(origin: fixture.selection, before: fixture.neighbor(-1), after: fixture.neighbor(1))
        func checkMargins(_ name: String) throws {
            let container = try #require(fixture.window.contentView)
            container.layoutSubtreeIfNeeded(); fixture.window.displayIfNeeded(); CATransaction.flush()
            let root = try #require(container.layer)
            let bitmap = try #require(CGContext(data: nil, width: 1120, height: 600, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            (root.presentation() ?? root).render(in: bitmap)
            let image = NSBitmapImageRep(cgImage: try #require(bitmap.makeImage()))
            // One sample can land on the antialiased seam between moving tiles.
            let interior = try [440, 560, 680].map { x in
                try #require(image.colorAt(x: x, y: 300)?.usingColorSpace(.deviceRGB)).redComponent
            }
            #expect(interior.contains { $0 < 0.5 }, "The moving page must actually be present in the captured frame")
            for x in [0, 80, 159, 960, 1040, 1119] {
                for y in [0, 150, 300, 599] {
                    let color = try #require(image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                    #expect(color.redComponent > 0.99 && color.greenComponent > 0.99 && color.blueComponent > 0.99,
                            "\(name): a neighboring week leaked into a sidebar at \(x), \(y)")
                }
            }
            if let output = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"] {
                try image.representation(using: .png, properties: [:])?.write(to:
                    URL(fileURLWithPath: output).appendingPathComponent("clipped-\(name).png"))
            }
        }
        for direction in [-1.0, 1.0] {
            view.move(to: direction * 240); CATransaction.flush()
            try await Task.sleep(for: .milliseconds(30))
            try checkMargins("drag-\(direction)")
            view.settle(to: direction * 800, velocity: direction * 1200, duration: 0.3) {}
            try await Task.sleep(for: .milliseconds(70))
            try checkMargins("settle-\(direction)")
            view.stop()
            _ = view.begin(origin: fixture.selection, before: fixture.neighbor(-1), after: fixture.neighbor(1))
        }
    }

    @Test func compositorSettlesWhileTheMainThreadIsBusyWithoutRenderingAgain() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        try await fixture.ready()
        let view = fixture.view, selection = fixture.selection
        let renders = view.rasterizationCount
        #expect(view.begin(origin: selection, before: fixture.neighbor(-1), after: fixture.neighbor(1)) == 0)
        view.move(to: -120); CATransaction.flush()
        view.needsLayout = true; view.layoutSubtreeIfNeeded()
        #expect(view.strip.frame.minX == -120, "Live content layout must not counteract the layer translation")
        try await Task.sleep(for: .milliseconds(20))
        var finished = false
        view.settle(to: -800, velocity: -1200, duration: 0.3) { finished = true; view.stop() }
        let before = try #require(view.strip.presentation()).transform.m41
        Thread.sleep(forTimeInterval: 0.08) // Simulate a live week/inspector rebuild.
        CATransaction.flush()
        let after = try #require(view.strip.presentation()).transform.m41
        #expect(after < before - 30 && after > -800)
        #expect(view.rasterizationCount == renders)
        for _ in 0..<80 {
            if finished { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(finished && !view.moving)
    }

    @Test func grabbingASettlingPageRebasesItsPresentationWithoutSnapping() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        try await fixture.ready()
        let view = fixture.view, selection = fixture.selection
        _ = view.begin(origin: selection, before: fixture.neighbor(-1), after: fixture.neighbor(1))
        view.move(to: -180); CATransaction.flush()
        var staleCompletion = false
        view.settle(to: -800, velocity: -900, duration: 0.3) { staleCompletion = true }
        selection.shift(1, in: LibraryState())
        try await Task.sleep(for: .milliseconds(60))
        CATransaction.flush()
        let shown = try #require(view.strip.presentation()).transform.m41
        let resumed = try #require(view.begin(origin: selection, before: fixture.neighbor(-1), after: fixture.neighbor(1)))
        #expect(abs(resumed - (shown + 800)) < 20)
        #expect(resumed > 0 && resumed < 800)
        view.move(to: resumed + 12)
        #expect(abs(view.strip.transform.m41 - resumed - 12) < 0.01)
        try await Task.sleep(for: .milliseconds(350))
        #expect(!staleCompletion && view.moving)
    }

    @Test func coldInputDoesNotRasterizeAndCacheChangesWaitUntilTheGestureEnds() async throws {
        let fixture = Fixture(); defer { fixture.close() }
        let view = fixture.view, selection = fixture.selection
        #expect(view.begin(origin: selection, before: fixture.neighbor(-1), after: fixture.neighbor(1)) == nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(view.rasterizationCount == 0)
        view.stop(); try await fixture.ready()
        _ = view.begin(origin: selection, before: fixture.neighbor(-1), after: fixture.neighbor(1))
        let renders = view.rasterizationCount
        fixture.configure(minute: 2)
        view.move(to: -100)
        try await Task.sleep(for: .milliseconds(50))
        #expect(view.rasterizationCount == renders && view.moving)
        view.stop()
        for _ in 0..<100 {
            if view.rasterizationCount > renders { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await fixture.ready()
        #expect(view.rasterizationCount > renders && view.cachedPageCount <= 5)
        view.detach()
        try await Task.sleep(for: .milliseconds(30))
        #expect(view.cachedPageCount == 0 && !view.moving)
    }

    @MainActor private final class Fixture {
        let window: NSWindow
        let view = WeekMotionView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let selection = ScheduleSelection()
        let slide = ScheduleWeekSlide()
        init(sidebarWidth: CGFloat = 0) {
            _ = NSApplication.shared
            slide.surface = view; view.slide = slide
            let size = NSRect(x: 0, y: 0, width: view.bounds.width + sidebarWidth * 2, height: view.bounds.height)
            window = NSWindow(contentRect: size, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            if sidebarWidth > 0 {
                let container = NSView(frame: size); container.wantsLayer = true
                container.layer?.backgroundColor = NSColor.white.cgColor
                view.setFrameOrigin(NSPoint(x: sidebarWidth, y: 0)); container.addSubview(view)
                window.contentView = container
            } else { window.contentView = view }
            window.orderFront(nil)
            view.layoutSubtreeIfNeeded(); configure()
        }
        func configure(minute: Int = 1, dark: Bool = false) {
            let color = TeachshelfCore.RGBColor(hex: "#3B72B8")!
            view.configure(context: WeekMotionView.Context(state: LibraryState(), source: color, ink: color,
                dark: dark, contrast: false, adjusting: false, reduceMotion: false, minute: minute), selection: selection) { _, size, scale in
                guard let bitmap = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale),
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
                bitmap.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.7, alpha: 1))
                bitmap.fill(CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height))
                return bitmap.makeImage()
            }
        }
        func neighbor(_ offset: Int) -> ScheduleSelection {
            let value = selection.copyForWeekTransition(); value.shift(offset, in: LibraryState()); return value
        }
        func send(_ id: UUID, _ phase: WeekSwipeGesture.Phase, _ translation: CGFloat, velocity: Double = 0) {
            slide.receive(WeekSwipeGesture(id: id, phase: phase, translation: translation, velocity: velocity),
                width: view.bounds.width, selection: selection, state: LibraryState(), reduceMotion: false)
        }
        func ready() async throws {
            for _ in 0..<100 {
                if view.isPrepared && view.cachedPageCount == 5 { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(view.isPrepared && view.cachedPageCount == 5)
        }
        func close() { view.detach(); window.close() }
    }
}
