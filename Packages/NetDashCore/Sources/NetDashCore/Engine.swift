import Foundation
import UserNotifications

/// The script's `collect()` and `main()`.
public struct Engine: Sendable {
    public let store: Store
    public init(store: Store = .shared) { self.store = store }

    /// Measures and saves. A reading younger than `maxAge` is reused, so several widgets do not each add a sample.
    public func refresh(maxAge: TimeInterval = 0) async -> Reading {
        if maxAge > 0, let last = store.reading, Date().timeIntervalSince(last.checkedAt) < maxAge { return last }

        let settings = store.settings
        let network = await DeviceProbe.current()
        async let serverResults = runServers(settings, tailscale: network.tailscale)
        async let snapshot = fetchStats(settings, tailscale: network.tailscale)
        let facts = await collect(previous: store.reading?.facts, timeout: settings.timeout)
        let servers = await serverResults
        store.save(await snapshot)
        let fahrenheit = Locale.current.measurementSystem == .us
        var device: Place?
        if settings.usesLocation && (settings.weatherPlace ?? "").isEmpty {
            device = await DeviceLocation.current(last: store.place)
            if let device { store.save(device) } else { device = store.place }
        }
        if let weather = await WeatherService.fetch(
            place: settings.weatherPlace ?? "", device: device, ipCoords: facts.coords ?? store.reading?.facts.coords,
            ipCity: facts.city, fahrenheit: fahrenheit, cached: store.weather) {
            store.save(weather)
        }

        // Re-read after the slow part: another process may have saved meanwhile.
        let (reading, alerts) = store.locked { () -> (Reading, [Alert]) in
            let prev = store.reading
            let reading = Self.assemble(
                fresh: facts, network: network, servers: servers, previous: prev,
                settings: settings, baseline: store.baseline, shortcut: store.shortcut)
            let change = Transitions.between(prev, reading, settings: settings)
            store.append(change.events)
            if !reading.offline { store.save(reading) }
            let due = change.alerts.filter { store.claimAlert($0.key, cooldownMins: settings.alertCooldownMins) }
            return (reading, due)
        }
        await Self.post(alerts)
        return reading
    }

    public static func assemble(fresh: Facts, network: DeviceNetwork, servers: [CheckResult], previous: Reading?,
                                settings: AppSettings, baseline: Baseline?, shortcut: ShortcutInfo?) -> Reading {
        var facts = fresh
        var cached = false
        if fresh.ip == nil {
            guard let previous else {
                var r = Reading(facts: fresh, network: network)
                r.offline = true
                r.checks = servers
                return r
            }
            facts = previous.facts
            if fresh.portal == false { facts.portal = false }
            cached = true
        }

        let context = Analyzer.context(facts: facts, network: network, baseline: baseline,
                                       shortcut: shortcut, settings: settings)
        var r = Reading(facts: facts, network: network)
        r.cached = cached
        r.checkedAt = fresh.ts
        r.vpnOn = context.vpn.on
        r.vpnWhy = context.vpn.why
        r.dnsTag = context.dnsTag
        r.ssid = context.ssid
        r.checks = servers + BuiltInCheck.allCases
            .filter { settings.builtIns.contains($0) }
            .map { BuiltInNetCheck(kind: $0, context: context).evaluate() }
        // A failed request is recorded as 0 so loss can be inferred.
        r.history = Array(((previous?.history ?? []) + [cached ? 0 : facts.latency ?? 0]).suffix(Store.maxHistory))

        let sameIP = previous?.facts.ip == facts.ip
        r.ipSince = sameIP ? previous!.ipSince : facts.ts
        r.ipChanges = (previous?.ipChanges ?? 0) + (previous?.facts.ip != nil && !sameIP ? 1 : 0)
        return r
    }

    private func runServers(_ settings: AppSettings, tailscale: Bool) async -> [CheckResult] {
        let checks: [any NetCheck] = settings.servers.filter(\.enabled)
            .map { ServerCheck(config: $0, tailscaleConnected: tailscale) }
        return await withTaskGroup(of: (Int, CheckResult).self) { group in
            for (i, check) in checks.enumerated() { group.addTask { (i, await check.run()) } }
            var out: [(Int, CheckResult)] = []
            for await r in group { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private func fetchStats(_ settings: AppSettings, tailscale: Bool) async -> ServerSnapshot {
        if !LocalDefaults.hasServer && (settings.statsURL ?? "").isEmpty { return ServerSnapshot(status: .unset) }
        if let data = await HTTP.data(settings.effectiveStatsURL, timeout: 4),
           let stats = try? JSONDecoder().decode(ServerStats.self, from: data) {
            return ServerSnapshot(stats: stats, received: Date(), status: .ok)
        }
        let last = store.server
        return ServerSnapshot(stats: last?.stats, received: last?.received, status: tailscale ? .noAgent : .away)
    }

    private struct IPInfo: Decodable { var city, region, country, org, loc: String? }
    private struct EDNS: Decodable {
        struct DNS: Decodable { var ip: String?; var geo: String? }
        var dns: DNS?
    }

    private func collect(previous: Facts?, timeout: Double) async -> Facts {
        async let trace: (String?, Int) = {
            let start = Date()
            let text = await HTTP.text("https://cloudflare.com/cdn-cgi/trace", timeout: timeout)
            return (text, Int(Date().timeIntervalSince(start) * 1000))
        }()
        async let ednsData = HTTP.data("http://edns.ip-api.com/json", timeout: timeout)
        async let v6Text = HTTP.text("https://api64.ipify.org", timeout: min(timeout, 3))
        async let portalText = HTTP.text("http://captive.apple.com/hotspot-detect.html", timeout: min(timeout, 3))

        let (text, ms) = await trace
        let t = Self.parseTrace(text)
        var f = Facts()
        f.latency = text == nil ? nil : max(1, ms)
        f.ip = t["ip"]
        f.colo = t["colo"] ?? ""
        f.tls = t["tls"] ?? ""
        f.http = t["http"] ?? ""
        f.warp = t["warp"] ?? "off"
        let edns = await ednsData.flatMap { try? JSONDecoder().decode(EDNS.self, from: $0) }
        f.dnsIp = edns?.dns?.ip
        let ednsGeo = edns?.dns?.geo ?? ""
        let v6 = await v6Text?.trimmingCharacters(in: .whitespacesAndNewlines)
        f.v6 = v6.flatMap { $0.contains(":") && !$0.contains("<") ? $0 : nil }
        f.portal = await portalText.map { $0.contains("Success") }

        let needGeo = f.ip != nil && !(previous?.ip == f.ip && previous?.org.isEmpty == false && previous?.coords != nil)
        let needDNS = f.dnsIp != nil && !(previous?.dnsIp == f.dnsIp && previous?.dnsOrg.isEmpty == false)
        let geoIP = needGeo ? f.ip : nil
        let dnsIP = needDNS ? f.dnsIp : nil
        async let geoInfo = lookup(geoIP, timeout: timeout)
        async let dnsInfo = lookup(dnsIP, timeout: timeout)
        let (geo, dns) = await (geoInfo, dnsInfo)

        if let geo {
            f.city = geo.city ?? ""; f.region = geo.region ?? ""
            f.country = geo.country ?? t["loc"] ?? ""; f.org = geo.org ?? ""
            f.coords = geo.loc
        } else if let p = previous, p.ip == f.ip {
            f.city = p.city; f.region = p.region; f.country = p.country; f.org = p.org; f.coords = p.coords
        } else {
            f.country = t["loc"] ?? ""
        }
        if let org = dns?.org { f.dnsOrg = org }
        else if let p = previous, p.dnsIp == f.dnsIp, !p.dnsOrg.isEmpty { f.dnsOrg = p.dnsOrg }
        else { f.dnsOrg = ednsGeo }
        return f
    }

    private func lookup(_ ip: String?, timeout: Double) async -> IPInfo? {
        guard let ip, let data = await HTTP.data("https://ipinfo.io/\(ip)/json", timeout: timeout),
              let info = try? JSONDecoder().decode(IPInfo.self, from: data),
              info.org != nil || info.country != nil
        else { return nil }
        return info
    }

    static func parseTrace(_ text: String?) -> [String: String] {
        var out: [String: String] = [:]
        for line in (text ?? "").split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2 { out[String(parts[0])] = String(parts[1]).trimmingCharacters(in: .whitespaces) }
        }
        return out
    }

    private static func post(_ alerts: [Alert]) async {
        // Not available outside an app bundle (unit tests).
        guard !alerts.isEmpty, Bundle.main.bundleIdentifier != nil else { return }
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            try? await UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: alert.key, content: content, trigger: nil))
        }
    }

    // MARK: - Actions from the app

    public static let speedBytes = 5_000_000

    public func speedTest() async -> Double? {
        let start = Date()
        guard let data = await HTTP.data("https://speed.cloudflare.com/__down?bytes=\(Self.speedBytes)", timeout: 25),
              data.count >= Self.speedBytes / 2
        else { return nil }
        let secs = max(0.05, Date().timeIntervalSince(start))
        let mbps = (Double(data.count) * 8 / secs / 1e6 * 10).rounded() / 10
        let up = await uploadTest()
        store.locked {
            store.save(SpeedResult(mbps: mbps, upMbps: up))
            store.append([LogEvent("SPD", "down \(mbps)" + (up.map { " up \($0)" } ?? "") + " Mbps")])
        }
        return mbps
    }

    private func uploadTest() async -> Double? {
        let bytes = 2_000_000
        var request = URLRequest(url: URL(string: "https://speed.cloudflare.com/__up")!, timeoutInterval: 25)
        request.httpMethod = "POST"
        let start = Date()
        guard let (_, response) = try? await URLSession.shared.upload(for: request, from: Data(count: bytes)),
              (response as? HTTPURLResponse)?.statusCode == 200
        else { return nil }
        return (Double(bytes) * 8 / max(0.05, Date().timeIntervalSince(start)) / 1e6 * 10).rounded() / 10
    }

    public func setBaseline(from r: Reading) {
        let ssid = r.ssid
        store.locked {
            store.save(Baseline(asn: r.facts.asn, country: r.facts.country, dnsOrg: r.facts.dnsOrg, ssid: ssid))
            store.append([LogEvent("BASE", "\(r.facts.asn) \(ssid)")])
        }
    }

    public func record(_ info: ShortcutInfo) {
        store.locked {
            if store.shortcut?.ssid != info.ssid { store.append([LogEvent("NET", "wifi \(info.ssid)")]) }
            store.save(info)
        }
    }

    public func report(_ r: Reading) -> String {
        let f = r.facts
        let st = LatencyStats(r.history)
        let speed = store.speed.map { "SPD: \($0.mbps) Mbps (\(Format.age(Date().timeIntervalSince($0.ts))) ago)" } ?? "SPD: none"
        return [
            "NET.GLYPH v5 Report — \(f.ts.ISO8601Format())",
            "VPN: \(r.vpnOn ? "ON" : "OFF") (\(r.vpnWhy))",
            "SEC: \(Reading.level(of: r.visibleChecks()).rawValue)",
            "PUB: \(f.ip ?? "?")" + (f.v6.map { " | V6: \($0)" } ?? ""),
            "ISP: \(f.org.isEmpty ? "?" : f.org)",
            "LOC: " + [f.city, f.region, f.country].filter { !$0.isEmpty }.joined(separator: ", "),
            "COLO: \(f.colo) | TLS: \(f.tls) | HTTP: \(f.http)",
            "DNS: \(f.dnsIp ?? "?") (\(f.dnsOrg.isEmpty ? r.dnsTag : f.dnsOrg))",
            "NET: \(r.network.kind.rawValue) \(r.ssid)" + (r.network.lan.isEmpty ? "" : " | LAN \(r.network.lan)")
                + " | Tailscale: \(r.network.tailscale ? "on" : "off")",
            "LAT: \(f.latency.map(String.init) ?? "?")ms | avg \(st.avg) min \(st.min) max \(st.max) jit \(st.jitter) loss \(st.loss)% (inferred)",
            speed,
            "CHECKS: " + r.checks.map { "\($0.label)=\($0.state.rawValue)(\($0.message))" }.joined(separator: ", "),
        ].joined(separator: "\n")
    }
}
