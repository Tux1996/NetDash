import Foundation

public struct ServerCheck: NetCheck {
    public let config: ServerCheckConfig
    public let tailscaleConnected: Bool
    public var id: String { config.id }
    public var label: String { config.label }

    public init(config: ServerCheckConfig, tailscaleConnected: Bool) {
        self.config = config; self.tailscaleConnected = tailscaleConnected
    }

    static func reachable(_ address: String, timeout: Double) async -> Bool {
        let trimmed = address.trimmingCharacters(in: .whitespaces)
        if let c = URLComponents(string: trimmed), c.scheme?.lowercased() == "tcp" {
            guard let host = c.host, let port = c.port else { return false }
            return await TCP.connects(host: host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")),
                                      port: port, timeout: timeout)
        }
        return await HTTP.responds(trimmed, timeout: timeout)
    }

    public func run() async -> CheckResult {
        for url in config.urls {
            let start = Date()
            if await Self.reachable(url, timeout: config.timeout) {
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                return CheckResult(id: id, label: label, state: .ok, message: "\(ms)MS", ms: ms)
            }
        }
        let away = config.tailscaleOnly && !tailscaleConnected
        return CheckResult(id: id, label: label, state: .warn, message: away ? "AWAY" : "DOWN")
    }
}

/// A built-in judged from facts already collected.
public struct BuiltInNetCheck: NetCheck {
    public let kind: BuiltInCheck
    public let context: AnalysisContext
    public var id: String { kind.id }
    public var label: String { kind.label }

    public init(kind: BuiltInCheck, context: AnalysisContext) { self.kind = kind; self.context = context }

    public func run() async -> CheckResult { evaluate() }

    public func evaluate() -> CheckResult {
        let f = context.facts
        func result(_ s: CheckState, _ m: String, hidden: Bool = false) -> CheckResult {
            CheckResult(id: id, label: label, state: s, message: m, hiddenWhenOK: hidden)
        }
        switch kind {
        case .prt:
            guard let portal = f.portal else { return result(.warn, "ERR") }
            return portal ? result(.ok, "OK") : result(.fail, "CAPTIVE")
        case .tls:
            guard f.latency != nil else { return result(.fail, "BLOCKED") }
            return result(.ok, f.tls.isEmpty ? "OK" : f.tls)
        case .dns:
            if context.vpn.on, let base = context.baseline, !base.dnsOrg.isEmpty,
               f.dnsOrg == base.dnsOrg, f.dnsOrg != f.org {
                return result(.fail, "LEAK")
            }
            return f.dnsIp == nil ? result(.warn, "?") : result(.ok, context.dnsTag)
        case .v6:
            if f.v6 != nil && context.vpn.on { return result(.warn, "EXPOSED") }
            return result(.ok, f.v6 == nil ? "OFF" : "ON")
        case .lat:
            guard let ms = f.latency else { return result(.fail, "TIMEOUT", hidden: true) }
            return ms > context.latencyWarnMs ? result(.warn, "HIGH", hidden: true) : result(.ok, "\(ms)MS", hidden: true)
        case .wif:
            if !context.vpn.on, context.onWiFi, let home = context.baseline?.ssid, !home.isEmpty,
               !context.ssid.isEmpty, context.ssid != home {
                return result(.warn, "UNTRUSTED", hidden: true)
            }
            return result(.ok, "OK", hidden: true)
        }
    }
}
