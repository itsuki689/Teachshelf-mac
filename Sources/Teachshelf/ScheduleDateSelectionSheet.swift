import SwiftUI
import TeachshelfCore

struct ScheduleDateSelectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ViewState private var date: Date
    let onSelect: (Date) -> Void

    init(date: Date, onSelect: @escaping (Date) -> Void) {
        _date = ViewState(initialValue: date)
        self.onSelect = onSelect
    }

    var body: some View {
        SecondaryPanel(title: "跳转到日期", subtitle: "查看所选日期的计划 · 北京时间", symbol: "calendar.badge.clock",
                       width: 420, height: 430) {
            Form {
                Section("选择日期") {
                    DatePicker("选择日期", selection: $date, displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden()
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("schedule.date.picker")
                }
            }.formStyle(.grouped)
        } actions: {
            Spacer()
            Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("跳转") { onSelect(date); dismiss() }
                .appPrimaryButton().keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("schedule.date.confirm")
        }
        .environment(\.calendar, TimetableTerm.academicCalendar)
        .environment(\.timeZone, TimetableTerm.academicCalendar.timeZone)
        .accessibilityIdentifier("schedule.date.panel")
    }
}
