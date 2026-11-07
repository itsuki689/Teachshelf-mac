import SwiftUI
import WebKit
import TeachshelfCore

struct TeachingWebsiteSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var controller: TeachingWebsiteController
    @ViewState private var selectedID: UUID?
    @ViewState private var targetCourseID: UUID?
    @ViewState private var remoteInput = "411"
    @ViewState private var timeZone = "Asia/Shanghai"
    @ViewState private var includeHistory = false
    @ViewState private var includeMaterials = true
    @ViewState private var includeAssignments = true
    @ViewState private var includeExperiments = true
    @ViewState private var disconnectID: UUID?
    @ViewState private var showAllCourses = false

    init(controller: TeachingWebsiteController, initialCourseID: UUID?, connectionID: UUID?, showAllCourses: Bool = false) {
        _controller = StateObject(wrappedValue: controller)
        _targetCourseID = ViewState(initialValue: initialCourseID)
        _selectedID = ViewState(initialValue: connectionID)
        _showAllCourses = ViewState(initialValue: showAllCourses)
    }
    private var selected: TeachingConnection? { store.state.teachingConnections.first { $0.id == selectedID } }
    private var working: Bool { controller.updating || controller.reading }
    private var loginConnection: TeachingConnection? {
        selected ?? store.state.teachingConnections.first { connection in
            store.state.courses.contains { $0.id == connection.courseID && !$0.isArchived }
        }
    }

    var body: some View {
        SecondaryPanel(title: "教学网站", subtitle: "南京大学 · 课件、作业与实验", symbol: "globe", width: 1000, height: 660) {
            VStack(spacing: 0) {
            TeachingSessionControls(session: controller.client.loginSession, restore: {
                if let connection = loginConnection { controller.restoreLogin(connection) }
            }, retry: {
                if let connection = loginConnection { controller.restoreLogin(connection, retrySession: true) }
                else {
                    controller.showWeb = true; controller.status = "正在重新验证登录，请查看网页登录状态。"
                    controller.client.retryLogin()
                }
            }).disabled(working)
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        guard controller.prepareNavigation(to: nil, global: true) else { return }
                        showAllCourses = true; selectedID = nil
                    } label: {
                        Label("全部课程", systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity, alignment: .leading).padding(11)
                            .background(showAllCourses ? Color.primary.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    }.buttonStyle(.plain)
                    Text("已连接课程").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(store.state.teachingConnections) { connection in
                                Button {
                                    guard controller.prepareNavigation(to: connection.id) else { return }
                                    showAllCourses = false; selectedID = connection.id
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(store.courseName(connection.courseID)).font(.callout.weight(.medium)).lineLimit(2)
                                        Text(connection.lastSyncAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "尚未更新")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(11)
                                        .background(!showAllCourses && selectedID == connection.id ? Color.primary.opacity(0.08) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if controller.hasReview {
                        Text("切换课程会放弃未执行的清单。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        guard controller.prepareNavigation(to: nil) else { return }
                        showAllCourses = false; selectedID = nil; targetCourseID = nil
                    } label: {
                        Label("连接课程", systemImage: "plus")
                    }.buttonStyle(.bordered)
                }.padding(16).frame(width: 225).disabled(working)
                Divider()
                VStack(spacing: 14) {
                    if showAllCourses { globalHeader } else if let selected { connectedHeader(selected) } else { connectionHeader }
                    if controller.showWeb {
                        TeachingLoginView(client: controller.client).allowsHitTesting(!controller.updating).frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if controller.hasReview {
                        TeachingUpdateReviewView(controller: controller)
                    } else if showAllCourses { resultsView(nil)
                    } else if selected == nil {
                        if let preview = controller.preview { previewView(preview) }
                        else {
                            EmptyStateView(symbol: "globe", title: "连接课程，之后一键更新", detail: "在学校官方网页完成登录，打开课程首页后读取。已有的本地课程、资料和计划会保留。")
                        }
                    } else if let selected { resultsView(selected) }
                }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            }
        } actions: {
            if working { ProgressView().controlSize(.small) }
            Text(controller.status).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            Spacer()
            if working { Button(controller.reading ? "取消" : controller.checking ? "取消检查" : "取消更新") { controller.cancel() } }
            if controller.showWeb && !working {
                Button(controller.hasReview ? "返回更新清单（\(controller.proposals.count) 项）" : "返回更新记录") {
                    controller.showWeb = false
                }.buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("teaching.return-to-updates")
            }
            Button("完成") { controller.suspend(); dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
        }
            .interactiveDismissDisabled(working)
            .secondaryPanelDismissDisabled(working)
            .onDisappear { controller.suspend() }
            .onAppear {
                if controller.hasReview {
                    showAllCourses = controller.reviewIsGlobal
                    selectedID = showAllCourses ? nil : controller.reviewSources.first?.id
                } else if controller.client.loginSession.enabled, let connection = loginConnection {
                    controller.restoreLogin(connection)
                }
            }
            .onChange(of: controller.preview) { _, page in
                guard let page else { return }
                if let existing = existingConnection(for: page) { targetCourseID = existing.courseID }
                else {
                    let matches = TeachingCourseMatching.suggestions(for: page.title, courses: store.state.courses)
                    targetCourseID = matches.count == 1 && !matches[0].needsReview ? matches[0].courseID : nil
                }
            }
            .confirmationDialog("断开连接？资料、计划和文件会保留。", isPresented: Binding(get: { disconnectID != nil }, set: { if !$0 { disconnectID = nil } })) {
                Button("断开连接", role: .destructive) {
                    if let id = disconnectID { store.perform { try store.repository.disconnectTeachingWebsite(id) }; selectedID = nil }
                    disconnectID = nil
                }
            }
    }
    private var globalHeader: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("全局更新").font(.headline)
                Text("检查所有已连接且未归档的课程，汇总后确认。").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(controller.hasReview ? "重新检查全部课程" : "检查全部课程") { controller.check(store.state.teachingConnections, store: store, global: true) }
                .buttonStyle(.borderedProminent).disabled(working)
        }
    }
    private var connectionHeader: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("课程链接或编号", text: $remoteInput).textFieldStyle(.roundedBorder)
                Button("打开学校登录") {
                    let input = remoteInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    let id = TeachingWebsite.identifier(URL(string: input)) ?? input
                    guard !id.isEmpty, id.count <= 16, id.allSatisfy(\.isNumber) else { controller.status = "请输入教学网站课程链接或数字编号。"; return }
                    controller.openCourse(id)
                }.disabled(working)
                Button("读取当前课程") { controller.readCourse() }
                    .disabled(working)
            }
            if controller.preview != nil {
                HStack {
                    Text("已读取课程，可核对后连接。").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(controller.showWeb ? "查看连接预览" : "返回网页") { controller.showWeb.toggle() }.buttonStyle(.plain)
                }
            }
        }
    }
    private func previewView(_ page: TeachingPage) -> some View {
        let existing = existingConnection(for: page)
        let matches = TeachingCourseMatching.suggestions(for: page.title, courses: store.state.courses)
        return VStack(alignment: .leading, spacing: 15) {
            Text(page.title).font(.title3.weight(.semibold))
            if let existing {
                Label("已连接到 \(store.courseName(existing.courseID))", systemImage: "link")
                Text("打开已有连接，保留更新记录、资料与计划关联。").font(.caption).foregroundStyle(.secondary)
            } else {
            HStack {
                Text("绑定本地课程").font(.callout)
                ChoiceMenu("绑定本地课程", selection: $targetCourseID,
                    options: [ChoiceOption<UUID?>(value: nil, title: "选择课程")] + store.state.courses.filter { !$0.isArchived }.map {
                        ChoiceOption(value: Optional($0.id), title: [$0.name, $0.semester].filter { !$0.isEmpty }.joined(separator: " · "))
                    })
            }
            if !matches.isEmpty {
                HStack(spacing: 8) {
                    Text(matches.count == 1 && !matches[0].needsReview ? "匹配到现有课程" : "可能对应，请核对").font(.caption).foregroundStyle(.secondary)
                    ForEach(matches, id: \.courseID) { match in
                        Button(store.courseName(match.courseID)) { targetCourseID = match.courseID }
                            .font(.caption).buttonStyle(.bordered)
                    }
                }
            }
            Text("连接只添加网站来源，保留本地课程的名称、教师、颜色和课表。").font(.caption).foregroundStyle(.secondary)
            HStack {
                Text("网页时间使用").font(.callout)
                ChoiceMenu("网页时间使用", selection: $timeZone, options: [ChoiceOption(value: "Asia/Shanghai", title: "北京时间（Asia/Shanghai）"), ChoiceOption(value: "UTC", title: "UTC")])
            }
            HStack {
                Toggle("课件", isOn: $includeMaterials)
                Toggle("作业", isOn: $includeAssignments)
                Toggle("实验", isOn: $includeExperiments)
            }.toggleStyle(.checkbox)
            Toggle("同时导入已过期或已提交的历史作业", isOn: $includeHistory).toggleStyle(.checkbox)
            Text("作业按固定计划导入；明确的截止时间自动生成 DDL。网站没有执行时段时，不自动安排执行时间。")
                .font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(page.activities) { activity in
                        HStack {
                            Image(systemName: activity.kind == "assign" ? "checklist" : "folder")
                            Text(activity.title).lineLimit(2)
                            Spacer(); Text(activity.section).foregroundStyle(.secondary)
                        }.font(.caption).padding(.vertical, 4)
                    }
                }
            }.frame(maxHeight: .infinity)
            HStack {
                Text("\(page.activities.count) 个条目 · 文件将归入「教学网站」文件夹").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let existing {
                    Button("打开已有连接") { openConnection(existing, status: "已打开现有连接，未重复添加课程或资料。") }.appPrimaryButton()
                } else {
                Button("确认连接") {
                    guard let targetCourseID else { return }
                    var connection = TeachingConnection(courseID: targetCourseID, remoteCourseID: page.courseID, remoteTitle: page.title, accountID: page.accountID, timeZone: timeZone)
                    connection.includeHistory = includeHistory; connection.includeMaterials = includeMaterials
                    connection.includeAssignments = includeAssignments; connection.includeExperiments = includeExperiments
                    do {
                        let saved = try store.repository.connectTeachingCourse(connection)
                        store.reload(); openConnection(saved, status: "已连接现有课程，正在检查资料、作业及完成状态。")
                    } catch { controller.status = error.localizedDescription }
                }.appPrimaryButton().disabled(!store.state.courses.contains { $0.id == targetCourseID && !$0.isArchived } || (!includeMaterials && !includeAssignments && !includeExperiments))
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    private func existingConnection(for page: TeachingPage) -> TeachingConnection? {
        store.state.teachingConnections.first { $0.accountID == page.accountID && $0.remoteCourseID == page.courseID }
    }
    private func openConnection(_ connection: TeachingConnection, status: String) {
        selectedID = connection.id; showAllCourses = false
        controller.preview = nil; controller.showWeb = false; controller.status = status
        controller.check([connection], store: store)
    }
    private func connectedHeader(_ connection: TeachingConnection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(connection.remoteTitle).font(.headline).lineLimit(1)
                    Text("绑定到 \(store.courseName(connection.courseID))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("登录／查看来源") { controller.openCourse(connection.remoteCourseID) }.disabled(working)
                Button { controller.check([connection], store: store) } label: { Label(controller.hasReview ? "重新检查" : "检查更新", systemImage: "arrow.clockwise") }
                    .buttonStyle(.borderedProminent).disabled(working || store.state.courses.first { $0.id == connection.courseID }?.isArchived == true)
                ActionMenu(title: "连接设置", symbol: "ellipsis", items: [
                    ActionMenuItem(title: "同步课件", checked: connection.includeMaterials) { option(connection, \.includeMaterials).wrappedValue.toggle() },
                    ActionMenuItem(title: "同步作业", checked: connection.includeAssignments) { option(connection, \.includeAssignments).wrappedValue.toggle() },
                    ActionMenuItem(title: "同步实验", checked: connection.includeExperiments) { option(connection, \.includeExperiments).wrappedValue.toggle() },
                    ActionMenuItem(title: "包含历史作业", checked: connection.includeHistory) { option(connection, \.includeHistory).wrappedValue.toggle() },
                    ActionMenuItem(title: "重新加入已忽略的条目", symbol: "arrow.uturn.backward", separatorBefore: true) {
                        store.perform { try store.repository.restoreIgnoredTeachingItems(connection.id) }
                    },
                    ActionMenuItem(title: "断开连接…", symbol: "link", destructive: true) { disconnectID = connection.id }
                ]).disabled(working || controller.hasReview)
            }
        }
    }
    private func option(_ connection: TeachingConnection, _ key: WritableKeyPath<TeachingConnection, Bool>) -> Binding<Bool> {
        Binding(get: { connection[keyPath: key] }, set: { value in
            var edited = connection; edited[keyPath: key] = value
            store.perform { try store.repository.saveTeachingConnection(edited) }
        })
    }
    private func resultsView(_ connection: TeachingConnection?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach((connection?.items ?? []).filter { $0.pendingDeadline != nil }) { link in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(link.title).font(.callout.weight(.semibold))
                        Text("网站截止时间：\(link.pendingDeadline?.text.isEmpty == false ? link.pendingDeadline!.text : "未设置")").font(.caption)
                        Text("本地：\(store.state.tasks.first { $0.id == link.localID }?.deadline?.formatted(date: .abbreviated, time: .shortened) ?? "未设置")").font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("采用网站时间") { if let connection { resolve(connection.id, link.id, true) } }
                            Button("保留本地时间") { if let connection { resolve(connection.id, link.id, false) } }
                        }.disabled(working)
                    }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
                let messages = controller.messages.isEmpty ? (connection?.messages ?? store.state.teachingConnections.flatMap { source in source.messages.map { message in
                    var named = message; named.text = source.remoteTitle + " · " + message.text; return named
                } }) : controller.messages
                if messages.isEmpty {
                    Label("检查课件和作业，确认清单后再更新。", systemImage: "arrow.clockwise").foregroundStyle(.secondary).padding(.top, 55)
                } else {
                    ForEach(messages) { message in
                        Label(message.text, systemImage: message.isIssue ? "exclamationmark.circle" : "checkmark.circle")
                            .font(.caption).foregroundStyle(message.isIssue ? Color.orange : Color.secondary)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func resolve(_ connectionID: UUID, _ key: String, _ useWebsite: Bool) {
        store.perform { try store.repository.resolveTeachingDeadline(connectionID: connectionID, key: key, useWebsite: useWebsite) }
    }
}

private struct TeachingSessionControls: View {
    @ObservedObject var session: TeachingLoginSession
    let restore: () -> Void
    let retry: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Toggle("记住此设备登录", isOn: Binding(get: { session.enabled }, set: { value in
                Task { await session.setEnabled(value); if value { restore() } }
            })).toggleStyle(.checkbox)
                .help("静默保存和恢复本机钥匙串中的教学网站会话，不弹出系统授权。无法访问时仍可在网页登录。保存的会话最多保留 7 天，成功验证后续期；学校要求验证时需手动完成。")
            Text(session.status).font(.caption).foregroundStyle(session.hasIssue ? Color.orange : Color.secondary).lineLimit(2)
            Spacer(minLength: 0)
            if session.hasIssue { Button("重试钥匙串", action: retry).controlSize(.small) }
        }.padding(.horizontal, 20).padding(.bottom, 14)
    }
}

private struct TeachingLoginView: View {
    @ObservedObject var client: TeachingWebClient
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                if client.loading { ProgressView().controlSize(.small) }
                Text(client.address.isEmpty ? "南京大学官方网页" : client.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(client.loginState.label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            TeachingOfficialWebView(webView: client.webView).overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary) }
            Text(client.notice).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct TeachingOfficialWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
