import AppKit
import QuartzCore
import Testing
@testable import Teachshelf

@Suite(.serialized)
@MainActor struct DayNightButtonTests {
    @Test func activationSubmitsOrbMotionBeforeCallingThePreferenceOwner() throws {
        let (window, button) = makeButton()
        defer { window.close() }
        window.orderFront(nil)
        CATransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        let orb = try orb(in: button)
        var requests: [String] = []
        button.selectMode = { mode in
            requests.append(mode)
            // No SwiftUI update or run-loop turn has occurred since activation.
            #expect(orb.position.x == 200)
            #expect(button.accessibilityValue() as? String == "深色")
            #expect(orb.animation(forKey: "appearance.position.x") != nil)
            let before = orb.presentation()?.position.x ?? 50
            Thread.sleep(forTimeInterval: 0.12)
            CATransaction.flush()
            let after = orb.presentation()?.position.x ?? 50
            #expect(after > before + 10)
        }
        button.performClick(nil)
        #expect(requests == ["dark"])
    }

    @Test func consecutiveActivationsDoNotWaitForAnExternalViewRefresh() throws {
        let (window, button) = makeButton()
        defer { window.close() }
        let orb = try orb(in: button)
        var requests: [String] = []
        button.selectMode = { requests.append($0) }
        button.performClick(nil)
        button.performClick(nil)
        button.performClick(nil)
        #expect(requests == ["dark", "light", "dark"])
        #expect(orb.position.x == 200)
        let started = try #require(orb.animation(forKey: "appearance.position.x")).beginTime
        button.configure(isDark: true, selectedMode: "dark", animates: true, enabled: true)
        #expect(orb.animation(forKey: "appearance.position.x")?.beginTime == started)
        // A failed save or a choice in settings can still roll the optimistic UI back.
        button.configure(isDark: false, selectedMode: "light", animates: true, enabled: true)
        #expect(orb.position.x == 50)
        #expect(button.accessibilityValue() as? String == "浅色")
    }

    @Test func disabledAndReducedMotionControlsPreserveTheOwnersTarget() throws {
        let (window, button) = makeButton()
        defer { window.close() }
        let orb = try orb(in: button)
        var requests: [String] = []
        button.selectMode = { requests.append($0) }
        button.configure(isDark: false, selectedMode: "light", animates: false, enabled: false)
        button.performClick(nil)
        #expect(!button.accessibilityPerformPress())
        #expect(requests.isEmpty)
        #expect(orb.position.x == 50)
        button.configure(isDark: false, selectedMode: "light", animates: false, enabled: true)
        button.performClick(nil)
        #expect(requests == ["dark"])
        #expect(orb.position.x == 200)
        #expect(orb.animation(forKey: "appearance.position.x") == nil)
        // A context-menu/system preference remains authoritative after activation.
        button.configure(isDark: false, selectedMode: "light", animates: false, enabled: true)
        #expect(orb.position.x == 50)
        #expect(button.accessibilityValue() as? String == "浅色")
    }

    @Test func nativeMenuKeepsExplicitAndSystemChoicesInSync() throws {
        let (window, button) = makeButton()
        defer { window.close() }
        let menu = try #require(button.menu)
        var requests: [String] = []
        button.selectMode = { requests.append($0) }
        menu.performActionForItem(at: 3)
        #expect(requests == ["dark"])
        #expect(try orb(in: button).position.x == 200)
        #expect(menu.item(at: 3)?.state == .on)
        menu.performActionForItem(at: 0)
        #expect(requests == ["dark", "system"])
        #expect(menu.item(at: 0)?.state == .on)
        button.configure(isDark: false, selectedMode: "system", animates: false, enabled: false)
        #expect(menu.item(at: 0)?.state == .on)
        #expect(menu.items.filter { !$0.isSeparatorItem }.allSatisfy { !$0.isEnabled })
        #expect(!button.accessibilityPerformShowMenu())
    }

    @Test func accessibleActivationUsesTheSameImmediatePathAndArtworkDoesNotInterceptClicks() throws {
        let (window, button) = makeButton()
        defer { window.close() }
        var requests: [String] = []
        button.selectMode = { requests.append($0) }
        #expect(button.artwork.hitTest(NSPoint(x: 20, y: 20)) == nil)
        #expect(button.accessibilityLabel() == "日夜外观切换")
        #expect(button.accessibilityRole() == .button)
        #expect(button.accessibilityIdentifier() == "workspace.appearance")
        #expect(button.accessibilityPerformPress())
        #expect(requests == ["dark"])
        #expect(try orb(in: button).position.x == 200)
    }

    private func makeButton() -> (NSWindow, DayNightButtonView) {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 250, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let button = DayNightButtonView()
        window.contentView = button
        button.configure(isDark: false, selectedMode: "light", animates: true, enabled: true)
        button.layoutSubtreeIfNeeded()
        return (window, button)
    }
    private func orb(in button: DayNightButtonView) throws -> CALayer {
        func find(_ layer: CALayer) -> CALayer? {
            if layer.name == "orb" { return layer }
            return (layer.sublayers ?? []).lazy.compactMap(find).first
        }
        let root = try #require(button.artwork.layer)
        return try #require(find(root))
    }
}
