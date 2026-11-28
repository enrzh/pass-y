import BitwardenKit
import XCTest

import BitwardenResources
@testable import BitwardenShared

class RegionTypeTests: BitwardenTestCase {
    // MARK: Tests

    /// `authCallbackHost` is `nil` for every region: Pass-Y has no associated domain for Bitwarden's hosts.
    func test_authCallbackHost() {
        for region in RegionType.allCases {
            XCTAssertNil(region.authCallbackHost)
        }
    }

    /// `isBitwardenCloud` is true only for the regions Bitwarden operates.
    func test_isBitwardenCloud() {
        XCTAssertTrue(RegionType.europe.isBitwardenCloud)
        XCTAssertTrue(RegionType.gov.isBitwardenCloud)
        XCTAssertTrue(RegionType.unitedStates.isBitwardenCloud)
        XCTAssertFalse(RegionType.internal.isBitwardenCloud)
        XCTAssertFalse(RegionType.selfHosted.isBitwardenCloud)
    }

    /// `getter:localizedName` returns the correct values.
    func test_localizedName() {
        XCTAssertEqual(RegionType.europe.localizedName, Localizations.eu)
        XCTAssertEqual(RegionType.gov.localizedName, Localizations.gov)
        XCTAssertEqual(RegionType.internal.localizedName, "Internal")
        XCTAssertEqual(RegionType.selfHosted.localizedName, Localizations.selfHosted)
        XCTAssertEqual(RegionType.unitedStates.localizedName, Localizations.us)
    }

    /// `getter:baseURLDescription` returns the correct values.
    func test_baseURLDescription() {
        XCTAssertEqual(RegionType.europe.baseURLDescription, "bitwarden.eu")
        XCTAssertEqual(RegionType.gov.baseURLDescription, "bitwarden-gov.com")
        XCTAssertEqual(RegionType.internal.baseURLDescription, Localizations.selfHosted)
        XCTAssertEqual(RegionType.selfHosted.baseURLDescription, Localizations.selfHosted)
        XCTAssertEqual(RegionType.unitedStates.baseURLDescription, "bitwarden.com")
    }

    /// `getter:defaultURLs` returns the correct values.
    func test_defaultURLs() {
        XCTAssertEqual(RegionType.europe.defaultURLs?.api?.absoluteString, "https://api.bitwarden.eu")
        XCTAssertEqual(RegionType.gov.defaultURLs?.api?.absoluteString, "https://api.bitwarden-gov.com")
        XCTAssertNil(RegionType.internal.defaultURLs)
        XCTAssertNil(RegionType.selfHosted.defaultURLs)
        XCTAssertEqual(RegionType.unitedStates.defaultURLs?.api?.absoluteString, "https://api.bitwarden.com")
    }

    /// `getter:errorReporterName` returns the correct values.
    func test_errorReporterName() {
        XCTAssertEqual(RegionType.europe.errorReporterName, "EU")
        XCTAssertEqual(RegionType.gov.errorReporterName, "Gov")
        XCTAssertEqual(RegionType.internal.errorReporterName, "Internal")
        XCTAssertEqual(RegionType.selfHosted.errorReporterName, "Self-Hosted")
        XCTAssertEqual(RegionType.unitedStates.errorReporterName, "US")
    }

    /// `getter:isUserSelectable` is true for the US and EU clouds and self-hosted.
    func test_isUserSelectable() {
        XCTAssertTrue(RegionType.europe.isUserSelectable)
        XCTAssertFalse(RegionType.gov.isUserSelectable)
        XCTAssertFalse(RegionType.internal.isUserSelectable)
        XCTAssertTrue(RegionType.selfHosted.isUserSelectable)
        XCTAssertTrue(RegionType.unitedStates.isUserSelectable)
    }

    /// `userSelectableCases` returns the user-facing regions in display order.
    func test_userSelectableCases() {
        XCTAssertEqual(RegionType.userSelectableCases, [.unitedStates, .europe, .selfHosted])
    }
}
