import Foundation

/// Security.framework can wait for a system prompt. Keep it off the main actor,
/// serialize writes/deletes, and let a cancelled UI operation stop waiting.
final class TeachingKeychainExecutor: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.teachshelf.teaching-keychain", qos: .userInitiated)

    func run<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        let request = Request<Value>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                request.install(continuation)
                queue.async {
                    guard !request.isFinished else { return }
                    request.finish(Result { try work() })
                }
            }
        } onCancel: {
            request.finish(.failure(CancellationError()))
        }
    }

    private final class Request<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var result: Result<Value, Error>?
        private var continuation: CheckedContinuation<Value, Error>?
        var isFinished: Bool { lock.lock(); defer { lock.unlock() }; return result != nil }
        func install(_ continuation: CheckedContinuation<Value, Error>) {
            lock.lock()
            if let result { lock.unlock(); continuation.resume(with: result) }
            else { self.continuation = continuation; lock.unlock() }
        }
        func finish(_ result: Result<Value, Error>) {
            lock.lock()
            guard self.result == nil else { lock.unlock(); return }
            self.result = result
            let continuation = self.continuation; self.continuation = nil
            lock.unlock()
            continuation?.resume(with: result)
        }
    }
}
