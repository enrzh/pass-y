import BitwardenKit
import Foundation
import TestHelpers
import Testing

@testable import BitwardenShared

// MARK: - OfflineCopyServerMatchPropertyTests

/// Property tests for the match of an offline copy with the server chosen at the login.
struct OfflineCopyServerMatchPropertyTests {
    typealias Service = DefaultOfflineCopyService

    /// The same server written with its default port, with another letter case in the host or with a trailing slash is
    /// the same server (a copy made for `https://vault.example.com` is offered for `https://vault.example.com:443`).
    @Test
    func isSameServerIgnoresNotationDifferences() async {
        await forAll(
            "a901c2ac0: offline copy: notation differences do not make another server",
            cases: 500,
            generate: { rng in (rng.pick(["vault.example.com", "a.b"]), rng.pick(["", "/bw"]), rng.bool(), rng.bool(), rng.bool()) },
            holds: { input in
                let (host, path, upper, slash, explicitPort) = input
                let plain = EnvironmentURLData(base: URL(string: "https://\(host)\(path)"))
                let variant = EnvironmentURLData(base: URL(
                    string: "https://\(upper ? host.uppercased() : host)\(explicitPort ? ":443" : "")\(path)\(slash ? "/" : "")",
                ))
                return Service.isSameServer(plain, nil, variant)
            },
        )
    }
}
