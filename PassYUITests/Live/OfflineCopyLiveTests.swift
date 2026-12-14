import Darwin
import XCTest

/// The iCloud offline copy end to end against the throwaway Vaultwarden, with the real login, sync and the copy files:
/// log in, switch the copy on, create items, see the local copy file (Application Support/OfflineCopy) rewritten after a
/// sync and after the app went to the background, log out, stop the server, log in with the master password (the vault
/// opens from the copy and holds the items made before) and check Face ID unlock is on (set by that offline login), the lock
/// (unlock screen, master password, Face ID), a cold start with the server down (unlock screen, not the login) and the
/// cold start with the server up again (login screen, a real session after it).
///
/// Lives in `Live/`, so `ui_chain.sh` runs it only as `TIER=live` (the chain starts `offline_copy_live_driver.sh`
/// next to it): the test cannot stop the server itself, it asks the driver through marker files in
/// `TEST_RUNNER_PASSY_HOLD_DIR` (`vw-stop`, `vw-start`: the test creates `<name>.req`, the driver ends it with
/// `<name>.done`). The Simulator has no iCloud account: the copy is written to the device only and the status says so;
/// the iCloud folder itself is not part of this test (see `Docs/Testing.md`).
final class OfflineCopyLiveTests: PassYUITestCase {
    /// The items made while logged in.
    private let itemAfterSync = "Live Copy Item Sync"
    private let itemAfterBackground = "Live Copy Item Background"
    private let itemAfterRelogin = "Live Copy Item Relogin"

    func test_loginSyncCopyLogoutOfflineLoginFaceId() throws {
        // Stops the server and needs the driver: only `TIER=live` sets PASSY_LIVE (a plain run of the scheme skips it).
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PASSY_LIVE"] == "1"
                              && ProcessInfo.processInfo.environment["PASSY_HOLD_DIR"] != nil,
                          "needs TIER=live (server driver)")
        let app = launchApp()
        var snapshots: [String] = []

        // 1. Real login against the server (SDK login + sync).
        XCTContext.runActivity(named: "1 login") { _ in
            ensureUnlockedVault(app)
        }

        // 2. Switch the copy on: the file appears.
        var current = CopyFile(nil)
        XCTContext.runActivity(named: "2 switch on") { _ in
            goTo(app, "Settings")
            let vault = app.buttons["VaultSettingsButton"]
            XCTAssertTrue(waitFor(vault, timeout: 30)); vault.tap()
            let toggle = app.switches["ICloudOfflineCopyToggle"]
            XCTAssertTrue(waitFor(toggle, timeout: 30), "offline copy switch\n\(app.debugDescription)")
            app.swipeUp()
            if (toggle.value as? String) != "1" {
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            }
            XCTAssertTrue(waitUntil(60) { CopyFile.read() != nil }, "local copy file written after switching on")
            current = CopyFile.read() ?? CopyFile(nil)
            snapshots.append("on: \(current.summary)")
            let footer = app.descendants(matching: .any)["ICloudOfflineCopyFooter"]
            print("LIVE-COPY footer: \(footer.label)")
            attach(app, "live-1-settings")
            XCTAssertTrue(returnToRoot(app))
        }
        let initialItems = current.itemCount
        XCTAssertGreaterThan(initialItems, 0, "the seeded account has items: \(current.summary)")

        // 3. An item made in the app, then a sync: the sync replaces the vault and the copy follows.
        XCTContext.runActivity(named: "3 item + sync") { _ in
            addLogin(app, name: itemAfterSync)
            dismissItemPage(app)
            // The copy is not written by an add (only by sync, background and the Vault settings page): note it.
            sleep(8)
            let beforeSync = CopyFile.read() ?? CopyFile(nil)
            snapshots.append("after add, before sync: \(beforeSync.summary)")
            pullToSync(app)
            let followed = waitUntil(60) { (CopyFile.read()?.itemCount ?? 0) == initialItems + 1 }
            let afterSync = CopyFile.read() ?? CopyFile(nil)
            snapshots.append("after sync: \(afterSync.summary)")
            XCTAssertTrue(followed, "the copy holds the new item after a sync: \(afterSync.summary)")
            XCTAssertGreaterThan(afterSync.modified, beforeSync.modified, "file rewritten after the sync")
            current = afterSync
        }

        // 4. Another item, then the app goes to the background: the copy follows without a sync.
        XCTContext.runActivity(named: "4 item + background") { _ in
            addLogin(app, name: itemAfterBackground)
            dismissItemPage(app)
            let beforeBackground = CopyFile.read() ?? CopyFile(nil)
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.wait(for: .runningBackgroundSuspended, timeout: 5))
            let followed = waitUntil(60) { (CopyFile.read()?.itemCount ?? 0) == initialItems + 2 }
            let afterBackground = CopyFile.read() ?? CopyFile(nil)
            snapshots.append("before background: \(beforeBackground.summary); after: \(afterBackground.summary)")
            app.activate()
            XCTAssertTrue(followed, "the copy holds the second item after the background: \(afterBackground.summary)")
            XCTAssertGreaterThan(afterBackground.modified, beforeBackground.modified, "file rewritten after the background")
            current = afterBackground
        }
        for line in snapshots { print("LIVE-COPY \(line)") }

        // 5. Log out, stop the server, enrol Face ID.
        XCTContext.runActivity(named: "5 log out, server down") { _ in
            _ = returnToRoot(app)
            logOutIfLoggedIn(app)
            XCTAssertTrue(askDriver("vw-stop"), "driver stopped the server")
            setFaceIdEnrolled(true)
        }

        // 6. Log in with the master password: wrong password first, then the right one opens the copy.
        XCTContext.runActivity(named: "6 offline login") { _ in
            let email = app.textFields["LoginEmailAddressEntry"]
            let field = app.secureTextFields["LoginMasterPasswordEntry"]
            if !waitUntil(15, { email.exists || field.exists }), app.buttons["Log in"].exists { app.buttons["Log in"].tap() }
            if email.waitForExistence(timeout: 10), !field.exists {
                email.replaceText(TestAccount.email)
                app.buttons["ContinueButton"].tap()
            }
            XCTAssertTrue(waitFor(field, timeout: 120), "password page\n\(app.debugDescription)")
            field.replaceText(TestAccount.password)
            let start = Date()
            app.buttons["LogInWithMasterPasswordButton"].tap()
            let alert = app.alerts.firstMatch
            // The login enables Face ID unlock at the end (it asks the system for a match first: the simulator needs it).
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            XCTAssertTrue(waitUntil(180) {
                self.postFaceId(match: true)
                for sys in [springboard.alerts.firstMatch] where sys.exists && sys.label != "Server not reachable" {
                    print("LIVE-COPY system alert: \(sys.label)")
                    (["OK", "Allow", "Continue"].map { sys.buttons[$0] }.first { $0.exists } ?? sys.buttons.firstMatch).tap()
                }
                return alert.exists
            }, app.debugDescription)
            print("LIVE-COPY offline login alert after \(Date().timeIntervalSince(start)) s: \(alert.label)")
            XCTAssertEqual(alert.label, "Server not reachable")
            // The OK button can still be animating in: tap until the alert is gone.
            let ok = app.alerts.firstMatch.buttons["OK"]
            XCTAssertTrue(waitUntil(60) {
                if ok.exists, ok.isHittable { ok.tap(); usleep(1_500_000) }
                return !app.alerts.firstMatch.exists
            }, "alert closed by OK\n\(app.debugDescription)")
            XCTAssertTrue(waitFor(app.buttons["AddItemFloatingActionButton"], timeout: 60), app.debugDescription)
            attach(app, "live-6-vault")
            for name in [itemAfterSync, itemAfterBackground] {
                focusSearch(app)
                typeSearch(app, name)
                XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 30), "\(name) is in the opened copy\n\(app.debugDescription)")
                attach(app, "live-6-found-\(name.suffix(10))")
                XCTAssertTrue(returnToRoot(app))
            }
        }

        let fab = app.buttons["AddItemFloatingActionButton"]
        let unlockPassword = app.secureTextFields["MasterPasswordEntry"]
        /// Whether a login / landing screen is on screen (the unlock screen has none of these).
        func loginScreenShown() -> Bool {
            app.textFields["LoginEmailAddressEntry"].exists || app.secureTextFields["LoginMasterPasswordEntry"].exists
                || app.buttons["LogInWithMasterPasswordButton"].exists || app.buttons["Log in"].exists
        }
        func leaveAndReturn() {
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10) || app.wait(for: .runningBackgroundSuspended, timeout: 5))
            sleep(1)
            app.activate()
        }
        /// Settings > Account security: Face ID unlock on or off (switching on answers the system prompt).
        func switchBiometrics(_ on: Bool) {
            goTo(app, "Settings")
            app.buttons["AccountSecuritySettingsButton"].tap()
            let toggle = app.switches["UnlockWithBiometricsSwitch"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), "Account security offers Face ID unlock\n\(app.debugDescription)")
            if (toggle.value as? String) != (on ? "1" : "0") {
                toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
                let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
                XCTAssertTrue(waitUntil(30) {
                    for alert in [app.alerts.firstMatch, springboard.alerts.firstMatch] where alert.exists {
                        print("LIVE-COPY biometric switch alert: \(alert.label)")
                        (["OK", "Allow", "Continue"].map { alert.buttons[$0] }.first { $0.exists } ?? alert.buttons.firstMatch).tap()
                    }
                    self.postFaceId(match: true)
                    return toggle.exists && (toggle.value as? String) == (on ? "1" : "0")
                }, "Face ID switch is \(on ? "on" : "off")\n\(app.debugDescription)")
            }
            attach(app, "live-7-biometrics-\(on ? "on" : "off")")
            app.navigationBars.buttons.firstMatch.tap()
            goTo(app, "My vault")
        }
        func findItems(_ names: [String]) {
            for name in names {
                focusSearch(app)
                typeSearch(app, name)
                XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 30), "\(name) is in the vault\n\(app.debugDescription)")
                XCTAssertTrue(returnToRoot(app))
            }
        }

        // 7. Face ID unlock was switched on by the offline login.
        XCTContext.runActivity(named: "7 Face ID switched on by the offline login") { _ in
            goTo(app, "Settings")
            app.buttons["AccountSecuritySettingsButton"].tap()
            let toggle = app.switches["UnlockWithBiometricsSwitch"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), "Account security offers Face ID unlock\n\(app.debugDescription)")
            XCTAssertEqual(toggle.value as? String, "1", "Face ID unlock is on after the offline login")
            attach(app, "live-7-account-security")
            // Session timeout "Immediately": the vault locks whenever the app leaves the foreground.
            let chooser = app.buttons["VaultTimeoutChooser"]
            XCTAssertTrue(chooser.waitForExistence(timeout: 10))
            chooser.tap()
            let immediately = app.buttons["Immediately"]
            XCTAssertTrue(immediately.waitForExistence(timeout: 5), "timeout menu offers Immediately")
            immediately.tap()
            sleep(1)
            app.navigationBars.buttons.firstMatch.tap()
            goTo(app, "My vault")
        }

        // 7a. Face ID off: the offline-copy session locks, shows the unlock screen (not the login) and opens with the password.
        XCTContext.runActivity(named: "7a lock, unlock screen, password") { _ in
            switchBiometrics(false)
            leaveAndReturn()
            XCTAssertTrue(waitFor(unlockPassword, timeout: 30), "7a: the vault locked and shows the unlock screen\n\(app.debugDescription)")
            XCTAssertFalse(loginScreenShown(), "7a: not the login screen\n\(app.debugDescription)")
            attach(app, "live-7a-unlock-screen")
            unlockPassword.replaceText(TestAccount.password)
            app.buttons["UnlockVaultButton"].tap()
            XCTAssertTrue(waitFor(fab, timeout: 60), "7a: the master password unlocks\n\(app.debugDescription)")
            print("LIVE-COPY 7a PASS: locked after the background, unlock screen shown, master password unlocked")
        }

        // 7b. Face ID on: the same lock opens by the matching face alone.
        XCTContext.runActivity(named: "7b Face ID after background") { _ in
            switchBiometrics(true)
            leaveAndReturn()
            sleep(2)
            let unlocked = waitUntil(60) {
                self.postFaceId(match: true)
                return fab.exists && !unlockPassword.exists
            }
            attach(app, "live-7b-after-face-id")
            XCTAssertTrue(unlocked, "7b: Face ID opens the vault without the master password\n\(app.debugDescription)")
            print("LIVE-COPY 7b PASS: vault open after the background with Face ID, no password typed")
        }

        // 7c. Cold start with the server still down: the unlock screen (never the login), Face ID opens the copy's items.
        XCTContext.runActivity(named: "7c cold start, server down") { _ in
            app.terminate()
            app.launch()
            var sawUnlock = false
            var sawLogin = false
            _ = waitUntil(8) {
                sawUnlock = sawUnlock || unlockPassword.exists
                sawLogin = sawLogin || loginScreenShown()
                return fab.exists
            }
            let unlocked = waitUntil(60) {
                sawUnlock = sawUnlock || unlockPassword.exists
                sawLogin = sawLogin || loginScreenShown()
                self.postFaceId(match: true)
                return fab.exists
            }
            attach(app, "live-7c-cold-start")
            print("LIVE-COPY 7c cold start: unlock screen seen \(sawUnlock), login screen seen \(sawLogin), vault open \(fab.exists)")
            XCTAssertFalse(sawLogin, "7c: a locked offline-copy session shows the unlock screen, not the login\n\(app.debugDescription)")
            XCTAssertTrue(unlocked, "7c: Face ID opens the vault after the restart\n\(app.debugDescription)")
            XCTAssertFalse(unlockPassword.exists, "7c: no password typed")
            findItems([itemAfterSync, itemAfterBackground])
            print("LIVE-COPY 7c PASS: cold start with the server down shows the unlock screen, Face ID opens, both items found")
        }

        // 7d. Server up again: the cold start asks for the login, which brings back a real session.
        XCTContext.runActivity(named: "7d server back, login") { _ in
            XCTAssertTrue(askDriver("vw-start"), "driver started the server again")
            app.terminate()
            app.launch()
            var sawUnlockFirst = false
            let loginShown = waitUntil(90) {
                sawUnlockFirst = sawUnlockFirst || unlockPassword.exists
                return loginScreenShown()
            }
            attach(app, "live-7d-login-screen")
            print("LIVE-COPY 7d cold start with the server up: login screen \(loginShown), unlock screen seen first \(sawUnlockFirst), e-mail field \(app.textFields["LoginEmailAddressEntry"].exists), logging in as \(app.staticTexts["LoggingInAsLabel"].exists ? app.staticTexts["LoggingInAsLabel"].label : "-")")
            XCTAssertTrue(loginShown, "7d: the login screen is shown once the server answers\n\(app.debugDescription)")
            ensureUnlockedVault(app)
            // The vault is still animating in after the login (the search field was reported at a scaled frame): settle.
            sleep(5)
            XCTAssertTrue(returnToRoot(app))
            findItems([itemAfterSync, itemAfterBackground])
            // A real session: an added item is sent at once (an item not sent shows the "not sent" mark), and a sync works.
            addLogin(app, name: itemAfterRelogin)
            dismissItemPage(app)
            XCTAssertFalse(app.descendants(matching: .any)["NotSentYetLabel"].exists, "7d: the new item was sent to the server")
            pullToSync(app)
            sleep(3)
            XCTAssertFalse(app.alerts.firstMatch.exists, "7d: the sync raised no alert\n\(app.debugDescription)")
            print("LIVE-COPY 7d PASS: login screen after the server answered, login opened the vault, item added and sent, sync without alert")
        }

        // 8. Cleanup: Face ID off again.
        app.terminate()
        setFaceIdEnrolled(false)
    }

    // MARK: Driver

    /// Asks `offline_copy_live_driver.sh` (through `PASSY_HOLD_DIR`) to do something and waits until it did.
    private func askDriver(_ name: String, timeout: TimeInterval = 90) -> Bool {
        guard let dir = ProcessInfo.processInfo.environment["PASSY_HOLD_DIR"] else { return false }
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let done = "\(dir)/\(name).done"
        try? FileManager.default.removeItem(atPath: done)
        FileManager.default.createFile(atPath: "\(dir)/\(name).req", contents: Data())
        let ok = waitUntil(timeout) { FileManager.default.fileExists(atPath: done) }
        try? FileManager.default.removeItem(atPath: done)
        return ok
    }

    // MARK: Helpers

    private func pullToSync(_ app: XCUIApplication) {
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)))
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

    /// After an online save the add form closes by itself (an item page with Close shows only for a save that was not
    /// sent): waits for the vault home and closes a page that is still open.
    private func dismissItemPage(_ app: XCUIApplication) {
        let fab = app.buttons["AddItemFloatingActionButton"]
        XCTAssertTrue(waitUntil(30) {
            for id in ["Close", "CancelButton"] where app.buttons[id].exists && app.buttons[id].isHittable {
                app.buttons[id].firstMatch.tap()
                break
            }
            return fab.exists && fab.isHittable
        }, "vault home after save\n\(app.debugDescription)")
    }

    /// Enrolls (or removes) Face ID in the simulator (see `PerfUnlockAndBackTests`).
    private func setFaceIdEnrolled(_ enrolled: Bool) {
        typealias Register = @convention(c) (UnsafePointer<CChar>, UnsafeMutablePointer<Int32>) -> UInt32
        typealias SetState = @convention(c) (Int32, UInt64) -> UInt32
        let handle = dlopen(nil, RTLD_NOW)
        guard let register = dlsym(handle, "notify_register_check"), let setState = dlsym(handle, "notify_set_state") else {
            return XCTFail("notify functions not found")
        }
        var token: Int32 = 0
        _ = unsafeBitCast(register, to: Register.self)("com.apple.BiometricKit.enrollmentChanged", &token)
        _ = unsafeBitCast(setState, to: SetState.self)(token, enrolled ? 1 : 0)
        post("com.apple.BiometricKit.enrollmentChanged")
        sleep(1)
    }

    /// Lets the simulator match (or reject) the face of the running Face ID prompt.
    private func postFaceId(match: Bool) {
        post(match ? "com.apple.BiometricKit_Sim.pearl.match" : "com.apple.BiometricKit_Sim.pearl.nomatch")
    }

    private func post(_ name: String) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true)
    }
}

/// The local copy file of the app (`Application Support/OfflineCopy/vault-<hash>.passycopy`), read through the host
/// path of the simulator's app container (the test runner runs in the same simulator).
private struct CopyFile {
    var itemCount = 0
    var created = ""
    var modified = Date.distantPast
    var path = ""

    init(_ unused: Void?) {}

    init?(path: String) {
        guard let data = FileManager.default.contents(atPath: path),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [Any]
        else { return nil }
        self.path = path
        itemCount = items.count
        created = json["createdDate"] as? String ?? "?"
        modified = ((try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date) ?? .distantPast
    }

    var summary: String {
        "items \(itemCount), createdDate \(created), mtime \(modified.timeIntervalSince1970)"
    }

    /// The newest readable copy file in the app container of `de.aiity.passy`.
    static func read() -> CopyFile? {
        let env = ProcessInfo.processInfo.environment
        guard let home = env["SIMULATOR_HOST_HOME"], let udid = env["SIMULATOR_UDID"] else { return nil }
        let apps = "\(home)/Library/Developer/CoreSimulator/Devices/\(udid)/data/Containers/Data/Application"
        var found: [CopyFile] = []
        for container in (try? FileManager.default.contentsOfDirectory(atPath: apps)) ?? [] {
            let meta = FileManager.default.contents(atPath: "\(apps)/\(container)/.com.apple.mobile_container_manager.metadata.plist")
            guard let meta, String(decoding: meta, as: UTF8.self).contains("de.aiity.passy") || meta.range(of: Data("de.aiity.passy".utf8)) != nil else { continue }
            let folder = "\(apps)/\(container)/Library/Application Support/OfflineCopy"
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where name.hasSuffix(".passycopy") {
                if let file = CopyFile(path: "\(folder)/\(name)") { found.append(file) }
            }
        }
        return found.max { $0.modified < $1.modified }
    }
}
