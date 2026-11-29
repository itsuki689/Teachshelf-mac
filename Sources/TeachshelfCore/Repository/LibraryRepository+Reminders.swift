import Foundation

extension LibraryRepository {
    public func saveReminder(_ rule: ReminderRule) throws {
        try commit { state in
            try rule.validate()
            if let index = state.reminders.rules.firstIndex(where: { $0.id == rule.id }) { state.reminders.rules[index] = rule }
            else { state.reminders.rules.append(rule) }
        }
    }
    public func deleteReminder(id: UUID) throws {
        try commit { state in
            guard state.reminders.rules.contains(where: { $0.id == id }) else { throw LibraryError.missingRecord("提醒规则") }
            state.reminders.rules.removeAll { $0.id == id }
        }
    }
    public func setRemindersEnabled(_ enabled: Bool) throws {
        try commit { $0.reminders.enabled = enabled }
    }
}
