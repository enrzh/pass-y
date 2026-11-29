import XCTest

@testable import BitwardenShared

class BitwardenDeepLinkConstantsTests: BitwardenTestCase {
    // MARK: Tests

    /// `accountSecurity` has the expected deep link value.
    func test_accountSecurity_value() {
        XCTAssertEqual(BitwardenDeepLinkConstants.accountSecurity, "bitwarden://settings/account_security")
    }

    /// `ssoCookieVendor` has the expected deep link base URL.
    func test_ssoCookieVendor_value() {
        XCTAssertEqual(BitwardenDeepLinkConstants.ssoCookieVendor, "bitwarden://sso-cookie-vendor")
    }
}
