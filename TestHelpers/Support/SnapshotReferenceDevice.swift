import Foundation
import UIKit

/// The simulator the snapshot reference images were recorded on.
///
/// Snapshot images depend on the device (screen size, scale, safe areas, fonts). They are only comparable on the
/// reference device, so snapshot tests (`BaseBitwardenTestCase`) are skipped, with a message that names it, on any
/// other simulator instead of failing. See `Docs/Testing.md`, "Snapshot reference device".
public enum SnapshotReferenceDevice {
    /// The name of the reference simulator.
    public static let name = "iPhone 18 Pro"

    /// The major iOS version of the reference simulator runtime.
    public static let osMajorVersion = 27

    /// The environment variable that runs the snapshot tests on any device.
    public static let overrideVariable = "SKIP_SIMULATOR_CHECK_FOR_TESTS"

    /// Whether the check is switched off (`SKIP_SIMULATOR_CHECK_FOR_TESTS=true`).
    public static var checkIsDisabled: Bool {
        ProcessInfo.processInfo.environment[overrideVariable] == "true"
    }

    /// The name of the simulator the tests run on.
    public static var currentName: String {
        ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? UIDevice.current.name
    }

    /// Whether the tests run on the reference device and runtime.
    public static var isCurrent: Bool {
        isReference(deviceName: currentName, systemVersion: UIDevice.current.systemVersion)
    }

    /// Whether a device name and system version are the reference's.
    public static func isReference(deviceName: String, systemVersion: String) -> Bool {
        deviceName == name && systemVersion.split(separator: ".").first.flatMap { Int($0) } == osMajorVersion
    }

    /// Why a snapshot test was skipped.
    public static var skipMessage: String {
        """
        Snapshot references are recorded on \(name) (iOS \(osMajorVersion)); this run is on \(currentName) \
        (iOS \(UIDevice.current.systemVersion)). Skipped. Use the reference simulator, or set \(overrideVariable)=true \
        (xcodebuild: TEST_RUNNER_\(overrideVariable)=true) to run the comparison anyway.
        """
    }
}
