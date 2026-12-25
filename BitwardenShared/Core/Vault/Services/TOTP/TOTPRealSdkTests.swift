import BitwardenKit
import BitwardenSdk
import Foundation
import Testing

@testable import BitwardenShared

/// TOTP codes calculated by the real SDK (no mock), as the app shows them.
struct TOTPRealSdkTests {
    // MARK: Tests

    /// 10-digit codes are not cut off by a 32-bit overflow (bitwarden/sdk-internal#1474, wrong before SDK
    /// 4.0.0-10889). The first date gives the right code with and without the overflow, the second only without.
    @Test(arguments: [
        ("2026-09-13T14:11:41Z", "1592453751"),
        ("2026-09-13T14:12:11Z", "1375459528"),
    ])
    func generateTOTPCode_tenDigits(date: String, code: String) throws {
        let key = "otpauth://totp/test-account?secret=F5ISM4FV3R2KRPEBTSUPDJAKXNNBUKQJ&algorithm=SHA512&digits=10"
        let result = try generate(key, date: #require(ISO8601DateFormatter().date(from: date)))
        #expect(result.code == code)
        #expect(result.period == 30)
    }

    /// The SHA-1 test vectors of RFC 6238 (appendix B), with 8 and 6 digits.
    @Test(arguments: [
        (59, 8, "94287082"),
        (1_111_111_109, 8, "07081804"),
        (1_234_567_890, 8, "89005924"),
        (20_000_000_000, 8, "65353130"),
        (59, 6, "287082"),
        (1_111_111_109, 6, "081804"),
    ])
    func generateTOTPCode_rfc6238(seconds: Int, digits: Int, code: String) throws {
        let key = "otpauth://totp/test-account?secret=GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ&digits=\(digits)"
        #expect(try generate(key, date: Date(timeIntervalSince1970: TimeInterval(seconds))).code == code)
    }

    // MARK: Private

    private func generate(_ key: String, date: Date) throws -> TOTPCodeModel {
        let client: BitwardenSdkClient = Client(
            tokenProvider: NoTokens(),
            settings: nil,
            managedSettings: ManagedSettingsBindingClient(),
        )
        return try client.vault().generateTOTPCode(for: key, date: date)
    }
}

/// The code calculation needs no server.
private final class NoTokens: ClientManagedTokens, @unchecked Sendable {
    func getAccessToken() async -> String? { nil }
}
