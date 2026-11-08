import AppKit
import QuartzCore
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ScheduleWeekSurfaceTests {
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
        view.stop(); try await fixture.ready()
        #expect(view.rasterizationCount > renders && view.cachedPageCount <= 5)
        view.detach()
        try await Task.sleep(for: .milliseconds(30))
        #expect(view.cachedPageCount == 0 && !view.moving)
    }

    @MainActor private final class Fixture {
        let window: NSWindow
        let view = WeekMotionView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        let selection = ScheduleSelection()
        init() {
            _ = NSApplication.shared
            window = NSWindow(contentRect: view.bounds, styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.contentView = view; window.orderFront(nil)
            view.layoutSubtreeIfNeeded(); configure()
        }
        func configure(minute: Int = 1) {
            let color = TeachshelfCore.RGBColor(hex: "#3B72B8")!
            view.configure(context: WeekMotionView.Context(state: LibraryState(), source: color, ink: color,
                dark: false, contrast: false, adjusting: false, reduceMotion: false, minute: minute), selection: selection) { _, size, scale in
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
