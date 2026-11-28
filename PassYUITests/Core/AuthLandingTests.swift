import XCTest

/// First launch: the server is asked for first and nothing is preselected. Needs a fresh install (the core step starts
/// with one; this class sorts first).
final class AuthLandingTests: PassYUITestCase {
    // MARK: 01 Landing: server picker first, no preset
    /// Formerly `PassYFlowTests.test01_landingAsksForServerAndHasNoCloudPreset`.
    func test_landingAsksForServerAndHasNoCloudPreset() {
        let app = launchApp()
        let logIn = app.buttons["Log in"]
        XCTAssertTrue(waitFor(logIn), "intro screen shows 'Log in'")
        logIn.tap()
        // The region picker is presented automatically on first launch.
        XCTAssertTrue(waitFor(app.buttons["Self-hosted"].firstMatch), "region picker appears automatically")
        XCTAssertTrue(app.buttons["bitwarden.com"].exists, "US cloud offered")
        XCTAssertTrue(app.buttons["bitwarden.eu"].exists, "EU cloud offered")
        attach(app, "01-region-picker")
        XCTAssertTrue(chooseSelfHostedServer(app))
        XCTAssertTrue(waitFor(app.textFields["ServerUrlEntry"]), "server settings open")
        let preset = app.textFields["ServerUrlEntry"].value as? String ?? ""
        XCTAssertTrue(preset.isEmpty || preset == "Server URL", "no preset server URL, got \(preset)")
        attach(app, "01-server-settings")
        app.buttons["CancelButton"].firstMatch.tap()
        XCTAssertTrue(waitFor(app.buttons["RegionSelectorDropdown"]))
        XCTAssertTrue(app.buttons["RegionSelectorDropdown"].label.contains("Not set"))
        XCTAssertFalse(app.buttons["ContinueButton"].isEnabled, "continue disabled without email")
        attach(app, "01-landing-no-server")
    }

    // MARK: 02 Landing: cloud region
    func test_landingCloudRegionHidesCreateAccount() {
        let app = launchApp()
        if app.buttons["Log in"].waitForExistence(timeout: 5) { app.buttons["Log in"].tap() }
        let selector = app.buttons["RegionSelectorDropdown"]
        if !app.buttons["bitwarden.eu"].waitForExistence(timeout: 5) {
            XCTAssertTrue(waitFor(selector))
            selector.tap()
        }
        XCTAssertTrue(waitFor(app.buttons["bitwarden.eu"]))
        app.buttons["bitwarden.eu"].tap()
        XCTAssertTrue(waitUntil(10) { selector.label.contains("bitwarden.eu") }, selector.label)
        XCTAssertFalse(app.buttons["CreateAccountButton"].exists, "no registration for Bitwarden's cloud")
        attach(app, "02-landing-eu")
        // The app stays configured for the following tests: put the local test server back.
        selector.tap()
        XCTAssertTrue(chooseSelfHostedServer(app, timeout: 5))
        let server = app.textFields["ServerUrlEntry"]
        server.replaceText(TestAccount.server)
        app.buttons["SaveButton"].firstMatch.tap()
        XCTAssertTrue(waitUntil(10) { !server.exists && !needsTestServer(app) }, selector.label)
    }
}
