import SwiftUI
import TeachshelfCore

enum ScheduleQuickAdd {
    static func interval(at point: CGPoint, days: [Date], metrics: ScheduleWeekMetrics,
                         timeline: ScheduleWeekTimeline, isUndated: Bool) -> DateInterval? {
        guard !isUndated, days.count == 7, point.x.isFinite, point.y.isFinite,
              metrics.columnWidth > 0, point.x >= metrics.labelWidth,
              point.x < metrics.labelWidth + metrics.columnWidth * 7,
              let range = timeline.quickAddRange(at: point.y) else { return nil }
        let day = days[Int((point.x - metrics.labelWidth) / metrics.columnWidth)]
        let calendar = TimetableTerm.academicCalendar
        let midnight = calendar.startOfDay(for: day)
        guard let start = calendar.date(byAdding: .minute, value: range.start, to: midnight),
              let end = calendar.date(byAdding: .minute, value: range.end, to: midnight) else { return nil }
        return DateInterval(start: start, end: end)
    }
}

struct ScheduleQuickPlanDraft {
    let id = UUID()
    let interval: DateInterval
    let courseID: UUID?
    var title = ""
    var location = ""
    var colorHex: String?

    var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && colorHex.flatMap { RGBColor(hex: $0) } != nil
            && interval.start.timeIntervalSinceReferenceDate.isFinite
            && interval.duration.isFinite && interval.duration > 0
    }

    @MainActor func save(in store: AppStore) -> Bool {
        guard canSave, !store.isBusy else { return false }
        let task = StudyTask(id: id, title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            courseID: courseID, startsAt: interval.start, isAllDay: false, hasExecutionTime: true,
            endsAt: interval.end, location: location.trimmingCharacters(in: .whitespacesAndNewlines),
            completionRequired: false, colorHex: colorHex)
        return store.changePlan(id: id, label: "快捷添加计划") { try $0.savePlan(task) }
    }
}

struct ScheduleQuickAddSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var draft: ScheduleQuickPlanDraft
    @FocusState private var titleFocused: Bool
    private let inheritedHex: String

    init(interval: DateInterval, courseID: UUID?, colorHex: String) {
        _draft = ViewState(initialValue: ScheduleQuickPlanDraft(interval: interval, courseID: courseID, colorHex: colorHex))
        inheritedHex = colorHex
    }

    private var timeLabel: String {
        let calendar = TimetableTerm.academicCalendar
        let start = calendar.component(.hour, from: draft.interval.start) * 60 + calendar.component(.minute, from: draft.interval.start)
        let end = calendar.isDate(draft.interval.start, inSameDayAs: draft.interval.end)
            ? calendar.component(.hour, from: draft.interval.end) * 60 + calendar.component(.minute, from: draft.interval.end) : 1440
        return "\(TimetableCalendar.formatted(draft.interval.start, template: "MMM d EEEE")) · \(TimetableLayout.clock(start))–\(TimetableLayout.clock(end)) · 北京时间"
    }

    var body: some View {
        SecondaryPanel(title: "快捷添加", subtitle: timeLabel, symbol: "calendar.badge.plus", width: 500, height: 360) {
            Form {
                Section {
                    TextField("计划名称", text: $draft.title).focused($titleFocused)
                        .accessibilityIdentifier("schedule.quick-add.title")
                    TextField("地点（可选）", text: $draft.location)
                        .accessibilityIdentifier("schedule.quick-add.location")
                }
                Section("计划颜色") {
                    PlanColorControl(colorHex: $draft.colorHex, inheritedHex: inheritedHex)
                }
            }.formStyle(.grouped)
        } actions: {
            Spacer()
            Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("添加计划") { if draft.save(in: store) { dismiss() } }
                .appPrimaryButton().keyboardShortcut(.defaultAction)
                .disabled(!draft.canSave || store.isBusy)
                .accessibilityIdentifier("schedule.quick-add.confirm")
        }
        .dismissColorPanelAutomatically()
        .onAppear { titleFocused = true }
        .accessibilityIdentifier("schedule.quick-add.panel")
    }
}
