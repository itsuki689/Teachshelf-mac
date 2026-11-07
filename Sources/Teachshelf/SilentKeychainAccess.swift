import Foundation
import LocalAuthentication
import Security

/// File-based login keychains ignore SecItem's UI option on some macOS versions.
/// Serialize all app-owned access while suppressing legacy dialogs, restoring the
/// process setting afterwards. A failed suppression never runs the operation.
enum SilentKeychainAccess {
    private static let lock = NSRecursiveLock()

    static func authenticationOptions() -> [String: Any] {
        let context = LAContext()
        context.interactionNotAllowed = true
        return [kSecUseAuthenticationContext as String: context]
    }

    static func perform<Value>(_ operation: () throws -> Value) throws -> Value {
        lock.lock(); defer { lock.unlock() }
        var previouslyAllowed: DarwinBoolean = false
        var status = SecKeychainGetUserInteractionAllowed(&previouslyAllowed)
        guard status == errSecSuccess else { throw AccessError(status: status) }
        status = SecKeychainSetUserInteractionAllowed(false)
        guard status == errSecSuccess else { throw AccessError(status: status) }
        defer { SecKeychainSetUserInteractionAllowed(previouslyAllowed.boolValue) }
        return try operation()
    }

    struct AccessError: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "无法静默访问钥匙串（\(status)），已跳过本次访问。" }
    }
}
