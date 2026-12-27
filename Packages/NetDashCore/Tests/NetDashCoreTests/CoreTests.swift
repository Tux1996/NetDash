import Network
import XCTest
@testable import NetDashCore

final class CoreTests: XCTestCase {
    private func facts(ip: String? = "1.2.3.4", org: String = "AS1 Home ISP", latency: Int? = 40) -> Facts {
        var f = Facts()
        f.ip = ip; f.org = org; f.latency = latency; f.portal = true
        f.dnsIp = "9.9.9.9"; f.dnsOrg = "AS19281 Quad9"; f.country = "US"
        return f
    }

    private func assemble(_ f: Facts, previous: Reading? = nil, servers: [CheckResult] = [],
                          baseline: Baseline? = nil, network: DeviceNetwork = DeviceNetwork(kind: .wifi)) -> Reading {
        Engine.assemble(fresh: f, network: network, servers: servers, previous: previous,
                        settings: withServer, baseline: baseline, shortcut: nil)
    }

    /// An unconfigured build has no default server, so tests add it.
    private var withServer: AppSettings {
        var s = AppSettings()
        s.servers = [.home]
        return s
    }

    private func server(_ state: CheckState, _ msg: String) -> CheckResult {
        CheckResult(id: "server", label: "SRV", state: state, message: msg, ms: state == .ok ? 12 : nil)
    }

    func testLatencyStats() {
        let s = LatencyStats([100, 0, 140, 120])
        XCTAssertEqual([s.min, s.avg, s.max, s.jitter, s.loss], [100, 120, 140, 30, 25])
        XCTAssertEqual(LatencyStats([0, 0]).loss, 100)
    }

    func testHealthyReadingIsSafeAndHidesQuietChecks() {
        let r = assemble(facts())
        XCTAssertFalse(r.vpnOn)
        XCTAssertEqual(Reading.level(of: r.visibleChecks()), .safe)
        XCTAssertEqual(r.visibleChecks().map(\.label), ["PRT", "TLS", "DNS", "V6"])
        XCTAssertEqual(r.dnsTag, "PUB")
    }

    func testSlowResponseWarnsAndCaptivePortalFails() {
        var f = facts(latency: 900)
        XCTAssertEqual(Reading.level(of: assemble(f).visibleChecks()), .warn)
        f.portal = false
        XCTAssertEqual(Reading.level(of: assemble(f).visibleChecks()), .risk)
    }

    func testVPNEstimateAndDNSLeak() {
        let base = Baseline(asn: "AS1", country: "US", dnsOrg: "AS1 Home ISP", ssid: "home")
        var f = facts(org: "AS2 Mullvad VPN")
        f.dnsOrg = "AS1 Home ISP"
        f.v6 = "2001:db8::1"
        let r = assemble(f, baseline: base)
        XCTAssertTrue(r.vpnOn)
        XCTAssertEqual(r.checks.first { $0.label == "DNS" }?.message, "LEAK")
        XCTAssertEqual(r.checks.first { $0.label == "V6" }?.state, .warn)
    }

    func testFailedTraceKeepsLastValuesAndCountsAsLoss() {
        let first = assemble(facts())
        let second = assemble(facts(ip: nil, latency: nil), previous: first)
        XCTAssertTrue(second.cached)
        XCTAssertEqual(second.facts.ip, "1.2.3.4")
        XCTAssertEqual(second.history, [40, 0])
        XCTAssertTrue(assemble(facts(ip: nil, latency: nil)).offline)
    }

    func testTransitions() {
        let a = assemble(facts(), servers: [server(.ok, "12MS")])
        let b = assemble(facts(ip: "5.6.7.8"), previous: a, servers: [server(.warn, "AWAY")])
        let t = Transitions.between(a, b, settings: withServer)
        XCTAssertEqual(t.events.map(\.type), ["IP CHG", "SRV DOWN"])
        XCTAssertEqual(t.alerts.map(\.key), ["server_down"])
        XCTAssertEqual(b.ipChanges, 1)
    }

    func testStoreCooldownLogLimitAndReset() {
        let store = Store(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        XCTAssertTrue(store.claimAlert("k", cooldownMins: 15))
        XCTAssertFalse(store.claimAlert("k", cooldownMins: 15))
        XCTAssertTrue(store.claimAlert("k", cooldownMins: 15, now: Date().addingTimeInterval(901)))
        store.append((0..<30).map { LogEvent("T", "\($0)") })
        XCTAssertEqual(store.log.count, 20)
        XCTAssertEqual(store.log.first?.detail, "29")
        var s = AppSettings(); s.latencyWarnMs = 100
        store.save(s); store.resetData()
        XCTAssertEqual(store.settings.latencyWarnMs, 100)
        XCTAssertTrue(store.log.isEmpty)
    }

    func testTCPCheck() async throws {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { $0.start(queue: .global()) }
        let ready = expectation(description: "listening")
        listener.stateUpdateHandler = { if case .ready = $0 { ready.fulfill() } }
        listener.start(queue: .global())
        await fulfillment(of: [ready], timeout: 2)
        let port = Int(listener.port!.rawValue)
        let check = ServerCheck(config: ServerCheckConfig(title: "T", label: "T", urls: ["tcp://127.0.0.1:\(port)"], timeout: 2),
                                    tailscaleConnected: false)
        let up = await check.run()
        XCTAssertEqual(up.state, .ok)
        listener.cancel()
        try await Task.sleep(for: .milliseconds(200))
        let down = await check.run()
        XCTAssertEqual(down.message, "DOWN")
    }

    func testAddressesAndTailscaleRange() {
        XCTAssertNil(ServerCheckConfig.problem(with: "tcp://100.64.0.1:22"))
        XCTAssertNotNil(ServerCheckConfig.problem(with: "tcp://100.64.0.1"))
        XCTAssertNil(ServerCheckConfig.problem(with: "http://100.64.0.1:8080"))
        XCTAssertNotNil(ServerCheckConfig.problem(with: "server:80"))
        XCTAssertNotNil(ServerCheckConfig.problem(with: "http://me:pw@host"))
        XCTAssertTrue(DeviceProbe.isTailscale("100.64.0.1"))
        XCTAssertFalse(DeviceProbe.isTailscale("100.128.0.1"))
        XCTAssertEqual(Format.shortIP("2001:db8:0:0:1:2:3:4"), "2001:db8..4")
    }
}

final class AppGroupTests: XCTestCase {
    func testResignedGroupsAreFound() {
        let profile = Data("""
        junk<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Entitlements</key><dict>
        <key>com.apple.security.application-groups</key><array><string>group.from.profile</string></array>
        </dict></dict></plist>junk
        """.utf8)
        XCTAssertEqual(AppGroup.candidates(info: ["ALTAppGroups": ["group.alt"]], profile: profile, configured: "group.built"),
                       ["group.alt", "group.built", "group.from.profile"])
        XCTAssertEqual(AppGroup.candidates(info: [:], profile: nil, configured: "group.built"), ["group.built"])
    }
}

final class ClockTests: XCTestCase {
    func testTwelveAndTwentyFourHour() {
        func at(_ h: Int, _ m: Int) -> Date { Calendar.current.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: h, minute: m))! }
        XCTAssertEqual(Format.time(at(0, 5), twelveHour: true), "12:05 AM")
        XCTAssertEqual(Format.time(at(12, 0), twelveHour: true), "12:00 PM")
        XCTAssertEqual(Format.time(at(15, 20), twelveHour: true), "3:20 PM")
        XCTAssertEqual(Format.time(at(3, 7), twelveHour: false), "03:07")
    }
}
