import AppKit
import CryptoKit
import UserNotifications
import TeachshelfCore

struct ReminderNotification: Equatable {
    let id: String
    let title: String
    let body: String
    let sound: Bool
    let fireAt: Date
    let libraryID: String
    var signature: String { Self.hash("\(title)\n\(body)\n\(sound)\n\(fireAt.timeIntervalSinceReferenceDate)") }
    static let prefix = "teachshelf.reminder."
    static func hash(_ value: String) -> String { SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined() }
    init(_ value: ScheduledReminder, libraryID: String) {
        self.libraryID = libraryID
        id = Self.prefix + Self.hash(libraryID + value.id)
        title = value.title; body = value.body; sound = value.sound; fireAt = value.fireAt
    }
}

@MainActor protocol ReminderNotificationClient: AnyObject {
    func authorization() async -> UNAuthorizationStatus
    func requestAuthorization() async throws -> Bool
    func pending() async -> [String: String]
    func remove(_ ids: [String])
    func add(_ notification: ReminderNotification) async throws
}

@MainActor final class SystemReminderNotifications: NSObject, ReminderNotificationClient, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    var onOpen: ((String) -> Void)?
    override init() { super.init(); center.delegate = self }
    func authorization() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }
    func requestAuthorization() async throws -> Bool { try await center.requestAuthorization(options: [.alert, .sound]) }
    func pending() async -> [String: String] {
        let requests = await center.pendingNotificationRequests()
        return Dictionary(uniqueKeysWithValues: requests.filter { $0.identifier.hasPrefix(ReminderNotification.prefix) }
            .map { ($0.identifier, $0.content.userInfo["signature"] as? String ?? "") })
    }
    func remove(_ ids: [String]) { center.removePendingNotificationRequests(withIdentifiers: ids) }
    func add(_ n: ReminderNotification) async throws {
        let content = UNMutableNotificationContent()
        content.title = n.title; content.body = n.body
        content.sound = n.sound ? .default : nil
        content.userInfo = ["signature": n.signature, "library_id": n.libraryID]
        let trigger: UNNotificationTrigger? = n.fireAt <= Date() ? nil
            : UNTimeIntervalNotificationTrigger(timeInterval: max(1, n.fireAt.timeIntervalSinceNow), repeats: false)
        try await center.add(UNNotificationRequest(identifier: n.id, content: content, trigger: trigger))
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void) {
        let library = response.notification.request.content.userInfo["library_id"] as? String ?? ""
        Task { @MainActor [weak self] in self?.onOpen?(library); completionHandler() }
    }
}

@MainActor final class ReminderController: ObservableObject {
    @Published private(set) var authorization: UNAuthorizationStatus = .notDetermined
    @Published private(set) var upcoming: [ScheduledReminder] = []
    @Published private(set) var status = "正在检查通知权限…"
    @Published private(set) var ruleStatus: [UUID: String] = [:]
    private weak var store: AppStore?
    private let client: ReminderNotificationClient
    private var timer: Task<Void, Never>?
    private var worker: Task<Void, Never>?
    private var generation = 0
    private var needsRefresh = false
    private var permissionRequested = false
    private var root: URL?
    private var runtime: [String: Runtime] = [:]
    private var runtimeError: String?
    private var lastChecks: [UUID: Date] = [:]
    private struct Runtime: Codable {
        var revision: String
        var history = ReminderPythonHistory()
    }

    init(store: AppStore, client: ReminderNotificationClient? = nil, startAutomatically: Bool = true) {
        self.store = store; self.client = client ?? SystemReminderNotifications()
        if let system = self.client as? SystemReminderNotifications {
            system.onOpen = { [weak store] library in
                guard let store, ReminderMCPService(repository: store.repository).libraryID == library else { return }
                NSApp.activate(ignoringOtherApps: true); store.navigate(to: .reminders)
            }
        }
        if startAutomatically {
            requestRefresh()
            timer = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(15))
                    guard !Task.isCancelled else { return }
                    self?.requestRefresh(invalidate: false)
                }
            }
        }
    }
    deinit { timer?.cancel(); worker?.cancel() }
    func stop() async {
        timer?.cancel(); timer = nil
        worker?.cancel()
        await worker?.value
        worker = nil
    }
    var authorized: Bool { authorization == .authorized || authorization == .provisional }
    var permissionLabel: String {
        switch authorization {
        case .authorized, .provisional: return "系统通知已允许"
        case .denied: return "系统通知未允许"
        default: return "尚未授权系统通知"
        }
    }
    func requestRefresh(invalidate: Bool = true) {
        if invalidate { generation += 1 }
        needsRefresh = true
        guard worker == nil else { return }
        worker = Task { [weak self] in
            while let self, self.needsRefresh, !Task.isCancelled {
                self.needsRefresh = false
                await self.refresh()
            }
            self?.worker = nil
        }
    }
    func enableNotifications() async {
        do { _ = try await client.requestAuthorization(); requestRefresh() }
        catch { status = error.localizedDescription }
    }
    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { NSWorkspace.shared.open(url) }
    }
    func sendTest() async {
        if !authorized { await enableNotifications() }
        authorization = await client.authorization()
        guard authorized, let store else {
            status = "请先在系统设置中允许课屿发送通知。"; return
        }
        do {
            let request = ScheduledReminder(id: "test-\(UUID())", ruleID: UUID(), fireAt: Date(), title: "课屿提醒已就绪", body: "这是一条 macOS 系统测试通知。", sound: true)
            try await client.add(ReminderNotification(request, libraryID: ReminderMCPService(repository: store.repository).libraryID))
            status = "测试通知已提交；显示方式受系统通知与专注模式设置影响。"
        } catch { status = error.localizedDescription }
    }

    /// Serialized; stale work after an edit/library switch is discarded and reconciled again.
    func refresh(now: Date = Date()) async {
        guard let store, !store.isBusy else { return }
        let repository = store.repository, state = store.state, expected = generation
        let libraryID = ReminderMCPService(repository: repository).libraryID
        func current() -> Bool { store.repository === repository && generation == expected && !Task.isCancelled }
        do {
            if root != repository.root || runtimeError != nil {
                root = repository.root; runtime = [:]; lastChecks = [:]; ruleStatus = [:]
                let url = repository.root.appendingPathComponent(".reminder-runtime.json")
                do {
                    if FileManager.default.fileExists(atPath: url.path) { runtime = try JSONDecoder().decode([String: Runtime].self, from: Data(contentsOf: url)) }
                    runtimeError = nil
                } catch { runtimeError = "Python 去重记录无法读取，已暂停脚本检查并保留原文件：\(error.localizedDescription)" }
            }
            authorization = await client.authorization()
            guard current() else { return }
            if state.reminders.enabled, authorization == .notDetermined, !permissionRequested {
                permissionRequested = true
                _ = try await client.requestAuthorization()
                authorization = await client.authorization()
                guard current() else { return }
            }
            let scheduled = await Task.detached(priority: .utility) { ReminderPlanner.upcoming(in: state, now: now) }.value
            guard current() else { return }
            upcoming = scheduled
            let desired = authorized ? scheduled.map { ReminderNotification($0, libraryID: libraryID) } : []
            let pending = await client.pending()
            guard current() else { return }
            let ids = Set(desired.map(\.id))
            client.remove(pending.keys.filter { !ids.contains($0) })
            for value in desired where pending[value.id] != value.signature {
                guard current() else { return }
                // A request that passed while this cycle was preparing must not be replayed.
                guard value.fireAt > Date() else { continue }
                try await client.add(value)
            }
            guard current() else { return }
            status = !state.reminders.enabled ? "提醒已暂停" : (authorized ? "已排程 \(desired.count) 条系统通知" : "允许系统通知后，提醒会自动排程")
            guard state.reminders.enabled, authorized else { return }
            if let runtimeError { status += "；" + runtimeError; return }
            let validIDs = Set(state.reminders.rules.map { $0.id.uuidString })
            runtime = runtime.filter { validIDs.contains($0.key) }
            for rule in state.reminders.rules where rule.enabled && rule.kind == .python {
                guard current() else { return }
                if let last = lastChecks[rule.id], now.timeIntervalSince(last) < Double(rule.checkIntervalSeconds) { continue }
                lastChecks[rule.id] = now
                do {
                    let revision = try ReminderMCPService.revision(ReminderSettings(rules: [rule]))
                    var record = runtime[rule.id.uuidString].flatMap { $0.revision == revision ? $0 : nil } ?? Runtime(revision: revision)
                    guard record.history.sentKeys.count < 10_000 else { throw LibraryError.invalidInput("去重记录已达 10000 条；请编辑规则以开始新的记录周期。") }
                    let input = try await Task.detached(priority: .utility) { try ReminderPython.context(state: state, now: now, lastSent: record.history.lastSent) }.value
                    let result = try await ReminderPython.evaluate(rule: rule, input: input)
                    guard current(), !store.isBusy else { return }
                    let sent = record.history.shouldSend(result, now: now, cooldown: rule.cooldownSeconds)
                    if sent {
                        let value = ScheduledReminder(id: "python-\(rule.id)-\(UUID())", ruleID: rule.id, fireAt: Date(),
                            title: result.title ?? (rule.title.isEmpty ? rule.name : rule.title),
                            body: result.body ?? (rule.body.isEmpty ? "自定义条件已满足" : rule.body), sound: rule.sound)
                        try await client.add(ReminderNotification(value, libraryID: libraryID))
                        guard current() else { return }
                    }
                    record.history.record(result, sent: sent, at: now)
                    runtime[rule.id.uuidString] = record
                    try JSONEncoder().encode(runtime).write(to: repository.root.appendingPathComponent(".reminder-runtime.json"), options: .atomic)
                    ruleStatus[rule.id] = "\(now.formatted(date: .omitted, time: .standard)) · " + (sent ? "已发送通知" : (result.trigger ? "条件满足 · 已去重或冷却中" : "条件未满足"))
                } catch { ruleStatus[rule.id] = error.localizedDescription }
            }
        } catch { status = "提醒错误：\(error.localizedDescription)" }
    }
}
