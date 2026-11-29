import Foundation

public enum ReminderMCPTools {
    private typealias S = PlanMCPTools
    public static let writeNames: Set<String> = ["teachshelf_create_reminder", "teachshelf_update_reminder", "teachshelf_delete_reminder", "teachshelf_configure_reminders"]
    public static var names: Set<String> { Set(definitions.compactMap { $0["name"] as? String }) }
    private static func integer(_ min: Int, _ max: Int) -> [String: Any] { ["type": "integer", "minimum": min, "maximum": max] }
    private static var fields: [String: Any] { [
        "name": ["type": "string", "minLength": 1, "maxLength": 200], "enabled": S.boolean,
        "kind": S.choice(["planStart", "date", "python"]), "minutes_before": integer(-10080, 10080),
        "course_id": S.nullable(S.uuid), "plan_id": S.nullable(S.uuid), "fire_at": S.nullable(S.date),
        "repeat_minutes": integer(0, 525600), "title": S.string(), "body": S.string(), "sound": S.boolean,
        "python_source": S.string("完整 Python 源码。启用后将以当前用户权限运行；必须只实现用户要求的条件。stdin 为 JSON，stdout 为 {trigger: bool, key?: string, title?: string, body?: string}。同一 key 去重，无 key 按 false→true 边沿触发，并受 cooldown_seconds 限制。"),
        "python_executable": S.string("Python 3 解释器绝对路径，默认 /usr/bin/python3。"),
        "check_interval_seconds": integer(30, 86400), "cooldown_seconds": integer(0, 31536000)
    ] }
    public static var definitions: [[String: Any]] {
        func tool(_ name: String, _ description: String, _ properties: [String: Any], _ required: [String] = []) -> [String: Any] {
            let writes = writeNames.contains(name)
            let guards: [String: Any] = ["library_id": S.string(), "expected_revision": S.string("最近一次提醒查询返回的 reminders_revision。")]
            return ["name": name, "description": description,
                    "inputSchema": S.object(writes ? guards.merging(properties) { _, b in b } : properties, required: (writes ? ["library_id", "expected_revision"] : []) + required),
                    "annotations": ["readOnlyHint": !writes, "destructiveHint": writes, "openWorldHint": writes]]
        }
        return [
            tool("teachshelf_list_reminders", "查询提醒总开关、规则摘要及 reminders_revision；默认有所有计划提前 30 分钟和开始时两条规则。", [:]),
            tool("teachshelf_get_reminder", "读取完整规则及 Python 源码。编辑前读取；返回 reminders_revision。", ["id": S.uuid], ["id"]),
            tool("teachshelf_create_reminder", "创建提醒，request_id 为新 UUID，重试复用。kind: planStart 为计划/课表偏移，date 为指定时间（repeat_minutes=0 仅一次），python 为定期检查代码。Python 需应用运行，10 秒超时。", ["request_id": S.uuid, "fields": S.object(fields, required: ["name", "kind"])], ["request_id", "fields"]),
            tool("teachshelf_update_reminder", "局部编辑规则、通知内容或 Python 源码，也可启用/停用；省略字段保持不变，null 清空筛选和时间。", ["id": S.uuid, "patch": S.object(fields)], ["id", "patch"]),
            tool("teachshelf_delete_reminder", "删除指定提醒并撤销尚未送达的通知。", ["id": S.uuid], ["id"]),
            tool("teachshelf_configure_reminders", "设置提醒总开关，保留规则；关闭会撤销尚未送达的通知。", ["enabled": S.boolean], ["enabled"])
        ]
    }
}

public final class ReminderMCPService: @unchecked Sendable {
    public let repository: LibraryRepository
    public let libraryID: String
    public init(repository: LibraryRepository) { self.repository = repository; libraryID = MCPRevision.libraryID(repository) }
    public static func revision(_ settings: ReminderSettings) throws -> String { try MCPRevision.value(settings) }

    public func call(name: String, arguments a: [String: Any]) throws -> [String: Any] {
        guard let schema = ReminderMCPTools.definitions.first(where: { $0["name"] as? String == name })?["inputSchema"] as? [String: Any] else { throw PlanMCPError("未知提醒工具。") }
        try PlanMCPTools.validate(a, schema: schema)
        return try repository.withLock {
            let before = repository.state.reminders
            if ReminderMCPTools.writeNames.contains(name) {
                guard a["library_id"] as? String == libraryID else { throw PlanMCPError("资料库已切换，请重新查询提醒。") }
                guard a["expected_revision"] as? String == (try Self.revision(before)) else { throw PlanMCPError("revision_conflict：提醒已更改，请重新查询后合并修改。") }
                switch name {
                case "teachshelf_configure_reminders": try repository.setRemindersEnabled(a["enabled"] as! Bool)
                case "teachshelf_delete_reminder": try repository.deleteReminder(id: uuid(a["id"]))
                default:
                    let creating = name == "teachshelf_create_reminder"
                    var rule: ReminderRule
                    if creating {
                        let id = try uuid(a["request_id"])
                        guard !before.rules.contains(where: { $0.id == id }) else { throw PlanMCPError("request_id 已存在，未重复创建。") }
                        rule = ReminderRule(id: id, name: "")
                    } else { rule = try find(a["id"]) }
                    try patch(&rule, fields: a[creating ? "fields" : "patch"] as! [String: Any])
                    try repository.saveReminder(rule)
                }
            }
            let after = repository.state.reminders
            var result: [String: Any] = ["library_id": libraryID, "reminders_revision": try Self.revision(after), "enabled": after.enabled]
            if name == "teachshelf_get_reminder" { result["reminder"] = dto(try find(a["id"]), source: true) }
            else { result["reminders"] = after.rules.map { dto($0, source: false) } }
            if ReminderMCPTools.writeNames.contains(name) { result["changed"] = before != after }
            return result
        }
    }
    private func find(_ raw: Any?) throws -> ReminderRule {
        let id = try uuid(raw)
        guard let rule = repository.state.reminders.rules.first(where: { $0.id == id }) else { throw PlanMCPError("提醒规则不存在。") }
        return rule
    }
    private func uuid(_ raw: Any?) throws -> UUID {
        guard let text = raw as? String, let id = UUID(uuidString: text) else { throw PlanMCPError("无效 UUID。") }; return id
    }
    private func patch(_ rule: inout ReminderRule, fields f: [String: Any]) throws {
        if let v = f["name"] as? String { rule.name = v.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let v = f["kind"] as? String { rule.kind = ReminderKind(rawValue: v)! }
        if let v = f["enabled"] as? Bool { rule.enabled = v }
        if let v = f["minutes_before"] as? Int { rule.minutesBefore = v }
        if let v = f["repeat_minutes"] as? Int { rule.repeatMinutes = v }
        if let v = f["title"] as? String { rule.title = v }
        if let v = f["body"] as? String { rule.body = v }
        if let v = f["sound"] as? Bool { rule.sound = v }
        if let v = f["python_source"] as? String { rule.pythonSource = v }
        if let v = f["python_executable"] as? String { rule.pythonExecutable = v }
        if let v = f["check_interval_seconds"] as? Int { rule.checkIntervalSeconds = v }
        if let v = f["cooldown_seconds"] as? Int { rule.cooldownSeconds = v }
        if let raw = f["course_id"] {
            rule.courseID = raw is NSNull ? nil : try uuid(raw)
            if let id = rule.courseID, !repository.state.courses.contains(where: { $0.id == id }) { throw PlanMCPError("课程不存在。") }
        }
        if let raw = f["plan_id"] {
            rule.planID = raw is NSNull ? nil : try uuid(raw)
            if let id = rule.planID, !repository.state.tasks.contains(where: { $0.id == id }) { throw PlanMCPError("计划不存在。") }
        }
        if let raw = f["fire_at"] {
            if raw is NSNull { rule.fireAt = nil }
            else {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                let text = raw as! String
                var date = formatter.date(from: text)
                if date == nil { formatter.formatOptions = [.withInternetDateTime]; date = formatter.date(from: text) }
                guard let date else { throw PlanMCPError("fire_at 必须为带时区的 RFC3339 时间。") }
                rule.fireAt = date
            }
        }
        try rule.validate()
    }
    private func dto(_ r: ReminderRule, source: Bool) -> [String: Any] {
        var value: [String: Any] = ["id": r.id.uuidString, "name": r.name, "enabled": r.enabled, "kind": r.kind.rawValue,
            "minutes_before": r.minutesBefore, "course_id": r.courseID?.uuidString as Any? ?? NSNull(),
            "plan_id": r.planID?.uuidString as Any? ?? NSNull(), "fire_at": r.fireAt.map { ISO8601DateFormatter().string(from: $0) } as Any? ?? NSNull(),
            "repeat_minutes": r.repeatMinutes, "title": r.title, "body": r.body, "sound": r.sound,
            "python_executable": r.pythonExecutable, "check_interval_seconds": r.checkIntervalSeconds, "cooldown_seconds": r.cooldownSeconds]
        if source { value["python_source"] = r.pythonSource }
        return value
    }
}
