import SwiftUI
import AppKit
import UniformTypeIdentifiers
import TeachshelfCore

struct ReminderWorkspace: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.appTheme) private var theme
    @ObservedObject var controller: ReminderController
    @ViewState private var editing: ReminderRule?
    @ViewState private var deleting: ReminderRule?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("提醒").font(.system(size: 27, weight: .semibold))
                        Text("把时间与条件交给课屿，在需要时收到系统通知。")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("启用提醒", isOn: Binding(get: { store.state.reminders.enabled }, set: { enabled in
                        store.perform { try store.repository.setRemindersEnabled(enabled) }
                    })).toggleStyle(.switch).fixedSize()
                }
                GroupBox {
                    HStack(spacing: 12) {
                        Image(systemName: controller.authorized ? "bell.badge" : "bell.slash")
                            .font(.title2).foregroundStyle(theme.ink)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(controller.permissionLabel).fontWeight(.medium)
                            Text(controller.status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                        Spacer()
                        if !controller.authorized {
                            Button(controller.authorization == .denied ? "系统设置" : "允许通知") {
                                if controller.authorization == .denied { controller.openSystemSettings() }
                                else { Task { await controller.enableNotifications() } }
                            }
                        }
                        Button("测试通知") { Task { await controller.sendTest() } }
                    }.padding(8)
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("提醒规则").font(.headline)
                        Text("\(store.state.reminders.rules.count)").foregroundStyle(.secondary)
                        Spacer()
                        Button { editing = ReminderRule(name: "新提醒") } label: { Label("新建规则", systemImage: "plus") }
                            .accessibilityIdentifier("reminder.create")
                    }
                    ForEach(store.state.reminders.rules) { rule in
                        HStack(spacing: 14) {
                            Image(systemName: rule.kind == .python ? "terminal" : (rule.kind == .date ? "clock" : "calendar.badge.clock"))
                                .font(.title3).foregroundStyle(theme.ink).frame(width: 28)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(rule.name).fontWeight(.medium)
                                Text(rule.summary).font(.caption).foregroundStyle(.secondary)
                                if let status = controller.ruleStatus[rule.id], rule.kind == .python {
                                    Text(status).font(.caption2).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
                                }
                            }
                            Spacer(minLength: 8)
                            Toggle("启用\(rule.name)", isOn: Binding(get: { rule.enabled }, set: { enabled in
                                var copy = rule; copy.enabled = enabled
                                store.perform { try store.repository.saveReminder(copy) }
                            })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                            Button("编辑") { editing = rule }.accessibilityLabel("编辑\(rule.name)")
                            Button { deleting = rule } label: { Image(systemName: "trash") }
                                .buttonStyle(.plain).foregroundStyle(.secondary).help("删除规则")
                        }
                        .padding(16).background(theme.ink.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if store.state.reminders.rules.isEmpty {
                        Text("还没有规则。新建一条时间或 Python 条件提醒。")
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(24)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("即将提醒").font(.headline)
                        Spacer()
                        Button("刷新") { controller.requestRefresh() }.buttonStyle(.plain).foregroundStyle(theme.ink)
                    }
                    if controller.upcoming.isEmpty {
                        Text("当前没有待发送的时间提醒").font(.callout).foregroundStyle(.secondary).padding(.vertical, 8)
                    }
                    ForEach(controller.upcoming.prefix(8)) { item in
                        HStack(spacing: 14) {
                            Text(item.fireAt.formatted(date: .abbreviated, time: .shortened)).monospacedDigit()
                                .font(.caption).foregroundStyle(.secondary).frame(width: 160, alignment: .leading)
                            Text(item.title).lineLimit(1)
                            Spacer()
                            Text(item.body).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Divider()
                    }
                }
                Text("计划提醒覆盖有开始时间的计划与课表，跳过已完成、已取消和已归档的安排。提前排程未来 30 天内最近 60 条通知；指定时间规则也可排程更远的日期。课屿运行时持续补齐，退出后已排程通知仍可送达。Python 条件仅在应用运行时检查，休眠期间不执行。")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.padding(28).frame(maxWidth: 1000, alignment: .leading).frame(maxWidth: .infinity)
        }
        .sheet(item: $editing) { rule in ReminderEditor(rule: rule).environmentObject(store) }
        .alert("删除提醒规则？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("取消", role: .cancel) { deleting = nil }
            Button("删除", role: .destructive) {
                if let rule = deleting { store.perform { try store.repository.deleteReminder(id: rule.id) } }
                deleting = nil
            }
        } message: { Text("尚未发送的对应通知会一并撤销。") }
        .onAppear { controller.requestRefresh() }
    }
}

struct ReminderEditor: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @ViewState private var rule: ReminderRule
    @ViewState private var error: String?
    @ViewState private var testResult: String?
    @ViewState private var testTask: Task<Void, Never>?
    @ViewState private var existingAtOpen: ReminderRule?
    @ViewState private var libraryAtOpen: URL?
    init(rule: ReminderRule) { _rule = ViewState(initialValue: rule) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("提醒规则").font(.title2.bold())
                Spacer()
                Toggle("启用", isOn: $rule.enabled).toggleStyle(.switch)
            }.padding(22)
            Divider()
            Form {
                Section {
                    TextField("规则名称", text: $rule.name)
                    Picker("触发条件", selection: $rule.kind) {
                        ForEach(ReminderKind.allCases, id: \.self) { kind in Text(kind.title).tag(kind) }
                    }
                    switch rule.kind {
                    case .planStart: planFields
                    case .date: dateFields
                    case .python: pythonFields
                    }
                }
                Section("通知内容") {
                    TextField("标题（留空自动生成）", text: $rule.title)
                    TextField("正文（留空自动生成）", text: $rule.body, axis: .vertical).lineLimit(2...4)
                    Toggle("播放提示音", isOn: $rule.sound)
                }
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            }.formStyle(.grouped).disabled(testTask != nil)
            Divider()
            HStack {
                if testTask != nil { ProgressView().controlSize(.small); Text("正在检查…").font(.caption) }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存", action: save).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                    .disabled(rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || testTask != nil)
            }.padding(18)
        }
        .frame(width: 720, height: rule.kind == .python ? 700 : 620)
        .environment(\.timeZone, PlanCalendar.calendar.timeZone)
        .interactiveDismissDisabled()
        .onAppear {
            store.editingReminderCounts[rule.id, default: 0] += 1
            existingAtOpen = store.state.reminders.rules.first { $0.id == rule.id }
            libraryAtOpen = store.repository.root
        }
        .onDisappear {
            testTask?.cancel()
            let count = store.editingReminderCounts[rule.id, default: 1] - 1
            if count <= 0 { store.editingReminderCounts.removeValue(forKey: rule.id) }
            else { store.editingReminderCounts[rule.id] = count }
        }
        .onChange(of: rule.kind) { _, kind in
            error = nil; testResult = nil
            if kind == .date, rule.fireAt == nil { rule.fireAt = Date().addingTimeInterval(3600) }
            if kind == .python, rule.pythonSource.isEmpty { rule.pythonSource = ReminderRule.examplePython }
        }
    }

    private var planFields: some View {
        Group {
            TextField("提前分钟（0 为开始时，负数为开始后）", value: $rule.minutesBefore, format: .number)
            Picker("课程范围", selection: $rule.courseID) {
                Text("所有课程").tag(nil as UUID?)
                ForEach(store.state.courses) { Text($0.name).tag(Optional($0.id)) }
                if let id = rule.courseID, !store.state.courses.contains(where: { $0.id == id }) { Text("已移除的课程").tag(Optional(id)) }
            }
            Picker("计划范围", selection: $rule.planID) {
                Text("所有计划与课表").tag(nil as UUID?)
                ForEach(store.state.tasks) { Text($0.title).tag(Optional($0.id)) }
                if let id = rule.planID, !store.state.tasks.contains(where: { $0.id == id }) { Text("已移除的计划").tag(Optional(id)) }
            }
            Text("可提前或延后最多 7 天；全天计划以当天 00:00 为开始时间。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var dateFields: some View {
        Group {
            DatePicker("首次提醒", selection: Binding(get: { rule.fireAt ?? Date() }, set: { rule.fireAt = $0 }), displayedComponents: [.date, .hourAndMinute])
            TextField("重复间隔（分钟，0 为仅一次）", value: $rule.repeatMinutes, format: .number)
            Text("每天填写 1440，每周填写 10080。按首次提醒时间循环，不补发已过去的提醒。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    private var pythonFields: some View {
        Group {
            HStack {
                TextField("Python 3 解释器", text: $rule.pythonExecutable)
                Button("选择…") { chooseInterpreter() }
            }
            HStack {
                TextField("检查间隔（秒）", value: $rule.checkIntervalSeconds, format: .number)
                TextField("冷却时间（秒）", value: $rule.cooldownSeconds, format: .number)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("条件脚本").fontWeight(.medium)
                    Spacer()
                    Button("导入 .py…", action: importPython)
                    Button("导出…", action: exportPython)
                    Button("试运行", action: testPython).disabled(testTask != nil)
                }
                TextEditor(text: $rule.pythonSource).font(.system(size: 12, design: .monospaced))
                    .scrollContentBackground(.hidden).padding(8)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .frame(height: 210).accessibilityLabel("Python 条件源码")
                if let testResult { Text(testResult).font(.caption).textSelection(.enabled) }
                Text("导入会保存源码副本。stdin 是计划上下文 JSON；stdout 输出 {\"trigger\": true, \"key\": \"本次事件标识\", \"title\": \"标题\", \"body\": \"内容\"}。相同 key 去重；省略 key 时仅在 false → true 时发送。编辑规则会重置去重记录。")
                    .font(.caption).foregroundStyle(.secondary)
                Text("代码以当前用户权限运行，可访问文件与网络。每次最多 10 秒；试运行会执行代码，但不发送通知。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func chooseInterpreter() {
        let panel = NSOpenPanel(); panel.message = "选择 Python 3 可执行文件"; panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { rule.pythonExecutable = url.path }
    }
    private func importPython() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [UTType(filenameExtension: "py") ?? .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= 200_000 else { throw LibraryError.invalidInput("Python 文件不能超过 200 KB。") }
                rule.pythonSource = try String(contentsOf: url, encoding: .utf8); error = nil; testResult = nil
            } catch { self.error = error.localizedDescription }
        }
    }
    private func exportPython() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "reminder.py"; panel.allowedContentTypes = [UTType(filenameExtension: "py") ?? .plainText]
        if panel.runModal() == .OK, let url = panel.url {
            do { try rule.pythonSource.write(to: url, atomically: true, encoding: .utf8) }
            catch { self.error = error.localizedDescription }
        }
    }
    private func testPython() {
        error = nil; testResult = nil
        let draft = rule, state = store.state
        testTask = Task {
            defer { testTask = nil }
            do {
                let input = try await Task.detached { try ReminderPython.context(state: state, now: Date(), lastSent: nil) }.value
                let result = try await ReminderPython.evaluate(rule: draft, input: input)
                try Task.checkCancellation()
                testResult = result.trigger ? "条件满足 · \(result.title ?? draft.name) · \(result.body ?? draft.body)" : "运行成功 · 条件未满足"
            } catch is CancellationError { }
            catch { self.error = error.localizedDescription }
        }
    }
    private func save() {
        do {
            guard libraryAtOpen == store.repository.root else { throw LibraryError.invalidInput("资料库已切换，请重新打开编辑窗口。") }
            if store.state.reminders.rules.first(where: { $0.id == rule.id }) != existingAtOpen {
                throw LibraryError.invalidInput("此提醒已在其他窗口更改，请关闭后重新编辑。")
            }
            try rule.validate(); try store.repository.saveReminder(rule)
            store.reload(); store.status = "提醒规则已保存"; dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
