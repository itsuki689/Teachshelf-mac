import Foundation

public enum ReminderKind: String, Codable, CaseIterable, Sendable {
    case planStart, date, python
    public var title: String {
        switch self { case .planStart: return "计划开始"; case .date: return "指定时间"; case .python: return "Python 条件" }
    }
}

public struct ReminderRule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var enabled = true
    public var kind: ReminderKind
    /// Positive values mean before the start; negative values mean after it.
    public var minutesBefore = 30
    public var courseID: UUID?
    public var planID: UUID?
    public var fireAt: Date?
    public var repeatMinutes = 0
    public var title = ""
    public var body = ""
    public var sound = true
    public var pythonSource = ""
    public var pythonExecutable = "/usr/bin/python3"
    public var checkIntervalSeconds = 60
    public var cooldownSeconds = 1800

    public init(id: UUID = UUID(), name: String, kind: ReminderKind = .planStart) {
        self.id = id; self.name = name; self.kind = kind
    }

    public var summary: String {
        switch kind {
        case .planStart:
            let scope = planID != nil ? "指定计划" : (courseID != nil ? "指定课程的计划" : "所有计划与课表")
            return scope + (minutesBefore == 0 ? " · 开始时" : " · \(minutesBefore > 0 ? "提前" : "开始后") \(abs(minutesBefore)) 分钟")
        case .date:
            return (fireAt?.formatted(date: .abbreviated, time: .shortened) ?? "尚未设置时间") + (repeatMinutes == 0 ? " · 仅一次" : " · 每 \(repeatMinutes) 分钟")
        case .python: return "每 \(checkIntervalSeconds) 秒检查 · 冷却 \(cooldownSeconds) 秒"
        }
    }

    public func validate() throws {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, name.count <= 200,
              title.count <= 500, body.count <= 4000,
              (-10080...10080).contains(minutesBefore), (0...525600).contains(repeatMinutes),
              (30...86400).contains(checkIntervalSeconds), (0...31536000).contains(cooldownSeconds),
              fireAt?.timeIntervalSinceReferenceDate.isFinite != false,
              pythonSource.utf8.count <= 200_000, pythonExecutable.count <= 4096 else {
            throw LibraryError.invalidInput("提醒参数无效：名称不可为空，提前／延后不超过 7 天，检查间隔为 30–86400 秒。")
        }
        if kind == .date, fireAt == nil { throw LibraryError.invalidInput("请设置提醒时间。") }
        if kind == .python {
            guard !pythonSource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  pythonExecutable.hasPrefix("/"), !pythonExecutable.contains("\0") else {
                throw LibraryError.invalidInput("请填写 Python 代码及解释器的绝对路径。")
            }
        }
    }

    public static let examplePython = """
    import json
    import sys
    from datetime import datetime

    context = json.load(sys.stdin)
    now = datetime.fromisoformat(context["now"].replace("Z", "+00:00"))
    result = {"trigger": False}
    # 示例：有计划将在 10 分钟内开始时提醒。
    for plan in context["occurrences"]:
        seconds = (datetime.fromisoformat(plan["starts_at"].replace("Z", "+00:00")) - now).total_seconds()
        if 0 < seconds <= 600:
            result = {"trigger": True, "key": plan["id"],
                      "title": plan["title"], "body": "计划将在 10 分钟内开始"}
            break
    print(json.dumps(result, ensure_ascii=False))
    """
}

public struct ReminderSettings: Codable, Hashable, Sendable {
    public var enabled = true
    public var rules: [ReminderRule]
    public init(enabled: Bool = true, rules: [ReminderRule] = ReminderSettings.defaultRules) {
        self.enabled = enabled; self.rules = rules
    }
    public static var defaultRules: [ReminderRule] {
        var early = ReminderRule(id: UUID(uuidString: "A4F32200-97BA-4DD7-A1CB-000000000030")!, name: "提前 30 分钟")
        early.minutesBefore = 30
        var start = ReminderRule(id: UUID(uuidString: "A4F32200-97BA-4DD7-A1CB-000000000000")!, name: "开始时")
        start.minutesBefore = 0
        return [early, start]
    }
    public func validate() throws {
        guard rules.count <= 100, Set(rules.map(\.id)).count == rules.count else {
            throw LibraryError.invalidInput("最多支持 100 条提醒规则，且 ID 不能重复。")
        }
        for rule in rules { try rule.validate() }
    }
}

public struct ReminderOccurrence: Codable, Hashable, Sendable {
    public var id: String
    public var planID: UUID?
    public var courseID: UUID?
    public var title: String
    public var startsAt: Date
    public var location: String
}

public struct ScheduledReminder: Identifiable, Hashable, Sendable {
    public var id: String
    public var ruleID: UUID
    public var fireAt: Date
    public var title: String
    public var body: String
    public var sound: Bool
    public init(id: String, ruleID: UUID, fireAt: Date, title: String, body: String, sound: Bool) {
        self.id = id; self.ruleID = ruleID; self.fireAt = fireAt; self.title = title; self.body = body; self.sound = sound
    }
}

/// Pure scheduling projection shared by the app, previews and MCP.
public enum ReminderPlanner {
    public static func occurrences(in state: LibraryState, from: Date, through end: Date) -> [ReminderOccurrence] {
        guard from.timeIntervalSinceReferenceDate.isFinite, end.timeIntervalSinceReferenceDate.isFinite,
              end >= from, end.timeIntervalSince(from) <= 90 * 86400 else { return [] }
        let cal = PlanCalendar.calendar
        var day = cal.startOfDay(for: from), values: [String: ReminderOccurrence] = [:]
        // Reminder eligibility does not depend on whether a plan is displayed in the calendar.
        let plans = state.tasks.map { task in var copy = task; copy.showOnCalendar = true; return copy }
        while day <= end {
            for event in PlanCalendar.events(on: day, plans: plans) where !event.isDeadline && !event.task.isCompleted {
                let p = event.task
                let start = p.isAllDay ? cal.startOfDay(for: p.startsAt) : p.startsAt
                guard start >= from, start <= end else { continue }
                values[event.id] = ReminderOccurrence(id: event.id, planID: p.id, courseID: p.courseID,
                    title: p.title, startsAt: start, location: p.location)
            }
            for term in state.timetableTerms {
                for event in term.occurrences(on: day) {
                    guard let range = event.meeting.timeRange(sectionTimes: term.sectionTimes),
                          let start = cal.date(byAdding: .minute, value: range.start, to: day),
                          start >= from, start <= end else { continue }
                    let id = "class-\(term.id)-\(event.id)"
                    values[id] = ReminderOccurrence(id: id, courseID: event.meeting.courseID,
                        title: event.meeting.title, startsAt: start, location: event.meeting.classroom)
                }
            }
            guard let next = cal.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = next
        }
        return values.values.sorted { $0.startsAt == $1.startsAt ? $0.id < $1.id : $0.startsAt < $1.startsAt }
    }

    /// Keep the nearest 60 requests, leaving room for immediate script/test notifications.
    public static func upcoming(in state: LibraryState, now: Date, limit: Int = 60) -> [ScheduledReminder] {
        guard state.reminders.enabled else { return [] }
        let end = now.addingTimeInterval(30 * 86400)
        let rules = state.reminders.rules.filter { $0.enabled && $0.kind != .python }
        let offsets = rules.filter { $0.kind == .planStart }.map { Double($0.minutesBefore * 60) }
        let events = offsets.isEmpty ? [] : occurrences(in: state,
            from: now.addingTimeInterval(min(0, offsets.min() ?? 0)),
            through: end.addingTimeInterval(max(0, offsets.max() ?? 0)))
        var values: [ScheduledReminder] = []
        for rule in rules {
            func append(_ date: Date, key: String, title: String, body: String) {
                guard date > now else { return }
                values.append(ScheduledReminder(id: "\(rule.id)-\(key)-\(date.timeIntervalSinceReferenceDate)", ruleID: rule.id,
                    fireAt: date, title: rule.title.isEmpty ? title : rule.title,
                    body: rule.body.isEmpty ? body : rule.body, sound: rule.sound))
            }
            if rule.kind == .planStart {
                for event in events where (rule.courseID == nil || event.courseID == rule.courseID) && (rule.planID == nil || event.planID == rule.planID) {
                    let date = event.startsAt.addingTimeInterval(-Double(rule.minutesBefore * 60))
                    guard date <= end else { continue }
                    let timing = rule.minutesBefore == 0 ? "现在开始" : (rule.minutesBefore > 0 ? "将在 \(rule.minutesBefore) 分钟后开始" : "已开始 \(-rule.minutesBefore) 分钟")
                    append(date, key: event.id, title: event.title,
                           body: timing + (event.location.isEmpty ? "" : " · \(event.location)"))
                }
            } else if let first = rule.fireAt {
                let interval = Double(rule.repeatMinutes * 60)
                if interval == 0 { append(first, key: "date", title: rule.name, body: "到设定的提醒时间了") }
                else {
                    let index = first > now ? 0 : floor(now.timeIntervalSince(first) / interval) + 1
                    for offset in 0..<max(0, limit) {
                        let date = first.addingTimeInterval((index + Double(offset)) * interval)
                        append(date, key: "date", title: rule.name, body: "到设定的提醒时间了")
                    }
                }
            }
        }
        return Array(values.sorted { $0.fireAt == $1.fireAt ? $0.id < $1.id : $0.fireAt < $1.fireAt }.prefix(max(0, limit)))
    }
}
