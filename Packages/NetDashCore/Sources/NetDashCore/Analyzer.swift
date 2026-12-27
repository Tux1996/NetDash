import Foundation

public struct VPNEstimate: Equatable, Sendable {
    public var on: Bool
    public var why: String
}

public struct AnalysisContext: Sendable {
    public var facts: Facts
    public var baseline: Baseline?
    public var vpn: VPNEstimate
    public var dnsTag: String
    public var latencyWarnMs: Int
    public var onWiFi: Bool
    public var ssid: String
}

/// The script's `analyze()`.
public enum Analyzer {
    public static let vpnKeywords = [
        "vpn", "mullvad", "nord", "proton", "expressvpn", "surfshark", "m247", "datacamp", "cyberghost",
        "private internet", "pia", "windscribe", "ipvanish", "tunnelbear", "hide.me", "hosting", "digitalocean",
        "linode", "vultr", "ovh", "amazon", "choopa", "leaseweb", "quadranet", "hetzner", "cloudflare",
        "wireguard", "tailscale", "warp", "fastly",
    ]
    public static let knownDNS = [
        "cloudflare", "google", "quad9", "opendns", "cisco", "adguard", "nextdns", "control d", "mullvad",
    ]

    public static func vpn(_ f: Facts, baseline: Baseline?, shortcut: ShortcutInfo?) -> VPNEstimate {
        let org = f.org.lowercased()
        var score = 0
        var why: [String] = []
        if f.warp == "on" || f.warp == "plus" { score += 3; why.append("WARP \(f.warp)") }
        if vpnKeywords.contains(where: org.contains) { score += 2; why.append("VPN/HOST ASN") }
        if let b = baseline {
            if !b.asn.isEmpty, !f.asn.isEmpty, b.asn != f.asn { score += 2; why.append("ASN!=HOME") }
            if !b.country.isEmpty, !f.country.isEmpty, b.country != f.country { score += 1; why.append("LOC!=HOME") }
        }
        // Unlike the script, an old Shortcut flag is ignored.
        if let s = shortcut, s.vpn, !s.isStale { score += 3; why.append("SC VPN") }
        return VPNEstimate(on: score >= 2, why: why.isEmpty ? "DIRECT" : why.joined(separator: " / "))
    }

    public static func dnsTag(_ f: Facts) -> String {
        guard f.dnsIp != nil else { return "?" }
        let dns = f.dnsOrg.lowercased()
        if knownDNS.contains(where: dns.contains) { return "PUB" }
        return !dns.isEmpty && dns == f.org.lowercased() ? "OWN" : "ISP"
    }

    public static func context(facts: Facts, network: DeviceNetwork, baseline: Baseline?,
                               shortcut: ShortcutInfo?, settings: AppSettings) -> AnalysisContext {
        let onWiFi = network.kind == .wifi
        return AnalysisContext(
            facts: facts, baseline: baseline, vpn: vpn(facts, baseline: baseline, shortcut: shortcut),
            dnsTag: dnsTag(facts), latencyWarnMs: settings.latencyWarnMs, onWiFi: onWiFi,
            ssid: onWiFi && shortcut?.isStale == false ? shortcut?.ssid ?? "" : "")
    }
}

public struct Alert: Equatable, Sendable {
    public var key: String
    public var title: String
    public var body: String
}

/// Events and notifications implied by going from one reading to the next.
public enum Transitions {
    public static func between(_ prev: Reading?, _ new: Reading, settings: AppSettings) -> (events: [LogEvent], alerts: [Alert]) {
        var events: [LogEvent] = []
        var alerts: [Alert] = []
        guard let prev else { return (events, alerts) }
        let ip = new.facts.ip ?? "?"

        if !new.cached {
            if prev.vpnOn && !new.vpnOn {
                events.append(LogEvent("VPN DROP", ip))
                if settings.alertOnVpnDrop {
                    alerts.append(Alert(key: "vpn_drop", title: "VPN Dropped", body: "Real IP exposed: \(ip) (\(new.facts.org))"))
                }
            }
            if let old = prev.facts.ip, old != ip {
                events.append(LogEvent("IP CHG", "\(Format.shortIP(old)) -> \(Format.shortIP(ip))"))
                if settings.alertOnIpChange && new.vpnOn {
                    alerts.append(Alert(key: "ip_chg", title: "VPN IP Changed", body: "\(old) -> \(ip)"))
                }
            }
        }

        for server in settings.servers where server.enabled {
            guard let was = prev.checks.first(where: { $0.id == server.id }),
                  let now = new.checks.first(where: { $0.id == server.id }),
                  (was.state == .ok) != (now.state == .ok)
            else { continue }
            let up = now.state == .ok
            events.append(LogEvent("\(server.label) \(up ? "UP" : "DOWN")", up ? "\(now.ms ?? 0) ms" : now.message.lowercased()))
            if server.alertOnChange {
                let why = server.tailscaleOnly ? "Not on Tailscale, or the server is down." : "No response from the server."
                alerts.append(Alert(
                    key: "\(server.id)_\(up ? "up" : "down")",
                    title: server.title + (up ? " is back up" : " is unreachable"),
                    body: up ? "Responded in \(now.ms ?? 0) ms" : why))
            }
        }

        if new.facts.portal == false && prev.facts.portal != false {
            events.append(LogEvent("PORTAL", "captive detected"))
            if settings.alertOnPortal {
                alerts.append(Alert(key: "portal", title: "Captive Portal", body: "Network may intercept traffic or need sign-in."))
            }
        }
        return (events, alerts)
    }
}
