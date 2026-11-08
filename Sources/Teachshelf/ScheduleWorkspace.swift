import SwiftUI
import TeachshelfCore

struct ScheduleWorkspace: View {
    @EnvironmentObject private var store: AppStore
    var body: some View { ScheduleContent(selection: store.scheduleSelection) }
}

private struct ScheduleContent: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.appTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var selection: ScheduleSelection
    @AppStorage("planViewMode") private var savedMode = ScheduleMode.week.rawValue
    @ViewState private var panel: SchedulePanel?
    @ViewState private var adjusting = false
    @StateObject private var snapshot = ScheduleSnapshot()
    @StateObject private var weekSlide = ScheduleWeekSlide()

    private var terms: [TimetableTerm] { store.state.timetableTerms.sorted { $0.name.localizedStandardCompare($1.name) == .orderedDescending } }
    private var term: TimetableTerm? { selection.term(in: store.state) }
    private var undatedWeek: Bool { selection.mode == .week && term != nil && term?.weekOneMonday == nil }

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    dateNavigation
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).frame(height: 48)
                    Divider()
                    Group {
                        switch selection.mode {
                        case .month:
                            ScheduleMonthView(selection: selection)
                        case .week:
                            ScheduleWeekView(selection: selection, adjusting: $adjusting, onMeeting: showMeeting,
                                             onPlan: editOccurrence, onCreate: createEmptyPlan, slide: weekSlide,
                                             onQuickCreate: { panel = .quickAdd($0) })
                                .background(ScheduleSnapshotAnchor(snapshot: snapshot))
                        case .agenda:
                            ScheduleAgendaView(selection: selection, onMeeting: showMeeting, onPlan: editOccurrence)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(ScheduleHierarchySwipe(mode: selection.mode, isEnabled: !store.isBusy && panel == nil) { offset in
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                                selection.shiftLevel(offset, in: store.state)
                            }
                        })
                        .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.85), value: store.state.timetableTerms)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                inspector.frame(width: min(300, max(224, geometry.size.width * 0.26)))
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onKeyPress(phases: [.down, .repeat]) { press in
            guard selection.mode == .week, panel == nil else { return .ignored }
            return ScheduleEventEditing.handleKey(press, store: store, fixedEditing: adjusting)
        }
        .environment(\.calendar, TimetableTerm.academicCalendar)
        .environment(\.timeZone, TimetableTerm.academicCalendar.timeZone)
        .sheet(item: $panel) { item in
            sheet(item).environmentObject(store)
                .environment(\.calendar, TimetableTerm.academicCalendar)
                .environment(\.timeZone, TimetableTerm.academicCalendar.timeZone)
        }
        .onAppear {
            selection.setMode(ScheduleMode(rawValue: savedMode) ?? .week, in: store.state)
            selection.reconcile(store.state)
            ScheduleEventEditing.clearLockedSelection(in: store, fixedEditing: adjusting)
        }
        .onChange(of: adjusting) { _, enabled in ScheduleEventEditing.clearLockedSelection(in: store, fixedEditing: enabled) }
        .onChange(of: panel != nil) { _, presented in if presented { weekSlide.finish() } }
        .onChange(of: selection.mode) { _, mode in savedMode = mode.rawValue }
        .onChange(of: store.state) { _, state in selection.reconcile(state) }
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        Text("计划").font(.system(size: 18, weight: .semibold))
                        Spacer(minLength: 0)
                        Button { panel = .cursorSettings } label: { Image(systemName: "clock") }
                            .help("当前时间游标").accessibilityLabel("当前时间游标设置")
                            .accessibilityIdentifier("schedule.cursor.settings")
                        Button { panel = .list } label: { Image(systemName: "list.bullet") }
                            .help("计划列表").accessibilityLabel("计划列表")
                        Button { panel = .importCourses } label: { Image(systemName: "square.and.arrow.down") }
                            .help("导入课表").accessibilityLabel("导入课表")
                        if let term {
                            Button { panel = .settings(term) } label: { Image(systemName: "slider.horizontal.3") }
                                .help("学期与作息设置").accessibilityLabel("学期与作息设置")
                        }
                    }.buttonStyle(.borderless)
                    modePicker
                    filters
                    if selection.mode == .week { adjustmentControls }
                    if selection.mode == .week {
                        WeekPlanControls(selection: selection, adjusting: adjusting) { event in
                            if let plan = event.planOccurrence { editOccurrence(plan) }
                            else if case .course(let course) = event.source,
                                    let term = store.state.timetableTerms.first(where: { $0.id == course.termID }) {
                                showMeeting(ScheduleMeetingContext(term: term, meeting: course.meeting, date: course.day,
                                    selectedDate: selection.selectedDate, originalDate: course.originalDate))
                            }
                        }
                    }
                    if store.canUndoTimetableChange {
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82)) {
                                store.undoTimetableChange()
                            }
                        } label: { Label("撤销上次调整", systemImage: "arrow.uturn.backward") }
                            .buttonStyle(.borderless)
                            .help(store.timetableUndoLabel.map { "撤销\($0)" } ?? "撤销课表调整")
                            .accessibilityLabel(store.timetableUndoLabel.map { "撤销\($0)" } ?? "撤销课表调整")
                    }
                    if store.canUndoPlanChange {
                        Button { store.undoPlanChange() } label: { Label("撤销计划修改", systemImage: "arrow.uturn.backward") }
                            .buttonStyle(.borderless).help(store.planUndoLabel ?? "撤销计划修改")
                    }
                    dateNotice
                    Divider()
                    ScheduleSideAgenda(selection: selection, onMeeting: showMeeting, onPlan: editOccurrence, onTask: editTask)
                }.padding(16)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))
        .accessibilityElement(children: .contain).accessibilityLabel("计划选项与当天安排")
    }

    private var modePicker: some View {
        GeometryReader { geometry in
            Picker("计划视图", selection: Binding(get: { selection.mode }, set: { selection.setMode($0, in: store.state) })) {
                ForEach(ScheduleMode.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().pickerStyle(.segmented).controlSize(.small)
            .frame(width: geometry.size.width / 1.25)
            .scaleEffect(1.25, anchor: .topLeading)
            .accessibilityIdentifier("schedule.view-mode")
        }.frame(height: 32)
    }

    private var dateNavigation: some View {
        HStack(spacing: 10) {
            Button { shiftDate(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(undatedWeek && (selection.week(in: store.state) ?? 1) <= 1).help(selection.mode == .month ? "上个月" : (selection.mode == .agenda ? "前一天" : "上一周"))
            if selection.mode == .week, let term {
                ChoiceMenu("计划周次", selection: Binding(get: { selection.week(in: store.state) ?? 0 }, set: { selection.setWeek($0, in: store.state) }),
                           options: (1...max(1, term.weekCount)).map { ChoiceOption(value: $0, title: "第 \($0) 周") }, compact: true)
                    .frame(width: 100)
            }
            if !undatedWeek {
                Text(dateTitle).font(.system(size: 14, weight: .semibold)).lineLimit(1).monospacedDigit()
                    .help("按北京时间显示")
            }
            Button { shiftDate(1) } label: { Image(systemName: "chevron.right") }
                .disabled(undatedWeek && (selection.week(in: store.state) ?? 1) >= (term?.weekCount ?? 1)).help(selection.mode == .month ? "下个月" : (selection.mode == .agenda ? "后一天" : "下一周"))
            Spacer(minLength: 0)
            Button(action: copyWeek) { Label("拍摄课表", systemImage: "camera").labelStyle(.iconOnly) }
                .buttonStyle(.bordered).controlSize(.regular)
                .disabled(selection.mode != .week)
                .help(selection.mode == .week ? "将当前周课表复制为 PNG，不含右侧计划栏" : "请切换到周视图后拍摄课表")
                .accessibilityLabel("拍摄课表并复制 PNG").accessibilityIdentifier("schedule.snapshot")
            Button { createPlan() } label: { Label("新建计划", systemImage: "plus") }
                .buttonStyle(.bordered).controlSize(.regular).fixedSize()
                .accessibilityIdentifier("schedule.create")
            Button(selection.mode == .week ? "本周" : "今天") { selection.today(in: store.state) }.disabled(undatedWeek)
            Button { panel = .chooseDate } label: { Image(systemName: "calendar.badge.clock") }
                .disabled(undatedWeek).help("跳转到日期").accessibilityLabel("跳转到日期")
        }.buttonStyle(.borderless)
    }

    private func shiftDate(_ offset: Int) {
        if selection.mode == .week {
            weekSlide.shift(offset, selection: selection, state: store.state, reduceMotion: reduceMotion)
        } else { selection.shift(offset, in: store.state) }
    }

    private var dateTitle: String {
        if selection.mode == .month { return TimetableCalendar.formatted(selection.selectedDate, template: "yMMMM") }
        if selection.mode == .agenda { return TimetableCalendar.formatted(selection.selectedDate, template: "MMMdEEEE") }
        let days = selection.mode == .week ? ScheduleData.weekDays(in: store.state, selection: selection) : ScheduleData.agendaDays(selection: selection)
        guard let first = days.first, let last = days.last else { return TimetableCalendar.formatted(selection.selectedDate, template: "yMMMd") }
        return "\(TimetableCalendar.formatted(first, template: "MMMd"))–\(TimetableCalendar.formatted(last, template: "MMMd"))"
    }

    private var filters: some View {
        VStack(alignment: .leading, spacing: 10) {
            ChoiceMenu("计划学期", selection: Binding(get: { selection.termID }, set: { selection.setTerm($0, in: store.state) }),
                       options: (selection.mode != .week || terms.isEmpty ? [ChoiceOption(value: nil as UUID?, title: "全部学期")] : [])
                           + terms.map { ChoiceOption(value: Optional($0.id), title: $0.name) }, compact: true)
                .disabled(terms.isEmpty)
            CourseMenu(selection: $selection.courseID, courses: selection.filteredCourses(in: store.state))
            ChoiceMenu("计划筛选", selection: $selection.planFilter,
                       options: SchedulePlanFilter.allCases.map { ChoiceOption(value: $0, title: $0.rawValue) }, compact: true)
            HStack(spacing: 16) {
                Toggle("固定", isOn: $selection.showsCourses).help("显示导入课程与自动 DDL 等固定计划")
                Toggle("活动", isOn: $selection.showsTasks).help("显示手动创建的活动计划")
            }.toggleStyle(.checkbox).controlSize(.small).font(.caption)
        }
    }

    private var adjustmentControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("编辑固定计划", isOn: $adjusting)
                .disabled(!selection.showsCourses)
                .help("开启后可选中和调整固定计划；活动计划可直接选择和调整")
            Toggle("允许快捷计划", isOn: Binding(
                get: { store.state.allowQuickPlans },
                set: { enabled in store.perform { try store.repository.saveQuickPlanCreation(enabled) } }
            ))
            .disabled(store.isBusy)
            .help("开启后，单击周表空白格可快捷添加计划")
            .accessibilityIdentifier("schedule.allow-quick-plans")
        }.toggleStyle(.switch).controlSize(.small)
    }

    @ViewBuilder private var dateNotice: some View {
        if let term, term.weekOneMonday == nil {
            VStack(alignment: .leading, spacing: 8) {
                Label("课表按周次显示。设置开学日期后，可与真实日期和活动计划对应。", systemImage: "calendar.badge.exclamationmark")
                Button("设置开学日期") { panel = .settings(term) }.buttonStyle(.borderless).foregroundStyle(theme.ink)
            }.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if selection.mode == .week, term == nil {
            Label("可以直接创建活动计划，也可导入本科课表。", systemImage: "rectangle.split.3x3")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if selection.mode == .week, selection.week(in: store.state) == nil {
            Label("当前周在学期之外，活动计划仍可正常安排。", systemImage: "calendar")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } else if selection.termID == nil {
            let undated = terms.filter { $0.weekOneMonday == nil }
            if !undated.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Label("\(undated.count) 个学期尚未设置开学日期，课程可在周课表中查看。", systemImage: "calendar.badge.exclamationmark")
                    ActionMenu(title: "设置学期", symbol: "calendar", iconOnly: false,
                               items: undated.map { term in ActionMenuItem(title: term.name, symbol: "calendar") { panel = .settings(term) } })
                }.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func showMeeting(_ context: ScheduleMeetingContext) {
        if let date = context.date { selection.setDate(date) }
        panel = .meeting(context)
    }

    private func editTask(_ task: StudyTask) { panel = .task(task, false, nil) }
    private func editOccurrence(_ occurrence: PlanOccurrence) {
        guard let source = store.state.tasks.first(where: { $0.id == occurrence.task.id }) else { return }
        panel = .task(source, false, occurrence)
    }
    private func createPlan() {
        panel = .task(StudyTask(title: "", courseID: selection.courseID, startsAt: selection.selectedDate, isAllDay: false,
                                hasExecutionTime: true, completionRequired: false), true, nil)
    }
    private func copyWeek() {
        guard selection.mode == .week else { return }
        do {
            try snapshot.copy(store: store, selection: selection, theme: theme)
            store.status = "当前周课表已复制为 PNG，可直接粘贴"
        } catch { store.report(error) }
    }
    private func createEmptyPlan(_ begin: Date, _ end: Date) {
        panel = .task(StudyTask(title: "空", kind: "空", courseID: selection.courseID, startsAt: begin, isAllDay: false,
                                hasExecutionTime: true, endsAt: end, completionRequired: false), true, nil)
    }

    @ViewBuilder private func sheet(_ item: SchedulePanel) -> some View {
        switch item {
        case .cursorSettings: ScheduleCursorSettingsControl()
        case .chooseDate: ScheduleDateSelectionSheet(date: selection.selectedDate) { selection.setDate($0) }
        case .importCourses:
            NJUImportSheet { id in
                selection.setTerm(id, in: store.state)
                selection.setMode(.week, in: store.state)
            }
        case .settings(let term): TimetableSettingsSheet(term: term)
        case .task(let task, let isNew, let occurrence):
            TaskEditor(task: task, isNew: isNew, compact: true, calendar: TimetableTerm.academicCalendar,
                       occurrence: occurrence, focusDeadline: occurrence?.isDeadline ?? false)
        case .quickAdd(let interval):
            ScheduleQuickAddSheet(interval: interval, courseID: selection.courseID,
                colorHex: selection.courseID.flatMap { id in store.state.courses.first { $0.id == id }?.colorHex } ?? store.effectiveAccentHex)
        case .list:
            PlanListSheet()
        case .meeting(let context): ScheduleMeetingSheet(context: context)
        }
    }
}

private enum SchedulePanel: Identifiable {
    case cursorSettings
    case chooseDate
    case importCourses
    case settings(TimetableTerm)
    case task(StudyTask, Bool, PlanOccurrence?)
    case quickAdd(DateInterval)
    case list
    case meeting(ScheduleMeetingContext)
    var id: String {
        switch self {
        case .cursorSettings: return "cursor-settings"
        case .chooseDate: return "choose-date"
        case .importCourses: return "import"
        case .settings(let term): return "settings-\(term.id)"
        case .task(let task, _, let occurrence): return occurrence?.id ?? "task-\(task.id)"
        case .quickAdd(let interval): return "quick-add-\(interval.start.timeIntervalSince1970)-\(interval.end.timeIntervalSince1970)"
        case .list: return "list"
        case .meeting(let context): return "meeting-\(context.id)"
        }
    }
}
