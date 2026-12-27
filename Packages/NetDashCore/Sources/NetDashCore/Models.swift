import Foundation

// MARK: - Checks

public enum CheckState: String, Codable, Sendable { case ok, warn, fail }

public struct CheckResult: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var label: String
    public var state: CheckState
    public var message: String
    public var ms: Int?
    /// LAT and WIF only appear when something is wrong, as in the script.
    public var hiddenWhenOK: Bool

    public init(id: String, label: String, state: CheckState, message: String, ms: Int? = nil, hiddenWhenOK: Bool = false) {
        self.id = id; self.label = label; self.state = state
        self.message = message; self.ms = ms; self.hiddenWhenOK = hiddenWhenOK
    }

    public var isVisible: Bool { !(hiddenWhenOK && state == .ok) }
}

public protocol NetCheck: Sendable {
    var id: String { get }
    var label: String { get }
    func run() async -> CheckResult
}

public enum BuiltInCheck: String, CaseIterable, Codable, Sendable, Identifiable {
    case prt, tls, dns, v6, lat, wif
    public var id: String { rawValue }
    public var label: String { rawValue.uppercased() }
    public var summary: String {
        switch self {
        case .prt: "Captive portal (Apple probe)"
        case .tls: "TLS connection to Cloudflare"
        case .dns: "DNS resolver leak while on VPN"
        case .v6: "IPv6 exposed while on VPN"
        case .lat: "Slow or timed-out response"
        case .wif: "Unfamiliar Wi-Fi while VPN is off"
        }
    }
}

// MARK: - Settings

public struct ServerCheckConfig: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var label: String
    /// Tried in order. http(s): any response counts as up. tcp: the port accepting a connection counts as up.
    public var urls: [String]
    public var timeout: Double
    public var enabled: Bool
    public var alertOnChange: Bool
    /// Show AWAY instead of DOWN when Tailscale is not connected.
    public var tailscaleOnly: Bool

    public init(id: String = UUID().uuidString, title: String, label: String, urls: [String],
                timeout: Double = 3, enabled: Bool = true, alertOnChange: Bool = true, tailscaleOnly: Bool = false) {
        self.id = id; self.title = title; self.label = label; self.urls = urls; self.timeout = timeout
        self.enabled = enabled; self.alertOnChange = alertOnChange; self.tailscaleOnly = tailscaleOnly
    }

    public static let home = ServerCheckConfig(
        id: LocalDefaults.serverID, title: LocalDefaults.serverName, label: LocalDefaults.serverLabel,
        urls: ["http://\(LocalDefaults.serverHost)", "http://\(LocalDefaults.serverIP)"],
        tailscaleOnly: true)

    /// nil when the address is usable; otherwise why it is not.
    public static func problem(with address: String) -> String? {
        guard let c = URLComponents(string: address.trimmingCharacters(in: .whitespaces)),
              let scheme = c.scheme?.lowercased(), ["http", "https", "tcp"].contains(scheme),
              let host = c.host, !host.isEmpty
        else { return "Use an address such as http://host:port or tcp://host:22" }
        if scheme == "tcp" && !(1...65535).contains(c.port ?? 0) { return "A tcp:// address needs a port, such as tcp://host:22" }
        if c.user != nil || c.password != nil { return "Do not put a user name or password in the address" }
        return nil
    }
}

public enum ThemeName: String, Codable, Sendable, CaseIterable, Identifiable {
    case vermilion, mono, matrix
    public var id: String { rawValue }
}

public enum MediumLayout: String, Codable, Sendable, CaseIterable, Identifiable {
    case deck, count
    public var id: String { rawValue }
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var theme: ThemeName = .vermilion
    public var layout: MediumLayout = .deck
    public var latencyWarnMs = 450
    public var timeout: Double = 4
    public var builtIns: Set<BuiltInCheck> = Set(BuiltInCheck.allCases)
    public var servers: [ServerCheckConfig] = LocalDefaults.hasServer ? [.home] : []
    public var alertOnVpnDrop = true
    public var alertOnIpChange = true
    public var alertOnPortal = true
    public var alertCooldownMins = 15

    /// Stats agent address and weather place; nil means the default. Optional so older saved settings still load.
    public var statsURL: String?
    public var weatherPlace: String?
    /// Custom accent as "RRGGBB"; nil keeps the theme's own.
    public var accentHex: String?
    /// nil keeps the 24-hour clock.
    public var twelveHour: Bool?
    public var usesTwelveHour: Bool { twelveHour ?? false }
    public var useLocation: Bool?
    public var usesLocation: Bool { useLocation ?? true }

    public static let defaultStatsURL = "http://\(LocalDefaults.serverHost):9785/stats"
    public var effectiveStatsURL: String { statsURL?.isEmpty == false ? statsURL! : Self.defaultStatsURL }

    public init() {}

    /// Ids of every check that is switched on, servers first (as in the script).
    public var activeCheckIDs: [String] {
        servers.filter(\.enabled).map(\.id) + BuiltInCheck.allCases.filter { builtIns.contains($0) }.map(\.id)
    }
}

// MARK: - Measurements

public struct Facts: Codable, Sendable, Equatable {
    public var ts: Date
    public var latency: Int?
    public var ip: String?
    public var colo = ""
    public var tls = ""
    public var http = ""
    public var warp = "off"
    public var dnsIp: String?
    public var dnsOrg = ""
    public var v6: String?
    public var portal: Bool?
    public var city = ""
    public var region = ""
    public var country = ""
    public var org = ""
    /// "lat,lon" estimated from the public IP.
    public var coords: String?

    public init(ts: Date = Date()) { self.ts = ts }

    public var asn: String {
        org.range(of: "^AS[0-9]+", options: .regularExpression).map { String(org[$0]) } ?? ""
    }
    public var isp: String {
        org.replacingOccurrences(of: "^AS[0-9]+\\s*", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}

public struct DeviceNetwork: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable { case wifi, cell, other, none }
    public var kind: Kind = .none
    public var lan = ""
    public var tailscale = false
    public init(kind: Kind = .none, lan: String = "", tailscale: Bool = false) {
        self.kind = kind; self.lan = lan; self.tailscale = tailscale
    }
}

public struct Baseline: Codable, Sendable, Equatable {
    public var asn: String
    public var country: String
    public var dnsOrg: String
    public var ssid: String
    public var ts: Date
    public init(asn: String, country: String, dnsOrg: String, ssid: String, ts: Date = Date()) {
        self.asn = asn; self.country = country; self.dnsOrg = dnsOrg; self.ssid = ssid; self.ts = ts
    }
}

/// What a Shortcuts automation reports; iOS does not give this app the Wi-Fi name directly.
public struct ShortcutInfo: Codable, Sendable, Equatable {
    public var ssid: String
    public var vpn: Bool
    public var ts: Date
    public init(ssid: String, vpn: Bool, ts: Date = Date()) { self.ssid = ssid; self.vpn = vpn; self.ts = ts }
    public var isStale: Bool { Date().timeIntervalSince(ts) > 6 * 3600 }
}

public struct SpeedResult: Codable, Sendable, Equatable {
    public var mbps: Double
    public var ts: Date
    public var upMbps: Double?
    public init(mbps: Double, ts: Date = Date(), upMbps: Double? = nil) { self.mbps = mbps; self.ts = ts; self.upMbps = upMbps }
}

public struct LogEvent: Codable, Sendable, Equatable, Identifiable {
    public var id = UUID()
    public var ts: Date
    public var type: String
    public var detail: String
    public init(_ type: String, _ detail: String, ts: Date = Date()) {
        self.type = type; self.detail = detail; self.ts = ts
    }
}

// MARK: - Stored reading

public enum SecurityLevel: String, Codable, Sendable { case safe = "SAFE", warn = "WARN", risk = "RISK" }

public struct Reading: Codable, Sendable, Equatable {
    public var facts: Facts
    public var network: DeviceNetwork
    public var checks: [CheckResult] = []
    public var vpnOn = false
    public var vpnWhy = "DIRECT"
    public var dnsTag = "?"
    public var ssid = ""
    public var history: [Int] = []
    public var ipSince: Date
    public var ipChanges = 0
    public var cached = false
    public var offline = false
    public var checkedAt: Date

    public init(facts: Facts, network: DeviceNetwork) {
        self.facts = facts; self.network = network
        self.ipSince = facts.ts; self.checkedAt = facts.ts
    }

    /// Visible checks, restricted to `only` when a widget picked its own set.
    public func visibleChecks(only: Set<String>? = nil) -> [CheckResult] {
        checks.filter { $0.isVisible && (only?.contains($0.id) ?? true) }
    }

    public static func level(of checks: [CheckResult]) -> SecurityLevel {
        if checks.contains(where: { $0.state == .fail }) { return .risk }
        return checks.contains(where: { $0.state == .warn }) ? .warn : .safe
    }

    public static func healthRatio(of checks: [CheckResult]) -> Double {
        checks.isEmpty ? 0 : Double(checks.filter { $0.state == .ok }.count) / Double(checks.count)
    }
}

public struct LatencyStats: Equatable, Sendable {
    public var min = 0, avg = 0, max = 0, jitter = 0, loss = 0

    public init(_ history: [Int]) {
        let v = history.filter { $0 > 0 }
        if !history.isEmpty {
            loss = Int((Double(history.count - v.count) / Double(history.count) * 100).rounded())
        }
        guard !v.isEmpty else { return }
        min = v.min()!; max = v.max()!
        avg = Int((Double(v.reduce(0, +)) / Double(v.count)).rounded())
        if v.count > 1 {
            let sum = zip(v.dropFirst(), v).reduce(0) { $0 + abs($1.0 - $1.1) }
            jitter = Int((Double(sum) / Double(v.count - 1)).rounded())
        }
    }
}

// MARK: - Formatting

public enum Format {
    public static func age(_ interval: TimeInterval) -> String {
        let s = Swift.max(0, Int(interval.rounded()))
        if s < 60 { return "\(s)S" }
        let m = Int((Double(s) / 60).rounded())
        if m < 60 { return "\(m)M" }
        let h = Int((Double(m) / 60).rounded())
        return h < 48 ? "\(h)H" : "\(Int((Double(h) / 24).rounded()))D"
    }

    public static func shortIP(_ ip: String?) -> String {
        guard let ip, !ip.isEmpty else { return "?" }
        guard ip.contains(":") else { return ip }
        let p = ip.split(separator: ":").map(String.init)
        return p.count <= 3 ? ip : "\(p[0]):\(p[1])..\(p[p.count - 1])"
    }

    /// "15:05", or "3:05" in 12-hour form; `meridiem` supplies the AM or PM separately.
    public static func hhmm(_ date: Date, twelveHour: Bool = false) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = c.hour ?? 0
        if twelveHour { return String(format: "%d:%02d", (hour + 11) % 12 + 1, c.minute ?? 0) }
        return String(format: "%02d:%02d", hour, c.minute ?? 0)
    }

    public static func meridiem(_ date: Date) -> String {
        Calendar.current.component(.hour, from: date) < 12 ? "AM" : "PM"
    }

    public static func time(_ date: Date, twelveHour: Bool) -> String {
        twelveHour ? "\(hhmm(date, twelveHour: true)) \(meridiem(date))" : hhmm(date)
    }
}
