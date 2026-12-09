import BitwardenSdk
import XCTest

@testable import BitwardenShared

/// App hygiene checks that need no UI (formerly `PassYUiR9Tests`): the launch screen, the preload hand-over, the
/// release hygiene of the perf hooks, no web vault links, the restored watch targets.
class PassYAppHygieneTests: BitwardenTestCase {
    /// The repository root, found from this file (`#filePath` is in the checkout, which the simulator shares).
    private var root: URL {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 6 { url.deleteLastPathComponent() }
        return url
    }

    private func read(_ relative: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    /// The launch screen is a plain system background: no logo, no title, no image view.
    func test_launchScreen_isPlain() throws {
        let storyboard = try read("Bitwarden/Application/Support/Resources/LaunchScreen.storyboard")
        XCTAssertFalse(storyboard.contains("imageView"), "no logo")
        XCTAssertFalse(storyboard.contains("logoBitwarden"))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Bitwarden/Application/Support/Assets.xcassets/logoBitwarden.imageset").path,
            ),
            "the unused logo asset is gone",
        )
        XCTAssertFalse(storyboard.contains("<label"), "no title")
        XCTAssertTrue(storyboard.contains("systemBackgroundColor"), "neutral system background")
    }

    /// The spec includes the restored watch targets and the Mac and visionOS "Designed for iPad" support is off.
    func test_projectSpec_watchRestored_noMacNoVision() throws {
        let spec = try read("project-pm.yml")
        XCTAssertTrue(spec.contains("BitwardenWatchApp"), "watch app target present")
        XCTAssertTrue(spec.contains("watchOS"))
        XCTAssertTrue(spec.contains("SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD: NO"))
        XCTAssertTrue(spec.contains("SUPPORTS_XR_DESIGNED_FOR_IPHONE_IPAD: NO"))
        XCTAssertTrue(spec.contains("TARGETED_DEVICE_FAMILY: \"1,2\""))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("BitwardenWatchApp").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("BitwardenWatchShared").path))
    }

    /// Push is off, so the app declares no background mode and does not embed the notification service extension.
    func test_noRemoteNotificationBackgroundMode_noNotificationExtensionEmbedded() throws {
        let plist = try read("Bitwarden/Application/Support/Info.plist")
        XCTAssertFalse(plist.contains("UIBackgroundModes"))
        XCTAssertFalse(plist.contains("remote-notification"))
        let spec = try read("project-pm.yml")
        XCTAssertFalse(spec.contains("      - target: BitwardenNotificationExtension\n"), "not embedded in the app")
    }

    /// The iCloud key-value entitlement (layout sync) belongs to the main app only.
    func test_iCloudKeyValueEntitlement_mainAppOnly() throws {
        let key = "com.apple.developer.ubiquity-kvstore-identifier"
        let app = try read("Bitwarden/Application/Support/Bitwarden.entitlements")
        XCTAssertTrue(app.contains("<key>\(key)</key>\n\t<string>$(TeamIdentifierPrefix)$(BASE_BUNDLE_ID)</string>"))
        for path in [
            "BitwardenActionExtension/Application/Support/BitwardenActionExtension.entitlements",
            "BitwardenAutoFillExtension/Application/Support/BitwardenAutoFill.entitlements",
            "BitwardenNotificationExtension/Application/Support/BitwardenNotificationExtension.entitlements",
            "BitwardenShareExtension/Application/Support/BitwardenShareExtension.entitlements",
        ] {
            XCTAssertFalse(try read(path).contains(key), path)
        }
    }

    /// The iCloud Documents container (offline copy) belongs to the main app only and is not shown in Files (no
    /// `NSUbiquitousContainers`, the copy lives outside the container's `Documents` folder).
    func test_iCloudDocumentsEntitlement_mainAppOnly_hiddenFromFiles() throws {
        let app = try read("Bitwarden/Application/Support/Bitwarden.entitlements")
        for key in ["com.apple.developer.icloud-container-identifiers", "com.apple.developer.ubiquity-container-identifiers"] {
            XCTAssertTrue(app.contains("<key>\(key)</key>\n\t<array>\n\t\t<string>iCloud.de.aiity.passy</string>"), key)
        }
        XCTAssertTrue(app.contains("<key>com.apple.developer.icloud-services</key>\n\t<array>\n\t\t<string>CloudDocuments</string>"))
        for path in [
            "BitwardenActionExtension/Application/Support/BitwardenActionExtension.entitlements",
            "BitwardenAutoFillExtension/Application/Support/BitwardenAutoFill.entitlements",
            "BitwardenNotificationExtension/Application/Support/BitwardenNotificationExtension.entitlements",
            "BitwardenShareExtension/Application/Support/BitwardenShareExtension.entitlements",
        ] {
            XCTAssertFalse(try read(path).contains("icloud"), path)
        }
        XCTAssertFalse(try read("Bitwarden/Application/Support/Info.plist").contains("NSUbiquitousContainers"))
        XCTAssertEqual(DefaultOfflineCopyStore.folderName, "OfflineCopy")
    }

    /// The Simulator's folder override of the offline copy (`-PassYOfflineCopyDirectory`) exists only in DEBUG builds.
    func test_offlineCopyDirectoryOverride_onlyInDebug() throws {
        let source = try read("BitwardenShared/Core/Vault/Services/OfflineCopy/OfflineCopyStore.swift")
        let argument = try XCTUnwrap(source.range(of: "\"PassYOfflineCopyDirectory\""))
        XCTAssertEqual(source.components(separatedBy: "PassYOfflineCopyDirectory\"").count, 2, "one use")
        let debug = try XCTUnwrap(source.range(of: "#if DEBUG"))
        let elseBranch = try XCTUnwrap(source.range(of: "#else", range: debug.upperBound ..< source.endIndex))
        XCTAssertTrue(debug.upperBound < argument.lowerBound && argument.upperBound < elseBranch.lowerBound)
        let releaseBranch = source[elseBranch.upperBound...].prefix { _ in true }
        XCTAssertTrue(releaseBranch.contains("debugCloudFolderOverride: URL? { nil }"))
    }

    /// The diagnostics (perf signposts and counters, animation dump, navigation probe) live in one folder and exist only
    /// in DEBUG builds: every file is one `#if DEBUG` block without an `#else` (no release stubs, no release symbols).
    func test_diagnostics_onlyInDebug() throws {
        let folder = "BitwardenKit/UI/Platform/Application/Diagnostics"
        let files = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(folder).path)
            .filter { $0.hasSuffix(".swift") }
        XCTAssertEqual(Set(files), [
            "PassYAnimationDump.swift", "PassYNavigationProbe.swift", "PassYPerf.swift", "PassYStartupTimeline.swift",
            "PassYTouchProbe.swift",
        ])
        for file in files {
            let source = try read("\(folder)/\(file)").trimmingCharacters(in: .whitespacesAndNewlines)
            XCTAssertTrue(source.hasPrefix("#if DEBUG"), file)
            XCTAssertTrue(source.hasSuffix("#endif"), file)
            XCTAssertFalse(source.contains("#else"), file)
        }
        XCTAssertTrue(try read("\(folder)/PassYPerf.swift").contains("signposter"))
    }

    /// The benchmark harness (`PASSY_BENCH`: seeded account, stubbed sync) is compiled only when a build asks for it on
    /// the command line: no project file or build configuration defines the condition, and the harness is one
    /// `#if PASSY_BENCH` block that never has an `#else`.
    func test_benchHarness_notInAnyConfiguration() throws {
        for file in ["project-bwk.yml", "project-pm.yml", "project-common.yml"] {
            XCTAssertFalse(try read(file).contains("PASSY_BENCH"), file)
        }
        let configs = try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Configs").path)
        for file in configs {
            XCTAssertFalse(try read("Configs/\(file)").contains("PASSY_BENCH"), file)
        }
        let harness = try read("BitwardenShared/UI/Platform/Application/PassYBench.swift")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertTrue(harness.hasPrefix("#if PASSY_BENCH"))
        XCTAssertTrue(harness.hasSuffix("#endif"))
        XCTAssertFalse(harness.contains("#else"))
        // The call sites are each guarded; the stub client is the only thing that replaces the API client.
        for (file, count) in [
            ("BitwardenShared/Core/Platform/Services/ServiceContainer.swift", 1),
            ("BitwardenShared/UI/Platform/Application/AppProcessor.swift", 3),
            ("Bitwarden/Application/AppDelegate.swift", 2),
            ("BitwardenShared/Core/Vault/Services/CiphersClientWrapperService.swift", 4),
        ] {
            let source = try read(file)
            XCTAssertEqual(source.components(separatedBy: "#if PASSY_BENCH").count - 1, count, file)
        }
    }

    /// No production source opens the web vault from a button any more.
    func test_noWebVaultLinks() throws {
        for file in [
            "BitwardenShared/UI/Platform/Settings/Settings/About/AboutProcessor.swift",
            "BitwardenShared/UI/Platform/Settings/Settings/About/AboutView.swift",
            "BitwardenShared/UI/Platform/Settings/Settings/AccountSecurity/AccountSecurityProcessor.swift",
            "BitwardenShared/UI/Platform/Settings/Settings/Vault/VaultSettingsProcessor.swift",
            "BitwardenShared/UI/Auth/Login/TwoFactorAuth/TwoFactorAuthProcessor.swift",
        ] {
            let source = try read(file)
            // (the Duo callback of the two-factor page still needs the server's web vault base URL; it is no link)
            if !file.contains("TwoFactorAuth") { XCTAssertFalse(source.contains("webVaultURL"), file) }
            XCTAssertFalse(source.contains("importItemsURL"), file)
            XCTAssertFalse(source.contains("recoveryCodeURL"), file)
            XCTAssertFalse(source.contains("twoStepLoginUrl"), file)
        }
    }

    /// The preloaded item state is handed over once and expires (no decrypted data stays around).
    @MainActor
    func test_preloadCache_takeOnce_andExpires() {
        ViewItemPreloadCache.clear()
        let state = ViewItemState()
        ViewItemPreloadCache.store(state, id: "a")
        XCTAssertNotNil(ViewItemPreloadCache.take(id: "a"))
        XCTAssertNil(ViewItemPreloadCache.take(id: "a"), "taken once")

        ViewItemPreloadCache.store(state, id: "b", date: Date().addingTimeInterval(-ViewItemPreloadCache.lifetime - 1))
        XCTAssertNil(ViewItemPreloadCache.take(id: "b"), "expired")
    }

    /// The server text of the menus is the URL without a trailing slash.
    func test_serverText() throws {
        XCTAssertEqual(try XCTUnwrap(URL(string: "https://vault.example.com/")).passYServerText, "https://vault.example.com")
        XCTAssertEqual(try XCTUnwrap(URL(string: "http://localhost:8089")).passYServerText, "http://localhost:8089")
    }
}
