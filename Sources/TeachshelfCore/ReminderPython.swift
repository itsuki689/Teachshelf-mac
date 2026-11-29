import Foundation
import CoreFoundation
import Darwin

public struct ReminderPythonResult: Sendable {
    public var trigger: Bool
    public var key: String?
    public var title: String?
    public var body: String?

    public static func parse(_ data: Data) throws -> ReminderPythonResult {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let flag = value["trigger"] as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID(),
              Set(value.keys).isSubset(of: ["trigger", "key", "title", "body"]) else {
            throw LibraryError.invalidInput("Python 必须输出一个 JSON 对象，包含布尔值 trigger，可选 key、title、body。")
        }
        for (key, limit) in [("key", 500), ("title", 500), ("body", 4000)] {
            if let raw = value[key], !(raw is String && (raw as! String).count <= limit) {
                throw LibraryError.invalidInput("Python 输出的 \(key) 必须为字符串且不超过 \(limit) 字。")
            }
        }
        return ReminderPythonResult(trigger: flag.boolValue, key: value["key"] as? String,
            title: value["title"] as? String, body: value["body"] as? String)
    }
}

/// Persist only successful deliveries. A repeated key never fires again until its rule is edited.
public struct ReminderPythonHistory: Codable, Sendable {
    public var wasTrue = false
    public var lastSent: Date?
    public var sentKeys: Set<String> = []
    public init() {}
    public func shouldSend(_ result: ReminderPythonResult, now: Date, cooldown: Int) -> Bool {
        guard result.trigger, lastSent.map({ now.timeIntervalSince($0) >= Double(cooldown) }) ?? true else { return false }
        if let key = result.key, !key.isEmpty { return !sentKeys.contains(key) }
        return !wasTrue
    }
    public mutating func record(_ result: ReminderPythonResult, sent: Bool, at date: Date) {
        if !result.trigger { wasTrue = false }
        if sent {
            wasTrue = true; lastSent = date
            if let key = result.key, !key.isEmpty { sentKeys.insert(key) }
        }
    }
}

public enum ReminderPython {
    public static func context(state: LibraryState, now: Date, lastSent: Date?) throws -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = PlanCalendar.calendar.timeZone
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let plans = try JSONSerialization.jsonObject(with: encoder.encode(state.tasks))
        let events = ReminderPlanner.occurrences(in: state, from: now.addingTimeInterval(-86400), through: now.addingTimeInterval(7 * 86400))
        let occurrences: [[String: Any]] = events.map { ["id": $0.id, "plan_id": $0.planID?.uuidString as Any? ?? NSNull(),
            "course_id": $0.courseID?.uuidString as Any? ?? NSNull(), "title": $0.title,
            "starts_at": formatter.string(from: $0.startsAt), "location": $0.location] }
        return try JSONSerialization.data(withJSONObject: ["now": formatter.string(from: now), "timezone": "Asia/Shanghai",
            "last_sent_at": lastSent.map(formatter.string) as Any? ?? NSNull(), "plans": plans, "occurrences": occurrences,
            "courses": state.courses.map { ["id": $0.id.uuidString, "name": $0.name] }], options: [.sortedKeys])
    }

    public static func evaluate(rule: ReminderRule, input: Data, timeout: TimeInterval = 10) async throws -> ReminderPythonResult {
        let task = Task.detached(priority: .utility) { try run(rule: rule, input: input, timeout: timeout) }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private static func run(rule: ReminderRule, input: Data, timeout: TimeInterval) throws -> ReminderPythonResult {
        try Task.checkCancellation(); try rule.validate()
        guard FileManager.default.isExecutableFile(atPath: rule.pythonExecutable) else {
            throw LibraryError.invalidInput("找不到 Python 解释器：\(rule.pythonExecutable)。请安装 Python 3 或选择其他解释器。")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("TeachshelfReminder-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("condition.py"), stdin = directory.appendingPathComponent("input.json")
        let stdout = directory.appendingPathComponent("output.json"), stderr = directory.appendingPathComponent("error.txt")
        try Data(rule.pythonSource.utf8).write(to: script); try input.write(to: stdin)
        try Data().write(to: stdout); try Data().write(to: stderr)
        let inputFile = try FileHandle(forReadingFrom: stdin), outputFile = try FileHandle(forWritingTo: stdout), errorFile = try FileHandle(forWritingTo: stderr)
        defer { try? inputFile.close(); try? outputFile.close(); try? errorFile.close() }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: rule.pythonExecutable)
        // A private process group lets timeout/cancellation also stop subprocesses.
        process.arguments = ["-u", "-c", "import os, runpy, sys; os.setpgid(0, 0); runpy.run_path(sys.argv[1], run_name='__main__')", script.path]
        process.currentDirectoryURL = directory
        process.standardInput = inputFile; process.standardOutput = outputFile; process.standardError = errorFile
        try process.run()
        defer {
            if process.isRunning {
                let pid = process.processIdentifier
                if getpgid(pid) == pid { kill(-pid, SIGKILL) } else { kill(pid, SIGKILL) }
                process.waitUntilExit()
            }
        }
        let start = ProcessInfo.processInfo.systemUptime
        while process.isRunning {
            try Task.checkCancellation()
            guard ProcessInfo.processInfo.systemUptime - start < timeout else { throw LibraryError.invalidInput("Python 检查超时（\(Int(timeout)) 秒），已停止。") }
            for url in [stdout, stderr] {
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size <= 1_048_576 else { throw LibraryError.invalidInput("Python 输出超过 1 MB，已停止。") }
            }
            Thread.sleep(forTimeInterval: 0.025)
        }
        process.waitUntilExit()
        try Task.checkCancellation()
        if process.terminationStatus != 0 {
            let handle = try FileHandle(forReadingFrom: stderr)
            defer { try? handle.close() }
            let error = String(decoding: try handle.read(upToCount: 2000) ?? Data(), as: UTF8.self)
            throw LibraryError.invalidInput("Python 退出码 \(process.terminationStatus)：\(error)")
        }
        let handle = try FileHandle(forReadingFrom: stdout)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 1_048_577) ?? Data()
        guard data.count <= 1_048_576 else { throw LibraryError.invalidInput("Python 输出超过 1 MB。") }
        return try ReminderPythonResult.parse(data)
    }
}
