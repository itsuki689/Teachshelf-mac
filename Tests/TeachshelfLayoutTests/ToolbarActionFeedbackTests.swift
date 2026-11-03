import AppKit
import SwiftUI
import Testing
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ToolbarActionFeedbackTests {
    @Test func mountedFeedbackDrawsIntermediateFramesBeforeSlowPresentationAndCoalescesRepeatedClicks() throws {
        let feedback = ToolbarActionFeedback(), frames = RotationFrames()
        let (window, host) = makeHost(feedback: feedback, frames: frames)
        defer { feedback.cancel(); window.close() }
        try waitUntil { frames.values.contains(0) }
        var presentations = 0, framesWhenPresented: [Double] = []
        feedback.start(reduceMotion: false) {
            presentations += 1
            framesWhenPresented = frames.values
            // Model constructing a slow WebKit sheet. Its work must start only
            // after the feedback has already produced visible intermediate frames.
            Thread.sleep(forTimeInterval: 0.1)
        }
        feedback.start(reduceMotion: false) { presentations += 100 }
        #expect(presentations == 0)
        try waitUntil { presentations > 0 }
        #expect(presentations == 1)
        #expect(feedback.progress == 1)
        #expect(framesWhenPresented.contains { $0 > 0 && $0 < 360 })
        #expect(host.bounds.size == NSSize(width: 120, height: 80))
    }

    @Test func cancelingAndRequestingAgainCannotPresentTheOldRequestFromItsAnimationCompletion() throws {
        let feedback = ToolbarActionFeedback(), frames = RotationFrames()
        let (window, _) = makeHost(feedback: feedback, frames: frames)
        defer { feedback.cancel(); window.close() }
        try waitUntil { frames.values.contains(0) }
        var oldPresentations = 0, newPresentations = 0
        feedback.start(reduceMotion: false) { oldPresentations += 1 }
        try waitUntil { frames.values.contains { $0 > 0 && $0 < 360 } }
        feedback.cancel()
        feedback.start(reduceMotion: false) { newPresentations += 1 }
        feedback.start(reduceMotion: false) { newPresentations += 100 }
        try waitUntil { newPresentations > 0 }
        #expect(oldPresentations == 0)
        #expect(newPresentations == 1)
        #expect(feedback.progress == 2)
        #expect(frames.values.contains { $0 > 360 && $0 < 720 })
    }

    @Test func reducedMotionPresentsSynchronouslyWithoutWaitingForAHostOrChangingProgress() {
        let feedback = ToolbarActionFeedback()
        var presentations = 0
        feedback.start(reduceMotion: true) { presentations += 1 }
        #expect(presentations == 1)
        #expect(feedback.progress == 0)
        feedback.cancel()
        #expect(presentations == 1)
    }

    @Test func importPanelOpensImmediatelyWhileItsArrowAnimatesAndDoesNotOpenAgainAtCompletion() throws {
        _ = NSApplication.shared
        let feedback = ToolbarActionFeedback()
        let host = NSHostingView(rootView: ImportArtwork(feedback: feedback))
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 120, height: 80),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host
        window.title = "Import animation regression"; window.orderFrontRegardless()
        defer { feedback.cancel(); window.close() }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        var presentations = 0
        for click in 1...2 {
            let before = try pixels(in: host)
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 50),
                                styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            defer { window.endSheet(panel); panel.close() }
            feedback.start(reduceMotion: false, timing: .immediate) {
                presentations += 1
                window.beginSheet(panel, completionHandler: nil)
            }
            #expect(presentations == click)
            #expect(window.attachedSheet === panel)
            feedback.start(reduceMotion: false, timing: .immediate) { presentations += 100 }
            #expect(presentations == click)
            try waitUntil { try self.pixels(in: host) != before }
            #expect(window.attachedSheet === panel)
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            #expect(presentations == click)
            #expect(feedback.progress == Double(click))
        }
    }

    private func makeHost(feedback: ToolbarActionFeedback, frames: RotationFrames) -> (NSWindow, NSHostingView<FeedbackArtwork>) {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: FeedbackArtwork(feedback: feedback, frames: frames))
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 120, height: 80),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = "Toolbar feedback regression"
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        return (window, host)
    }

    private func waitUntil(_ predicate: () throws -> Bool) throws {
        let deadline = Date().addingTimeInterval(3)
        while try !predicate(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        try #require(try predicate(), "The mounted SwiftUI host did not deliver the expected animation event.")
    }

    private func pixels(in host: NSView) throws -> Data {
        host.layoutSubtreeIfNeeded(); host.displayIfNeeded()
        let image = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        return Data(bytes: try #require(image.bitmapData), count: image.bytesPerRow * image.pixelsHigh)
    }

    private struct ImportArtwork: View {
        @ObservedObject var feedback: ToolbarActionFeedback
        var body: some View {
            ToolbarImportArtwork(phase: feedback.progress).foregroundStyle(.black)
                .frame(width: 120, height: 80).background(.white)
        }
    }

    private struct FeedbackArtwork: View {
        @ObservedObject var feedback: ToolbarActionFeedback
        let frames: RotationFrames

        var body: some View {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 28))
                .modifier(RotationProbe(angle: feedback.progress * 360, frames: frames))
                .frame(width: 120, height: 80)
        }
    }

    private struct RotationProbe: GeometryEffect {
        var angle: Double
        let frames: RotationFrames
        var animatableData: Double {
            get { angle }
            set { angle = newValue }
        }

        func effectValue(size: CGSize) -> ProjectionTransform {
            frames.record(angle)
            return ProjectionTransform(CGAffineTransform(translationX: size.width / 2, y: size.height / 2)
                .rotated(by: angle * .pi / 180)
                .translatedBy(x: -size.width / 2, y: -size.height / 2))
        }
    }

    private final class RotationFrames: @unchecked Sendable {
        private let lock = NSLock()
        private var recorded: [Double] = []
        var values: [Double] { lock.lock(); defer { lock.unlock() }; return recorded }
        func record(_ angle: Double) { lock.lock(); recorded.append(angle); lock.unlock() }
    }
}
