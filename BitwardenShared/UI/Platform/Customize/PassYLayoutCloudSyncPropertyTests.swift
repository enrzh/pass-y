import BitwardenKit
import Foundation
import TestHelpers
import Testing
import UIKit

@testable import BitwardenShared

// MARK: - PassYLayoutCloudSyncPropertyTests

/// Property tests for the iCloud layout sync: payload parsing and convergence of several devices.
///
/// Guards the "layout sync over iCloud" rounds (v1.31/v1.32): an older or newer or broken payload never overwrites a
/// good layout, the last edit wins, devices end on the same layout.
@MainActor
struct PassYLayoutCloudSyncPropertyTests {
    // MARK: Payload parsing

    static func parse(_ object: [String: Any]) throws -> PassYLayoutCloudValue {
        try PassYLayoutCloudValue(data: JSONSerialization.data(withJSONObject: object))
    }

    /// Encoding a payload and reading it back gives the same payload, and the newer-schema/version checks hold.
    @Test
    func payloadRoundTripAndClassification() async {
        await forAll(
            "0f2113e65: cloud sync: parse(encode(payload)) == payload; newer/broken classified",
            cases: 1000,
            generate: { rng in
                (
                    PassYLayoutPreferencesPropertyTests.generatePreferences(&rng),
                    rng.millisecondDate(),
                    rng.optional { $0.bool() },
                    rng.int(0 ... 5),
                )
            },
            holds: { input in
                let (layout, date, webIcons, mutation) = input
                let payload = PassYLayoutCloudPayload(modifiedAt: date, layout: layout, showWebIcons: webIcons)
                let data = try JSONEncoder().encode(payload)
                guard PassYLayoutCloudValue(data: data) == .payload(payload) else { return false }
                var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                switch mutation {
                case 0:
                    object["schema"] = PassYLayoutCloudPayload.currentSchema + 1
                    return try Self.parse(object) == .newer
                case 1:
                    var layoutObject = try #require(object["layout"] as? [String: Any])
                    layoutObject["version"] = PassYLayoutPreferences.currentVersion + 1
                    object["layout"] = layoutObject
                    return try Self.parse(object) == .newer
                case 2:
                    object["schema"] = nil
                    return try Self.parse(object) == .broken
                case 3:
                    var layoutObject = try #require(object["layout"] as? [String: Any])
                    layoutObject["home"] = nil
                    object["layout"] = layoutObject
                    return try Self.parse(object) == .broken
                case 4:
                    object["modifiedAt"] = "yesterday"
                    return try Self.parse(object) == .broken
                default:
                    return PassYLayoutCloudValue(data: nil) == .missing
                }
            },
        )
    }

    /// Whatever bytes iCloud delivers, reading them neither crashes nor yields a payload from garbage.
    @Test
    func garbageNeverParsesAsPayload() async {
        await forAll(
            "0f2113e65: cloud sync: random bytes are never a payload",
            cases: 1000,
            generate: { rng in
                Data(rng.array(length: 0 ... 64) { UInt8($0.int(0 ... 255)) })
            },
            shrink: { Shrink.array(Array($0)).map { Data($0) } },
            holds: { data in
                if case .payload = PassYLayoutCloudValue(data: data) { return false }
                return true
            },
        )
    }

    // MARK: Convergence

    /// One simulated device: its own settings, layout store, clock and replica of the iCloud key-value store.
    final class Device {
        let settings = MockAppSettingsStore()
        let replica = FakeUbiquitousStore()
        let center = NotificationCenter()
        var clock: Date
        var layout: PassYLayoutStore!
        var sync: PassYLayoutCloudSync!

        @MainActor
        init(clock: Date) {
            self.clock = clock
            layout = PassYLayoutStore(appSettingsStore: settings)
            sync = PassYLayoutCloudSync(
                layout: layout,
                appSettingsStore: settings,
                makeCloudStore: { [replica] in replica },
                notificationCenter: center,
                now: { [weak self] in self?.clock ?? .distantPast },
            )
            sync.setEnabled(true)
        }

        /// How many writes of the replica reached the server (a device only pushes what it changed).
        var pushedWrites = 0

        func pull(from server: inout Data?) {
            // A replica with an unsent change is not overwritten: iCloud merges by time, and the device pushes first.
            guard replica.writes == pushedWrites, server != replica.values[PassYLayoutCloudSync.key] else { return }
            replica.values[PassYLayoutCloudSync.key] = server
            center.post(
                name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
                object: nil,
                userInfo: [
                    NSUbiquitousKeyValueStoreChangeReasonKey: NSUbiquitousKeyValueStoreServerChange,
                    NSUbiquitousKeyValueStoreChangedKeysKey: [PassYLayoutCloudSync.key],
                ],
            )
        }

        func push(to server: inout Data?) {
            guard replica.writes > pushedWrites else { return }
            pushedWrites = replica.writes
            if let value = replica.values[PassYLayoutCloudSync.key] { server = value }
        }

        func foreground() {
            center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        }
    }

    enum Operation: CustomStringConvertible {
        case edit(device: Int, field: Int)
        case wait(device: Int, seconds: Double)
        case push(device: Int)
        case pull(device: Int)
        case foreground(device: Int)

        var description: String {
            switch self {
            case let .edit(device, field): "edit(d\(device), field \(field))"
            case let .wait(device, seconds): "wait(d\(device), \(seconds)s)"
            case let .push(device): "push(d\(device))"
            case let .pull(device): "pull(d\(device))"
            case let .foreground(device): "foreground(d\(device))"
            }
        }
    }

    static func edit(_ device: Device, field: Int) {
        switch field {
        case 0: device.layout.rows.showsIcon.toggle()
        case 1: device.layout.home.hidesEmptyCards.toggle()
        case 2: device.layout.codes.groupsDigits.toggle()
        case 3: device.layout.home.cardColors = device.layout.home.cardColors == .filled ? .colorful : .filled
        default: device.layout.rows.showsSubtitle.toggle()
        }
    }

    /// Runs the operations on two devices and then lets the network settle (every device pushes, pulls and comes to
    /// the foreground, a few rounds). Returns the two layouts.
    static func run(_ operations: [Operation], coarseClock: Bool) -> (PassYLayoutPreferences, PassYLayoutPreferences) {
        let start = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let devices = [Device(clock: start), Device(clock: start.addingTimeInterval(coarseClock ? 0 : 7200))]
        var server: Data?
        for operation in operations {
            switch operation {
            case let .edit(index, field): edit(devices[index], field: field)
            case let .wait(index, seconds): devices[index].clock = devices[index].clock.addingTimeInterval(seconds)
            case let .push(index): devices[index].push(to: &server)
            case let .pull(index): devices[index].pull(from: &server)
            case let .foreground(index): devices[index].foreground()
            }
        }
        for _ in 0 ..< 4 {
            for device in devices { device.push(to: &server) }
            for device in devices { device.pull(from: &server) }
            for device in devices { device.foreground() }
        }
        return (devices[0].layout.preferences, devices[1].layout.preferences)
    }

    static func generateOperation(_ rng: inout SplitMix64) -> Operation {
        let device = rng.int(0 ... 1)
        switch rng.int(0 ... 9) {
        case 0 ... 3: return .edit(device: device, field: rng.int(0 ... 4))
        case 4: return .wait(device: device, seconds: rng.pick([0.001, 1, 60, 3600]))
        case 5, 6: return .push(device: device)
        case 7, 8: return .pull(device: device)
        default: return .foreground(device: device)
        }
    }

    /// Two devices with the same iCloud account end on the same layout once iCloud has delivered everything, whatever
    /// they did in between, also when both change it at the same instant on clocks that agree.
    @Test
    func devicesConverge() async {
        await forAll(
            "0f2113e65: cloud sync: two devices converge to one layout",
            cases: 500,
            generate: { rng in (rng.array(length: 1 ... 14, Self.generateOperation), rng.bool()) },
            shrink: { input in Shrink.array(input.0).map { ($0, input.1) } },
            holds: { input in
                let (operations, coarseClock) = input
                let (first, second) = Self.run(operations, coarseClock: coarseClock)
                return first == second
            },
        )
    }

    /// After a change on one device and a full delivery, the other device shows that change (the last edit wins).
    @Test
    func lastEditWins() async {
        await forAll(
            "0f2113e65: cloud sync: an edit reaches the other device",
            cases: 500,
            generate: { rng in (rng.int(0 ... 4), rng.int(0 ... 1), rng.bool()) },
            holds: { input in
                let (field, editor, coarse) = input
                let (first, second) = Self.run([.edit(device: editor, field: field)], coarseClock: coarse)
                var expected = PassYLayoutPreferences.default
                let probe = Device(clock: Date())
                Self.edit(probe, field: field)
                expected = probe.layout.preferences
                return first == expected && second == expected
            },
        )
    }
}
