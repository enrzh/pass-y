import BitwardenKit
import BitwardenResources
import XCTest

class LanguageOptionTests: BitwardenTestCase {
    // MARK: Tests

    /// `allCases` returns the expected result.
    func test_allCases() {
        let allCases = LanguageOption.allCases
        XCTAssertEqual(allCases.first, .default)
        XCTAssertEqual(allCases[1], .custom(languageCode: "ar"))
        XCTAssertEqual(allCases.count, 15) // "default" + the 14 shipped languages
        XCTAssertFalse(allCases.contains(.custom(languageCode: "en-GB")))
        XCTAssertFalse(allCases.contains(.custom(languageCode: "th")))
    }

    /// `init` returns the correct values.
    func test_init() {
        XCTAssertEqual(LanguageOption(nil), .default)
        XCTAssertEqual(LanguageOption("de"), .custom(languageCode: "de"))
    }

    /// `init` falls back to the system default for a language that is no longer shipped.
    func test_init_unknownLanguage() {
        XCTAssertEqual(LanguageOption("th"), .default)
        XCTAssertEqual(LanguageOption("en-GB"), .default)
        XCTAssertEqual(LanguageOption("nn-NO"), .default)
        XCTAssertEqual(LanguageOption(""), .default)
    }

    /// `title` returns the correct string.
    func test_title() {
        XCTAssertEqual(LanguageOption.default.title, Localizations.defaultSystem)
        XCTAssertEqual(LanguageOption.custom(languageCode: "de").title, "Deutsch")
    }

    /// `value` returns the correct string.
    func test_value() {
        XCTAssertNil(LanguageOption.default.value)
        XCTAssertEqual(LanguageOption.custom(languageCode: "de").value, "de")
    }
}
