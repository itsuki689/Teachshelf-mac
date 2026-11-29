import AppKit
import SwiftUI
import UserNotifications
import Testing
import TeachshelfCore
@testable import Teachshelf

@MainActor final class FakeReminderNotifications: ReminderNotificationClient {
    var permission: UNAuthorizationStatus = .authorized
    var values: [String: ReminderNotification] = [:]
    var added = 0
    var requested = 0
    var fail = false
    func authorization() async -> UNAuthorizationStatus { permission }
    func requestAuthorization() async throws -> Bool { requested += 1; permission = .authorized; return true }
    func pending() async -> [String: String] { values.mapValues(\.signature) }
    func remove(_ ids: [String]) { for id in ids { values.removeValue(forKey: id) } }
    func add(_ notification: ReminderNotification) async throws {
        if fail { throw CocoaError(.fileWriteUnknown) }
        values[notification.id] = notification; added += 1
    }
}

@Suite(.serialized) @MainActor final class ReminderControllerTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("ReminderController-\(UUID())")
    deinit { try? FileManager.default.removeItem(at: root) }
    func store() throws -> AppStore { AppStore(repository: try LibraryRepository(root: root), remembersLocation: false) }

    @Test func editsCancelStaleNotificationsAndUnchangedRulesDoNotDuplicate() async throws {
        let store = try store(), client = FakeReminderNotifications()
        var plan = StudyTask(title: "稍后开始", startsAt: Date().addingTimeInterval(7200), isAllDay: false)
        try store.repository.savePlan(plan); store.reload()
        let controller = ReminderController(store: store, client: client, startAutomatically: false)
        await controller.refresh()
        #expect(client.values.count == 2 && client.added == 2)
        await controller.refresh()
        #expect(client.added == 2)
        let oldIDs = Set(client.values.keys)
        plan.startsAt = plan.startsAt.addingTimeInterval(3600); plan.title = "已改期"
        try store.repository.savePlan(plan); store.reload(); await controller.refresh()
        #expect(client.values.count == 2 && client.values.values.allSatisfy { $0.title == "已改期" })
        #expect(oldIDs.isDisjoint(with: client.values.keys))
        try store.repository.setTaskCompleted(id: plan.id, completed: true); store.reload(); await controller.refresh()
        #expect(client.values.isEmpty)
    }

    @Test func disablingAndSwitchingLibrariesRemoveOldPendingRequests() async throws {
        let store = try store(), client = FakeReminderNotifications()
        try store.repository.savePlan(StudyTask(title: "旧库", startsAt: Date().addingTimeInterval(7200), isAllDay: false)); store.reload()
        let controller = ReminderController(store: store, client: client, startAutomatically: false)
        await controller.refresh(); #expect(client.values.count == 2)
        try store.repository.setRemindersEnabled(false); store.reload(); await controller.refresh()
        #expect(client.values.isEmpty)
        try store.repository.setRemindersEnabled(true); store.reload(); await controller.refresh()
        #expect(client.values.count == 2)
        store.repository = try LibraryRepository(root: root.appendingPathComponent("other")); store.reload()
        await controller.refresh(); #expect(client.values.isEmpty)
    }

    @Test func authorizationAndNotificationFailuresAreVisibleAndRetryable() async throws {
        let store = try store(), client = FakeReminderNotifications()
        try store.repository.savePlan(StudyTask(title: "授权", startsAt: Date().addingTimeInterval(7200), isAllDay: false)); store.reload()
        client.permission = .denied
        let controller = ReminderController(store: store, client: client, startAutomatically: false)
        await controller.refresh(); #expect(client.values.isEmpty && !controller.authorized)
        client.permission = .notDetermined; client.fail = true
        await controller.refresh(); #expect(client.requested == 1 && controller.status.contains("错误"))
        client.fail = false
        await controller.refresh(); #expect(client.values.count == 2 && client.requested == 1)
    }

    @Test func pythonKeyIsDurableAndEditResetsIt() async throws {
        let store = try store(), client = FakeReminderNotifications()
        var rule = ReminderRule(name: "脚本", kind: .python)
        rule.pythonSource = "print('{\"trigger\":true,\"key\":\"event\"}')"
        try store.repository.saveReminder(rule); store.reload()
        let controller = ReminderController(store: store, client: client, startAutomatically: false)
        await controller.refresh(); #expect(client.added == 1)
        let restarted = ReminderController(store: store, client: client, startAutomatically: false)
        await restarted.refresh(); #expect(client.added == 1)
        rule.title = "更改通知内容"; try store.repository.saveReminder(rule); store.reload()
        await restarted.refresh(now: Date().addingTimeInterval(61)); #expect(client.added == 2)
    }

    @Test func sharedExecutorProtectsOpenReminderEditorAndRefreshesState() async throws {
        let store = try store(), service = ReminderMCPService(repository: store.repository)
        let rule = store.state.reminders.rules[0]
        let args: [String: Any] = ["library_id": service.libraryID, "expected_revision": try ReminderMCPService.revision(store.state.reminders),
            "id": rule.id.uuidString, "patch": ["minutes_before": 10]]
        store.editingReminderCounts[rule.id] = 1
        await #expect(throws: (any Error).self) { try await store.toolExecutor.call(name: "teachshelf_update_reminder", arguments: args) }
        store.editingReminderCounts = [:]
        _ = try await store.toolExecutor.call(name: "teachshelf_update_reminder", arguments: args)
        #expect(store.state.reminders.rules[0].minutesBefore == 10)
        #expect(!store.canUndoPlanChange)
        store.navigate(to: .reminders); #expect(store.title == "提醒")
        store.goBack(); #expect(store.navigation == .all)
    }

    @Test func reminderWorkspaceAndPythonEditorFitNativeWindows() async throws {
        _ = NSApplication.shared
        let store = try store(), client = FakeReminderNotifications()
        let controller = ReminderController(store: store, client: client, startAutomatically: false)
        store.reminderController = controller; store.navigate(to: .reminders)
        let host = NSHostingView(rootView: ContentView().appTheme().environmentObject(store))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1020, height: 680), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = host
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(180)); host.layoutSubtreeIfNeeded()
        #expect(host.fittingSize.width == 1020 && host.fittingSize.height == 680)
        if let path = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"], let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path).appendingPathComponent("reminders.png"))
        }
        var python = ReminderRule(name: "Python", kind: .python); python.pythonSource = ReminderRule.examplePython
        let editor = NSHostingView(rootView: ReminderEditor(rule: python).appTheme().environmentObject(store))
        #expect(editor.fittingSize.width == 720 && editor.fittingSize.height == 700)
        window.contentView = editor; window.setContentSize(editor.fittingSize)
        try await Task.sleep(for: .milliseconds(150)); editor.layoutSubtreeIfNeeded()
        if let path = ProcessInfo.processInfo.environment["TEACHSHELF_UI_QA"], let bitmap = editor.bitmapImageRepForCachingDisplay(in: editor.bounds) {
            editor.cacheDisplay(in: editor.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path).appendingPathComponent("reminder-python.png"))
        }
    }
}
