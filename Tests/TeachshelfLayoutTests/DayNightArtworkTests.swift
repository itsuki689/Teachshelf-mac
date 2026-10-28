import AppKit
import QuartzCore
import Testing
@testable import Teachshelf

@Suite(.serialized)
@MainActor struct DayNightArtworkTests {
    @Test func themeChangesUseCompositorAnimationsAndUnrelatedUpdatesDoNotRestartThem() throws {
        let (window, view) = makeWindow()
        defer { window.close() }
        view.update(isDark: false, animates: true)
        let orb = try layer("orb", in: view)
        #expect(orb.position.x == 50)
        #expect(orb.animationKeys()?.isEmpty != false)
        view.update(isDark: true, animates: true)
        let motion = try #require(orb.animation(forKey: "appearance.position.x") as? CABasicAnimation)
        #expect(motion.fromValue as? Double == 50)
        #expect(motion.toValue as? Double == 200)
        #expect(motion.duration == 0.65)
        #expect(orb.position.x == 200)
        view.update(isDark: true, animates: true)
        view.layoutSubtreeIfNeeded()
        let unchanged = try #require(orb.animation(forKey: "appearance.position.x"))
        #expect(unchanged.beginTime == motion.beginTime)
        #expect(unchanged.duration == motion.duration)
        #expect(try layer("craters", in: view).animation(forKey: "ambient.drift")?.repeatCount == .infinity)
    }

    @Test func reversalStartsAtTheVisibleOrbAndContinuesWithoutMainRunLoopTicks() throws {
        let (window, view) = makeWindow()
        defer { window.close() }
        view.update(isDark: false, animates: true)
        window.orderFront(nil)
        CATransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        view.update(isDark: true, animates: true)
        CATransaction.flush()
        let orb = try layer("orb", in: view)
        RunLoop.main.run(until: Date().addingTimeInterval(0.08))
        let before = try #require(orb.presentation()?.position.x)
        // Simulate native appearance/layout work occupying the main thread.
        Thread.sleep(forTimeInterval: 0.12)
        CATransaction.flush() // Invalidate the client-side presentation snapshot.
        let after = try #require(orb.presentation()?.position.x)
        #expect(after > before + 10)
        #expect(after < 205)
        view.update(isDark: false, animates: true)
        let reverse = try #require(orb.animation(forKey: "appearance.position.x") as? CABasicAnimation)
        let from = try #require(reverse.fromValue as? Double)
        #expect(abs(from - after) < 5)
        #expect(reverse.toValue as? Double == 50)
        #expect(orb.position.x == 50)
    }

    @Test func reducedMotionAndDetachmentStopMovementAndApplyTheLatestTarget() throws {
        let (window, view) = makeWindow()
        defer { window.close() }
        view.update(isDark: false, animates: true)
        view.update(isDark: true, animates: true)
        view.update(isDark: true, animates: false)
        let orb = try layer("orb", in: view)
        #expect(orb.animation(forKey: "appearance.position.x") == nil)
        #expect(orb.position.x == 200)
        #expect(view.layer?.sublayers?.first?.speed == 0)
        view.update(isDark: false, animates: false)
        #expect(orb.position.x == 50)
        #expect(try layer("moon", in: view).position.x == 124)
        view.update(isDark: false, animates: true)
        #expect(view.layer?.sublayers?.first?.speed == 1)
        view.update(isDark: true, animates: true)
        view.removeFromSuperview()
        #expect(view.layer?.sublayers?.first?.speed == 0)
        #expect(orb.animation(forKey: "appearance.position.x") == nil)
        window.contentView = view
        #expect(view.layer?.sublayers?.first?.speed == 1)
        #expect(orb.position.x == 200)
    }

    @Test func artworkKeepsItsTexturesAndLayerTreeAcrossThemeChangesAndResizing() throws {
        let (window, view) = makeWindow()
        defer { window.close() }
        view.update(isDark: false, animates: false)
        let root = try #require(view.layer)
        let layers = descendants(root)
        let textures = layers.compactMap { $0.contents }.map { $0 as! CGImage }
        #expect(textures.count == 12) // Sun, moon, nine craters, rim.
        #expect(textures.allSatisfy { $0.width > 0 && $0.height > 0 })
        for width in [72.0, 100.0, 250.0] {
            view.frame.size = NSSize(width: width, height: width * 0.4)
            view.layout()
            for dark in [true, false, true] { view.update(isDark: dark, animates: false) }
            #expect(descendants(root).map(ObjectIdentifier.init) == layers.map(ObjectIdentifier.init))
            #expect(abs((view.layer?.sublayers?.first?.frame.width ?? 0) - width) < 0.01)
            #expect(zip(layers.compactMap { $0.contents }.map { $0 as! CGImage }, textures).allSatisfy { $0 === $1 })
        }
    }

    private func makeWindow() -> (NSWindow, DayNightArtworkView) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 250, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = DayNightArtworkView()
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return (window, view)
    }
    private func layer(_ name: String, in view: NSView) throws -> CALayer {
        let root = try #require(view.layer)
        return try #require(descendants(root).first { $0.name == name })
    }
    private func descendants(_ layer: CALayer) -> [CALayer] {
        [layer] + (layer.sublayers ?? []).flatMap(descendants)
    }
}
