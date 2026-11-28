import XCTest

/// End to end: the iCloud offline copy against the throwaway Vaultwarden. In `Manual/`, so `ui_chain.sh` (Core, Full) does
/// not run it: it needs a stopped server between the steps. The Simulator
/// has no iCloud account, so the app runs with the DEBUG argument `-PassYOfflineCopyDirectory <dir>` (a host folder,
/// `TEST_RUNNER_PASSY_OFFLINE_COPY_DIR`; it survives an uninstall of the app).
///
/// Run in order, each with `-only-testing`:
/// 1. `test_offlineCopy_1_turnOn`: log in, create an item in the app, Settings > Vault > iCloud offline copy on, wait for
///    "Last saved to iCloud" (stays signed in). The copy file must be in the folder afterwards.
/// 1b. `test_offlineCopy_1b_germanSettings`: the switch and its footer in German.
/// 2. Stop the Vaultwarden.
/// 3. `test_offlineCopy_2_openOffline`: lock (the unlock screen offers the copy), log out, landing > Open iCloud
///    offline copy, a wrong password fails, the master password opens the copy, the seeded and the app-created items are listed, a detail page shows a code.
/// 4. `test_offlineCopy_3_german` (any time after 1, also after an uninstall and reinstall): the same pages in German.
final class OfflineCopyTests: PassYUITestCase {
    /// The folder used instead of the iCloud container.
    static let directory = ProcessInfo.processInfo.environment["PASSY_OFFLINE_COPY_DIR"] ?? "/tmp/passy-offline-copy"

    /// The name of the item created in the app (gets a per-item key from the app's SDK).
    static let appItemName = "Offline Copy App Item"

    /// The launch arguments of the tests.
    func launch(_ extra: [String] = []) -> XCUIApplication {
        launchApp(extraArguments: ["-PassYOfflineCopyDirectory", Self.directory] + extra)
    }

    func test_offlineCopy_1_turnOn() throws {
        let app = launch()
        ensureUnlockedVault(app)

        // An item created by the app itself.
        app.buttons["AddItemFloatingActionButton"].tap()
        tapNewLoginMenuItem(app)
        let name = app.textFields["ItemNameEntry"]
        XCTAssertTrue(waitFor(name))
        app.dismissNewLoginCard()
        name.replaceText(Self.appItemName)
        app.textFields["LoginUsernameEntry"].replaceText("offline@example.test")
        let pw = app.secureTextFields["LoginPasswordEntry"]
        pw.tap(); pw.typeText("Offline-Item-Pass-1")
        app.buttons["SaveButton"].firstMatch.tap()
        XCTAssertTrue(waitFor(app.staticTexts[Self.appItemName]), "saved item is shown")
        let close = app.buttons["Close"].exists ? app.buttons["Close"] : app.buttons["CancelButton"]
        XCTAssertTrue(waitFor(close, timeout: 5)); close.firstMatch.tap()
        XCTAssertTrue(waitFor(app.buttons["AddItemFloatingActionButton"]), "back on the vault list")

        // Settings > Vault: the switch.
        goTo(app, "Settings")
        let vault = app.buttons["VaultSettingsButton"]
        XCTAssertTrue(waitFor(vault, timeout: 15)); vault.tap()
        let toggle = app.switches["ICloudOfflineCopyToggle"]
        XCTAssertTrue(waitFor(toggle, timeout: 15), "offline copy switch\n\(app.debugDescription)")
        app.swipeUp()
        attach(app, "offline-settings-off-en")
        if (toggle.value as? String) != "1" {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        XCTAssertTrue(waitUntil(15) { (toggle.value as? String) == "1" }, "switch on")
        let footer = app.descendants(matching: .any)["ICloudOfflineCopyFooter"]
        XCTAssertTrue(waitUntil(60) { footer.label.contains("Last saved to iCloud") }, "copy written\n\(footer.label)")
        attach(app, "offline-settings-on-en")

        XCTAssertTrue(returnToRoot(app), "back to the vault")
    }

    func test_offlineCopy_1b_germanSettings() throws {
        let app = launch(["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"])
        ensureUnlockedVault(app)
        // `goTo` detects the open avatar menu by English labels: open it and pick the localized entry directly.
        let avatar = app.buttons["CurrentActiveAccount"]
        XCTAssertTrue(waitFor(avatar, timeout: 15)); avatar.tap()
        let entry = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'ProfileMenuSettingsButton' OR label == 'Einstellungen'")).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 15), "avatar menu\n\(app.debugDescription)"); entry.tap()
        let vault = app.buttons["VaultSettingsButton"]
        XCTAssertTrue(waitFor(vault, timeout: 15)); vault.tap()
        XCTAssertTrue(waitFor(app.switches["ICloudOfflineCopyToggle"], timeout: 15))
        app.swipeUp()
        attach(app, "offline-settings-on-de")
        XCTAssertTrue(returnToRoot(app))
    }

    func test_offlineCopy_2_openOffline() throws {
        let app = launch()
        let open = app.buttons["OpenOfflineCopyButton"]

        // Still signed in from step 1 (the server is stopped now): lock, check the unlock screen offers the copy, then
        // log out (works without the server).
        if app.buttons["AddItemFloatingActionButton"].waitForExistence(timeout: 10) {
            goTo(app, "Settings")
            let row = app.buttons["SettingsAccountRow"]
            XCTAssertTrue(waitFor(row, timeout: 10)); row.tap()
            let lock = app.buttons["Lock now"]
            XCTAssertTrue(lock.waitForExistence(timeout: 5), "account menu offers Lock"); lock.tap()
        }
        if app.buttons["UnlockVaultButton"].waitForExistence(timeout: 10) {
            XCTAssertTrue(waitFor(open, timeout: 10), "unlock screen offers the copy\n\(app.debugDescription)")
            attach(app, "offline-unlock-en")
            logOutIfLoggedIn(app)
        }

        if !open.waitForExistence(timeout: 10), app.buttons["Log in"].exists { app.buttons["Log in"].tap() }
        XCTAssertTrue(waitFor(open, timeout: 20), "landing offers the copy\n\(app.debugDescription)")
        open.tap()

        let password = app.secureTextFields["OfflineCopyMasterPasswordField"]
        XCTAssertTrue(waitFor(password, timeout: 20), "password page\n\(app.debugDescription)")
        attach(app, "offline-locked-en")

        password.replaceText("Wrong-Password-123")
        app.buttons["OfflineCopyOpenButton"].tap()
        let error = app.staticTexts["OfflineCopyErrorMessage"]
        XCTAssertTrue(waitFor(error, timeout: 60), "wrong password fails\n\(app.debugDescription)")
        attach(app, "offline-wrong-password-en")

        password.replaceText(TestAccount.password)
        app.buttons["OfflineCopyOpenButton"].tap()
        XCTAssertTrue(waitFor(app.staticTexts["Acme Cloud"], timeout: 60), "seeded items listed\n\(app.debugDescription)")
        attach(app, "offline-list-en")
        // The list is lazy: find the app-created item and the item with a code through the search.
        searchCopy(app, "Offline")
        XCTAssertTrue(waitFor(app.staticTexts[Self.appItemName], timeout: 10), "app-created item decrypted")
        attach(app, "offline-search-en")
        searchCopy(app, "Northwind")
        XCTAssertTrue(waitFor(app.staticTexts["Northwind Mail"], timeout: 10))
        app.staticTexts["Northwind Mail"].tap()
        let code = app.descendants(matching: .any)["OfflineCopyTotpValue"]
        XCTAssertTrue(waitFor(code, timeout: 15), "detail with a verification code\n\(app.debugDescription)")
        attach(app, "offline-detail-en")
        // Lock and Close are covered by the processor tests (XCUITest does not reliably reach the sheet's bar after
        // the search on iOS 27); checked by hand in the Simulator.
    }

    func test_offlineCopy_3_german() throws {
        let app = launch(["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"])
        let open = app.buttons["OpenOfflineCopyButton"]
        if !open.waitForExistence(timeout: 10) {
            let login = app.buttons["Anmelden"]
            if login.exists { login.tap() }
        }
        XCTAssertTrue(waitFor(open, timeout: 20), "landing offers the copy\n\(app.debugDescription)")
        attach(app, "offline-landing-de")
        open.tap()
        let password = app.secureTextFields["OfflineCopyMasterPasswordField"]
        XCTAssertTrue(waitFor(password, timeout: 20))
        attach(app, "offline-locked-de")
        password.replaceText(TestAccount.password)
        app.buttons["OfflineCopyOpenButton"].tap()
        XCTAssertTrue(waitFor(app.staticTexts["Acme Cloud"], timeout: 60), "items listed\n\(app.debugDescription)")
        attach(app, "offline-list-de")
        searchCopy(app, "Northwind")
        XCTAssertTrue(waitFor(app.staticTexts["Northwind Mail"], timeout: 10))
        app.staticTexts["Northwind Mail"].tap()
        XCTAssertTrue(waitFor(app.descendants(matching: .any)["OfflineCopyTotpValue"], timeout: 15))
        attach(app, "offline-detail-de")
    }

    /// Types a search text into the viewer's search field (replacing the previous one).
    private func searchCopy(_ app: XCUIApplication, _ text: String) {
        let field = app.searchFields.firstMatch
        if !field.waitForExistence(timeout: 5) { app.staticTexts["Acme Cloud"].swipeDown() }
        XCTAssertTrue(waitFor(field, timeout: 20), "search field\n\(app.debugDescription)")
        let clear = field.buttons.firstMatch
        if clear.exists { clear.tap() } else { field.tap() }
        typeSearch(app, text)
    }
}
