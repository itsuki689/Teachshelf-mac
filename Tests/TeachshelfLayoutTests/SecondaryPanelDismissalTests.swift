import AppKit
import SwiftUI
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor @Suite(.serialized) struct SecondaryPanelDismissalTests {
    private func window(_ size: NSSize) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: 200, y: 200), size: size),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        return window
    }

    private func click(in window: NSWindow, at point: NSPoint, type: NSEvent.EventType = .leftMouseDown) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: point), modifierFlags: [],
            timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    @Test func outsideClickCancelsOnlyAndIsConsumedWhileInsideOtherWindowsAndDisabledClicksPassThrough() async throws {
        let parent = window(NSSize(width: 900, height: 700)), sheet = window(NSSize(width: 400, height: 250))
        let other = window(NSSize(width: 100, height: 100))
        let observer = SecondaryPanelDismissalView()
        sheet.contentView = observer
        var cancellations = 0
        observer.onDismiss = { cancellations += 1 }
        parent.orderFront(nil); parent.beginSheet(sheet, completionHandler: nil)
        defer { parent.endSheet(sheet); sheet.close(); parent.close(); other.close() }
        try await Task.sleep(for: .milliseconds(180))
        let background = parent.convertPoint(toScreen: NSPoint(x: 15, y: 15))
        let inside = NSPoint(x: sheet.frame.midX, y: sheet.frame.midY)
        #expect(observer.handleMouseDown(try click(in: sheet, at: inside)) != nil)
        #expect(observer.handleMouseDown(try click(in: other, at: background)) != nil)
        #expect(observer.handleMouseDown(try click(in: parent, at: background, type: .rightMouseDown)) != nil)
        observer.isEnabled = false
        #expect(observer.handleMouseDown(try click(in: parent, at: background)) != nil)
        observer.isEnabled = true
        #expect(cancellations == 0)
        #expect(observer.handleMouseDown(try click(in: parent, at: background)) == nil)
        await Task.yield()
        #expect(cancellations == 1)
        // Also cover the installed event monitor, including its nil/consume path.
        NSApp.sendEvent(try click(in: parent, at: background))
        await Task.yield()
        #expect(cancellations == 2)
        observer.removeFromSuperview()
        NSApp.sendEvent(try click(in: parent, at: background))
        await Task.yield()
        #expect(cancellations == 2)
    }

    @Test func nestedSheetsAndChildDropdownsDoNotDismissTheirParent() async throws {
        let root = window(NSSize(width: 900, height: 700)), sheet = window(NSSize(width: 500, height: 400))
        let child = window(NSSize(width: 300, height: 200)), popup = window(NSSize(width: 100, height: 80))
        let parentObserver = SecondaryPanelDismissalView(), childObserver = SecondaryPanelDismissalView()
        sheet.contentView = parentObserver; child.contentView = childObserver
        var parentCancels = 0, childCancels = 0
        parentObserver.onDismiss = { parentCancels += 1 }; childObserver.onDismiss = { childCancels += 1 }
        root.orderFront(nil); root.beginSheet(sheet, completionHandler: nil)
        defer {
            sheet.endSheet(child); root.endSheet(sheet)
            sheet.removeChildWindow(popup)
            child.close(); popup.close(); sheet.close(); root.close()
        }
        try await Task.sleep(for: .milliseconds(150))
        let background = root.convertPoint(toScreen: NSPoint(x: 15, y: 15))
        popup.setFrameOrigin(background); sheet.addChildWindow(popup, ordered: .above); popup.orderFront(nil)
        let popupPoint = NSPoint(x: popup.frame.midX, y: popup.frame.midY)
        #expect(parentObserver.handleMouseDown(try click(in: popup, at: popupPoint)) != nil)
        #expect(parentObserver.handleMouseDown(try click(in: root, at: popupPoint)) != nil)
        popup.orderOut(nil); sheet.removeChildWindow(popup)
        sheet.beginSheet(child, completionHandler: nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(parentObserver.handleMouseDown(try click(in: root, at: background)) != nil)
        #expect(childObserver.handleMouseDown(try click(in: root, at: background)) == nil)
        await Task.yield()
        #expect(parentCancels == 0 && childCancels == 1)
    }

    @Test(arguments: [false, true]) func actualSwiftUIEditorDismissesWithoutSavingItsDraft(quickAdd: Bool) async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("outside-cancel-\(UUID())")
        defer { try? FileManager.default.removeItem(at: path) }
        let repository = try LibraryRepository(root: path)
        let store = AppStore(repository: repository, remembersLocation: false)
        let before = try Data(contentsOf: path.appendingPathComponent("library.json"))
        let presentation = Presentation()
        let parent = window(NSSize(width: 1000, height: 800))
        parent.contentView = NSHostingView(rootView: EditorFixture(presentation: presentation, store: store, quickAdd: quickAdd))
        parent.makeKeyAndOrderFront(nil)
        defer {
            if let sheet = parent.attachedSheet { parent.endSheet(sheet) }
            parent.close()
        }
        try await Task.sleep(for: .milliseconds(350))
        _ = try #require(parent.attachedSheet)
        NSApp.sendEvent(try click(in: parent, at: parent.convertPoint(toScreen: NSPoint(x: 15, y: 15))))
        try await Task.sleep(for: .milliseconds(350))
        #expect(!presentation.showsEditor)
        #expect(parent.attachedSheet == nil)
        #expect(repository.state.tasks.isEmpty)
        #expect(try Data(contentsOf: path.appendingPathComponent("library.json")) == before)
    }

    private final class Presentation: ObservableObject {
        @Published var showsEditor = true
    }

    private struct EditorFixture: View {
        @ObservedObject var presentation: Presentation
        let store: AppStore
        let quickAdd: Bool
        var body: some View {
            Color.clear.frame(width: 1000, height: 800)
                .sheet(isPresented: $presentation.showsEditor) {
                    Group {
                        if quickAdd {
                            ScheduleQuickAddSheet(interval: DateInterval(start: Date(), duration: 3000), courseID: nil, colorHex: "#A25789")
                        } else { TaskEditor(task: StudyTask(title: "未保存的计划草稿", isAllDay: false), isNew: true) }
                    }.environmentObject(store)
                }
        }
    }
}
