import XCTest

/// End to end without the server, against the throwaway Vaultwarden: saving while it is down and the iCloud offline copy
/// behind the normal login. In `Manual/`, so `ui_chain.sh` (Core, Full) does not run it: the server is stopped and
/// started between the steps. The Simulator has no iCloud account, so the app runs with the DEBUG argument
/// `-PassYOfflineCopyDirectory <dir>` (a host folder, `TEST_RUNNER_PASSY_OFFLINE_COPY_DIR`).
///
/// Run one at a time, in this order (server state in brackets):
/// `test_1_turnOn` [up], `test_2_saveWhileDown` [down], `test_3_sendAfterReconnect` [up],
/// `test_4_editWhileDown` [down], change that item on the server, `test_5_conflictKeptAsCopy` [up],
/// `test_6_logOutAndOpenCopy` [down], `test_7_loginAgainSends` [up].
final class OfflineCopyTests: PassYUITestCase {
    /// The folder used instead of the iCloud container.
    static let directory = ProcessInfo.processInfo.environment["PASSY_OFFLINE_COPY_DIR"] ?? "/tmp/passy-offline-copy"

    /// The item added while the server is down.
    static let addedName = "Added While Down"

    /// The item added in the restored vault.
    static let restoredName = "Added In Restored Vault"

    private func launch() -> XCUIApplication {
        launchApp(extraArguments: ["-PassYOfflineCopyDirectory", Self.directory])
    }

    func test_1_turnOn() throws {
        let app = launch()
        ensureUnlockedVault(app)
        goTo(app, "Settings")
        let vault = app.buttons["VaultSettingsButton"]
        XCTAssertTrue(waitFor(vault, timeout: 30)); vault.tap()
        let toggle = app.switches["ICloudOfflineCopyToggle"]
        XCTAssertTrue(waitFor(toggle, timeout: 30), "offline copy switch\n\(app.debugDescription)")
        app.swipeUp()
        if (toggle.value as? String) != "1" {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        }
        let footer = app.descendants(matching: .any)["ICloudOfflineCopyFooter"]
        XCTAssertTrue(waitUntil(90) { footer.label.contains("Last saved to iCloud") }, "copy written\n\(footer.label)")
        attach(app, "offline-1-settings")
        XCTAssertTrue(returnToRoot(app))
    }

    func test_2_saveWhileDown() throws {
        let app = launch()
        unlock(app)
        addLogin(app, name: Self.addedName)
        waitForNotSent(app, "add")
        attach(app, "offline-2-item")
    }

    func test_3_sendAfterReconnect() throws {
        let app = launch()
        // The sync after the unlock sends the change by itself.
        unlock(app, shot: false)
        let sent = app.staticTexts["Offline changes sent: 1"]
        XCTAssertTrue(sent.waitForExistence(timeout: 60), "toast\n\(app.debugDescription)")
        attach(app, "offline-3-sent")
        openItem(app, Self.addedName)
        sleep(2)
        XCTAssertFalse(app.descendants(matching: .any)["NotSentYetLabel"].exists)
        attach(app, "offline-3-item")
    }

    func test_4_editWhileDown() throws {
        let app = launch()
        unlock(app)
        openItem(app, Self.addedName)
        let edit = app.buttons["EditItemButton"].firstMatch.exists
            ? app.buttons["EditItemButton"].firstMatch : app.buttons["Edit"].firstMatch
        XCTAssertTrue(waitFor(edit, timeout: 20), app.debugDescription); edit.tap()
        let name = app.textFields["ItemNameEntry"]
        XCTAssertTrue(waitFor(name, timeout: 20))
        name.replaceText(Self.addedName + " v2")
        app.buttons["SaveButton"].firstMatch.tap()
        waitForNotSent(app, "edit")
        attach(app, "offline-4-edited")
    }

    func test_5_conflictKeptAsCopy() throws {
        let app = launch()
        unlock(app, shot: false)
        let toast = app.staticTexts["Changed on the server too, saved as separate items: 1"]
        XCTAssertTrue(toast.waitForExistence(timeout: 60), "toast\n\(app.debugDescription)")
        attach(app, "offline-5-conflict")
        search(app, "offline change")
        XCTAssertTrue(app.staticTexts["\(Self.addedName) v2 (offline change)"].waitForExistence(timeout: 30),
                      app.debugDescription)
        attach(app, "offline-5-copy")
    }

    func test_6_logOutAndOpenCopy() throws {
        let app = launch()
        unlock(app)
        logOutIfLoggedIn(app)
        // Wrong password first: nothing is restored.
        login(app, password: "Wrong-Password-123")
        var alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 120), app.debugDescription)
        XCTAssertTrue(alert.staticTexts.allElementsBoundByIndex.map(\.label).joined().contains("doesn’t open the copy"),
                      alert.debugDescription)
        attach(app, "offline-6-wrong-password")
        alert.buttons.firstMatch.tap()

        let start = Date()
        let password = app.secureTextFields["LoginMasterPasswordEntry"]
        XCTAssertTrue(waitFor(password, timeout: 20))
        password.replaceText(TestAccount.password)
        app.buttons["LogInWithMasterPasswordButton"].tap()
        alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 180), app.debugDescription)
        print("PASSY-RESTORE \(Date().timeIntervalSince(start)) s \(alert.label)")
        XCTAssertEqual(alert.label, "Server not reachable")
        attach(app, "offline-6-opened")
        alert.buttons.firstMatch.tap()
        XCTAssertTrue(waitFor(app.buttons["AddItemFloatingActionButton"], timeout: 60), app.debugDescription)
        attach(app, "offline-6-vault")
        openItem(app, "Perf Item 0000")
        attach(app, "offline-6-item")
        dismissItemPage(app)
        addLogin(app, name: Self.restoredName)
        waitForNotSent(app, "restored add")
    }

    func test_7_loginAgainSends() throws {
        let app = launch()
        // Relaunch of a restored account: the normal login, which now reaches the server.
        ensureUnlockedVault(app)
        if !app.staticTexts["Offline changes sent: 1"].waitForExistence(timeout: 20) { pullToSync(app) }
        sleep(5)
        attach(app, "offline-7-synced")
        openItem(app, Self.restoredName)
        sleep(2)
        XCTAssertFalse(app.descendants(matching: .any)["NotSentYetLabel"].exists)
        attach(app, "offline-7-item")
    }

    // MARK: Helpers

    /// Waits for the item page with the "Not sent" mark after a save.
    private func waitForNotSent(_ app: XCUIApplication, _ what: String) {
        let start = Date()
        let mark = app.descendants(matching: .any)["NotSentYetLabel"].firstMatch
        XCTAssertTrue(mark.waitForExistence(timeout: 90), "marked as not sent\n\(app.debugDescription)")
        print("PASSY-SAVE \(what) \(Date().timeIntervalSince(start)) s")
    }

    private func unlock(_ app: XCUIApplication, shot: Bool = true) {
        let password = app.secureTextFields["MasterPasswordEntry"]
        let fab = app.buttons["AddItemFloatingActionButton"]
        XCTAssertTrue(waitUntil(60) { password.exists || fab.exists }, "unlock screen\n\(app.debugDescription)")
        guard !fab.exists else { return }
        password.replaceText(TestAccount.password)
        let start = Date()
        app.buttons["UnlockVaultButton"].tap()
        XCTAssertTrue(waitUntil(180) { fab.exists || app.alerts.firstMatch.exists }, app.debugDescription)
        print("PASSY-UNLOCK \(Date().timeIntervalSince(start)) s alert=\(app.alerts.firstMatch.exists)")
        XCTAssertTrue(fab.exists, "vault opens\n\(app.debugDescription)")
        if shot { attach(app, "offline-unlocked-\(name.suffix(20))") }
    }

    private func login(_ app: XCUIApplication, password: String) {
        let email = app.textFields["LoginEmailAddressEntry"]
        let field = app.secureTextFields["LoginMasterPasswordEntry"]
        if !waitUntil(15, { email.exists || field.exists }), app.buttons["Log in"].exists { app.buttons["Log in"].tap() }
        if email.waitForExistence(timeout: 10), !field.exists {
            email.replaceText(TestAccount.email)
            app.buttons["ContinueButton"].tap()
        }
        let start = Date()
        XCTAssertTrue(waitFor(field, timeout: 120), "password page\n\(app.debugDescription)")
        print("PASSY-PASSWORDPAGE \(Date().timeIntervalSince(start)) s")
        field.replaceText(password)
        app.buttons["LogInWithMasterPasswordButton"].tap()
    }

    private func addLogin(_ app: XCUIApplication, name itemName: String) {
        let fab = app.buttons["AddItemFloatingActionButton"]
        XCTAssertTrue(waitFor(fab, timeout: 30)); fab.tap()
        tapNewLoginMenuItem(app)
        let field = app.textFields["ItemNameEntry"]
        XCTAssertTrue(waitFor(field, timeout: 20))
        app.dismissNewLoginCard()
        field.replaceText(itemName)
        app.buttons["SaveButton"].firstMatch.tap()
    }

    private func pullToSync(_ app: XCUIApplication) {
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
    }

    private func search(_ app: XCUIApplication, _ text: String) {
        focusSearch(app)
        typeSearch(app, text)
    }

    private func openItem(_ app: XCUIApplication, _ itemName: String) {
        if !app.staticTexts[itemName].firstMatch.waitForExistence(timeout: 5) { search(app, itemName) }
        let row = app.staticTexts[itemName].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 30), "item \(itemName)\n\(app.debugDescription)")
        row.tap()
        sleep(2)
    }

    private func dismissItemPage(_ app: XCUIApplication) {
        let button = app.buttons["Close"].exists ? app.buttons["Close"] : app.buttons["CancelButton"]
        XCTAssertTrue(waitFor(button, timeout: 10)); button.firstMatch.tap()
    }
}
