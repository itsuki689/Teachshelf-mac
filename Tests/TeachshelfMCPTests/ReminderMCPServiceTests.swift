import Foundation
import Testing
@testable import TeachshelfCore

@Suite final class ReminderMCPServiceTests {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("MCPReminders-\(UUID())")
    deinit { try? FileManager.default.removeItem(at: root) }
    func service() throws -> ReminderMCPService { ReminderMCPService(repository: try LibraryRepository(root: root)) }
    func guards(_ s: ReminderMCPService) throws -> [String: Any] {
        ["library_id": s.libraryID, "expected_revision": try ReminderMCPService.revision(s.repository.state.reminders)]
    }
    @Test func createEditReadDisableAndDeleteAreDurableAndGuarded() throws {
        let s = try service(), id = UUID()
        var args = try guards(s)
        args["request_id"] = id.uuidString
        args["fields"] = ["name": "脚本提醒", "kind": "python", "enabled": false, "python_source": "print('{\"trigger\":false}')"]
        let created = try s.call(name: "teachshelf_create_reminder", arguments: args)
        #expect(created["changed"] as? Bool == true)
        #expect(throws: (any Error).self) { try s.call(name: "teachshelf_create_reminder", arguments: args) }
        args = try guards(s); args["id"] = id.uuidString; args["patch"] = ["name": "已修改", "check_interval_seconds": 300]
        _ = try s.call(name: "teachshelf_update_reminder", arguments: args)
        let get = try s.call(name: "teachshelf_get_reminder", arguments: ["id": id.uuidString])
        let rule = get["reminder"] as! [String: Any]
        #expect(rule["name"] as? String == "已修改")
        #expect(rule["python_source"] as? String == "print('{\"trigger\":false}')")
        #expect(rule["enabled"] as? Bool == false)
        #expect(throws: (any Error).self) { try s.call(name: "teachshelf_update_reminder", arguments: args) }
        args = try guards(s); args["enabled"] = false
        _ = try s.call(name: "teachshelf_configure_reminders", arguments: args)
        #expect(!s.repository.state.reminders.enabled)
        args = try guards(s); args["id"] = id.uuidString
        _ = try s.call(name: "teachshelf_delete_reminder", arguments: args)
        #expect(s.repository.state.reminders.rules.count == 2)
        #expect(try LibraryRepository.decode(Data(contentsOf: root.appendingPathComponent("library.json"))).reminders == s.repository.state.reminders)
    }
    @Test func malformedParametersAndWrongLibrariesNeverModifyState() throws {
        let s = try service(), before = s.repository.state
        for fields: [String: Any] in [
            ["name": "", "kind": "planStart"], ["name": "无代码", "kind": "python"],
            ["name": "无时间", "kind": "date"], ["name": "坏日期", "kind": "date", "fire_at": "2026-11-29"],
            ["name": "坏间隔", "kind": "planStart", "minutes_before": 10081],
            ["name": "坏类型", "kind": "planStart", "enabled": 1],
            ["name": "未知字段", "kind": "planStart", "shell": "anything"],
            ["name": "未知计划", "kind": "planStart", "plan_id": UUID().uuidString]
        ] {
            var args = try guards(s); args["request_id"] = UUID().uuidString; args["fields"] = fields
            #expect(throws: (any Error).self) { try s.call(name: "teachshelf_create_reminder", arguments: args) }
            #expect(s.repository.state == before)
        }
        var args = try guards(s); args["library_id"] = "other"; args["enabled"] = false
        #expect(throws: (any Error).self) { try s.call(name: "teachshelf_configure_reminders", arguments: args) }
        #expect(s.repository.state == before)
    }
    @Test func planEditsDoNotInvalidateReminderRevisionsAndNullClearsScope() throws {
        let s = try service(), plan = StudyTask(title: "范围")
        try s.repository.savePlan(plan)
        var args = try guards(s); args["request_id"] = UUID().uuidString
        args["fields"] = ["name": "范围提醒", "kind": "planStart", "plan_id": plan.id.uuidString, "minutes_before": -5]
        _ = try s.call(name: "teachshelf_create_reminder", arguments: args)
        let rule = s.repository.state.reminders.rules.last!
        args = try guards(s); args["id"] = rule.id.uuidString; args["patch"] = ["plan_id": NSNull()]
        var edited = plan; edited.title = "改名"; try s.repository.savePlan(edited)
        _ = try s.call(name: "teachshelf_update_reminder", arguments: args)
        #expect(s.repository.state.reminders.rules.last?.planID == nil)
        #expect(s.repository.state.reminders.rules.last?.minutesBefore == -5)
    }
}
