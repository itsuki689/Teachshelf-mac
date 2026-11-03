import AppKit
import QuartzCore
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct ToolbarImportButtonTests {
    @Test func realToolbarStartsMotionBeforeOpeningANativeSheetAndKeepsMoving() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let button = try #require(fixture.button)
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 80),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        defer { fixture.window.endSheet(panel); panel.close() }
        CATransaction.flush()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        var motionPresentAtActivation = false
        var before: CGFloat = 0, after: CGFloat = 0
        button.activate = {
            motionPresentAtActivation = button.arrows.animation(forKey: ToolbarImportButtonView.animationKey) != nil
            fixture.window.beginSheet(panel, completionHandler: nil)
            before = button.arrows.presentation()?.transform.m42 ?? 0
            // The file panel can do native work without a SwiftUI render pass.
            Thread.sleep(forTimeInterval: 0.08)
            CATransaction.flush()
            after = button.arrows.presentation()?.transform.m42 ?? 0
        }
        #expect(button.accessibilityPerformPress())
        #expect(motionPresentAtActivation)
        #expect(fixture.window.attachedSheet === panel)
        #expect(after > before + 1 && after < 16)
        let started = try #require(button.arrows.animation(forKey: ToolbarImportButtonView.animationKey)).beginTime
        button.configure(animates: true, enabled: true)
        #expect(button.arrows.animation(forKey: ToolbarImportButtonView.animationKey)?.beginTime == started)
        fixture.window.endSheet(panel)
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        CATransaction.flush()
        #expect(fixture.window.attachedSheet == nil)
        #expect(abs(try #require(button.arrows.presentation()).transform.m42) < 0.1)
        #expect(button.arrows.transform.m42 == 0)
    }

    @Test func laterClicksAnimateAgainAndRemovingTheToolbarStopsMotion() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let button = try #require(fixture.button)
        var activations = 0
        button.activate = { activations += 1 }
        button.performClick(nil)
        let first = try #require(button.arrows.animation(forKey: ToolbarImportButtonView.animationKey)).beginTime
        RunLoop.main.run(until: Date().addingTimeInterval(0.45))
        CATransaction.flush()
        // Core Animation may retain a completed client-side descriptor; the visible arrow must reset.
        #expect(abs(try #require(button.arrows.presentation()).transform.m42) < 0.1)
        #expect(button.accessibilityPerformPress())
        let second = try #require(button.arrows.animation(forKey: ToolbarImportButtonView.animationKey)).beginTime
        #expect(activations == 2 && second > first)
        fixture.window.toolbar = nil
        button.removeFromSuperview()
        #expect(button.arrows.animation(forKey: ToolbarImportButtonView.animationKey) == nil)
    }

    @Test func reducedMotionAndDisabledControlsPreserveAccessibilityWithoutAnimating() throws {
        let fixture = try Fixture()
        defer { fixture.close() }
        let button = try #require(fixture.button)
        var activations = 0
        button.configure(animates: false, enabled: true)
        button.activate = { activations += 1 }
        #expect(button.accessibilityRole() == .button)
        #expect(button.accessibilityLabel() == "导入资料")
        #expect(button.accessibilityIdentifier() == "workspace.import")
        #expect(button.accessibilityPerformPress())
        #expect(activations == 1)
        #expect(button.arrows.animation(forKey: ToolbarImportButtonView.animationKey) == nil)
        button.configure(animates: true, enabled: false)
        button.performClick(nil)
        #expect(!button.accessibilityPerformPress() && activations == 1)
        button.configure(animates: true, enabled: true)
        #expect(button.accessibilityPerformPress())
        #expect(button.arrows.animation(forKey: ToolbarImportButtonView.animationKey) != nil)
        button.configure(animates: false, enabled: true)
        #expect(button.arrows.animation(forKey: ToolbarImportButtonView.animationKey) == nil)
    }

    @MainActor private final class Fixture: NSObject, NSToolbarDelegate {
        let root: URL
        let store: AppStore
        let window: NSWindow
        let host: NSView
        let itemID = NSToolbarItem.Identifier("import-regression")
        var button: ToolbarImportButtonView? {
            @MainActor func find(_ view: NSView) -> ToolbarImportButtonView? {
                if let button = view as? ToolbarImportButtonView { return button }
                for child in view.subviews { if let button = find(child) { return button } }
                return nil
            }
            return find(host)
        }

        init(title: String = "Native toolbar import regression") throws {
            _ = NSApplication.shared
            root = FileManager.default.temporaryDirectory.appendingPathComponent("toolbar-import-\(UUID())")
            let repo = try LibraryRepository(root: root)
            store = AppStore(repository: repo, remembersLocation: false)
            host = NSHostingView(rootView: WorkspaceToolbarActions().appTheme().environmentObject(store))
            host.frame = NSRect(x: 0, y: 0, width: 144, height: 36)
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 300),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.title = title
            super.init()
            let toolbar = NSToolbar(identifier: "import-regression")
            toolbar.delegate = self
            toolbar.displayMode = .iconOnly
            window.toolbar = toolbar
            window.makeKeyAndOrderFront(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            host.layoutSubtreeIfNeeded()
        }
        func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [itemID] }
        func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { [itemID] }
        func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
            let item = NSToolbarItem(itemIdentifier: identifier)
            item.view = host
            return item
        }
        func close() {
            store.materialImport.cancel()
            window.close()
            try? FileManager.default.removeItem(at: root)
        }
    }
}
