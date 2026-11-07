import Foundation
import LocalAuthentication
import Security
import Testing
@testable import Teachshelf

@Suite(.serialized) struct SilentKeychainAccessTests {
    @Test func silentScopeSuppressesLegacyAndModernUIAndRestoresAfterFailure() throws {
        func allowed() -> Bool {
            var value: DarwinBoolean = false
            #expect(SecKeychainGetUserInteractionAllowed(&value) == errSecSuccess)
            return value.boolValue
        }
        let original = allowed()
        let context = try #require(SilentKeychainAccess.authenticationOptions()[kSecUseAuthenticationContext as String] as? LAContext)
        #expect(context.interactionNotAllowed)
        try SilentKeychainAccess.perform {
            #expect(!allowed())
            try SilentKeychainAccess.perform { #expect(!allowed()) }
            #expect(!allowed())
        }
        #expect(allowed() == original)
        struct Expected: Error {}
        do {
            try SilentKeychainAccess.perform {
                #expect(!allowed())
                throw Expected()
            }
            Issue.record("Expected the operation's error")
        } catch is Expected { }
        #expect(allowed() == original)
    }
}
