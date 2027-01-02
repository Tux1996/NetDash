import SwiftUI
import NetDashCore

/// Ports of renderMediumDeck, renderMediumCount, renderSmall and renderLarge.
struct Renderer {
    let pen: Pen
    let c: DashContent
    var t: Theme { pen.t }

    var r: Reading? { c.reading }
    var f: Facts { c.reading?.facts ?? Facts() }
    private var stats: LatencyStats { LatencyStats(c.reading?.history ?? []) }
    var vpnOn: Bool { c.reading?.vpnOn ?? false }
    private var history: [Int] { c.reading?.history ?? [] }
    var live: Color {
        if c.offline { return t.bad }
        return switch c.level { case .risk: t.bad; case .warn: t.warn; case .safe: t.accent }
    }
    private var location: String {
        let s = [f.city, f.country].filter { !$0.isEmpty }.joined(separator: ", ")
        return s.isEmpty ? "?" : s
    }
    private var netName: String {
        switch r?.network.kind {
        case .wifi: r?.ssid.isEmpty == false ? r!.ssid : "WIFI"
        case .cell: "CELL"
        default: ""
        }
    }
    /// The buttons show the state of what they toggle: solid when on, white when off.
    var tailscaleOn: Bool { c.tailscaleOn }
    var hotspotOn: Bool { c.hotspotOn }
    var isCell: Bool { r?.network.kind == .cell }
    var hasNet: Bool { !netName.isEmpty }
    private var tls: String { f.tls.replacingOccurrences(of: "TLSv", with: "T") }
    private var latencySlow: Bool { (f.latency ?? .max) > c.latencyWarnMs }
    /// The local address leads when there is one; on cellular the public address does.
    private var localIP: String? { r?.network.lan.isEmpty == false ? r?.network.lan : nil }
    private var mainIP: String { localIP ?? Format.shortIP(f.ip) }
    private var publicLine: String {
        guard localIP != nil else { return "NET " + (isCell ? "CELLULAR" : hasNet ? netName : "UNKNOWN") }
        return "PUB " + Format.shortIP(f.ip)
    }
    private var v6Warn: Bool { f.v6 != nil && vpnOn }
    private var dnsFailed: Bool { c.checks.contains { $0.id == BuiltInCheck.dns.id && $0.state == .fail } }
    private var dnsLine: String { "DNS \(Format.shortIP(f.dnsIp)) \(r?.dnsTag ?? "?")" }

    private func checkDots(_ x: Double, _ y: Double, maxW: Double) {
        var cx = x
        for check in c.checks.prefix(6) {
            let color = check.state == .ok ? t.accent : check.state == .warn ? t.warn : t.bad
            // Stop before a label would be cut off.
            if cx + 11.4 + DotFont.width(check.label, step: 2.05) > x + maxW { break }
            pen.dot(cx, y + 3.5, 6.4, color)
            cx += 11.4
            cx += pen.text(check.label, cx, y, 2.05, 0.78, check.state == .ok ? t.dim : color) + 14
        }
    }

    private func offlinePanel(_ x: Double, _ y: Double) {
        pen.text(r == nil ? "NO DATA" : "OFFLINE", x, y, 6.2, 0.78, t.bad)
        pen.text(r == nil ? "OPEN THE APP" : "NO ROUTE TO HOST", x, y + 72, 3.2, 0.72, t.dim)
    }

    func shieldButton(_ x: Double, _ y: Double, _ r: Double, _ s: Double) {
        pen.shield(x, y, s, toggleBack(x, y, r, on: tailscaleOn), filled: tailscaleOn)
    }

    func signalButton(_ x: Double, _ y: Double, _ r: Double, _ s: Double) {
        pen.signal(x, y, s, toggleBack(x, y, r, on: hotspotOn), cellular: isCell)
    }

    /// Draws the circle and returns the colour for the icon on it.
    private func toggleBack(_ x: Double, _ y: Double, _ r: Double, on: Bool) -> Color {
        pen.button(x, y, r, fill: on ? t.accent : t.btnBg, edge: on ? t.accent : .white, width: 2)
        return on ? t.pillFg : .white
    }

    func deck() {
        let sx = 20.0, sy = 16.0, sw = 640.0, sh = 224.0
        pen.screen(sx, sy, sw, sh, 18)

        if c.offline {
            offlinePanel(sx + 26, sy + 52)
        } else if let r {
            pen.dot(sx + 18, sy + 19, 8, live)
            let head = [String(f.isp.isEmpty ? "UNKNOWN" : f.isp.prefix(18)), f.colo, tls].filter { !$0.isEmpty }.joined(separator: " ")
            pen.text(head, sx + 32, sy + 15, 2.35, 0.76, t.dim, maxWidth: 380)
            let latW = pen.text(f.latency.map { "\($0)MS" } ?? "ERR", sx + sw - 18, sy + 15, 2.6, 0.8,
                                latencySlow ? t.bad : live, align: .right)
            pen.text(Format.time(r.checkedAt, twelveHour: c.twelveHour) + (r.cached ? " CACHE" : ""), sx + sw - 30 - latW, sy + 16, 2.2, 0.72,
                     t.dim, align: .right)
            for x in stride(from: sx + 18, to: sx + sw - 18, by: 6) { pen.dot(x, sy + 37, 1.8, t.unlit) }

            let mid = sx + 356
            pen.vertDots(mid, sy + 46, sy + 166)
            pen.text(mainIP, sx + 18, sy + 48, 3.8, 0.8, t.fg, maxWidth: 325)
            pen.text(localIP != nil ? "LOCAL IP" : "PUBLIC IP \(Format.age(Date().timeIntervalSince(r.ipSince))) \(r.ipChanges)CHG", sx + 18, sy + 82, 2.0, 0.74, t.dim, maxWidth: 325)
            pen.text("LOC " + String(location.prefix(20)), sx + 18, sy + 104, 2.25, 0.75, t.fg, maxWidth: 325)
            pen.text(dnsLine, sx + 18, sy + 126, 2.25, 0.75, dnsFailed ? t.bad : t.dim, maxWidth: 325)
            pen.text(publicLine, sx + 18, sy + 148, 2.25, 0.75, t.dim, maxWidth: 325)

            let rx = mid + 16
            let rw = sx + sw - 18 - rx
            let active = vpnOn ? max(0.35, c.health) : max(0.2, c.health * 0.75)
            pen.waveform(rx, sy + 48, rw, 44, history, activeRatio: active, groups: 16, rows: 5, color: live)
            let st = stats
            pen.text(st.avg > 0 ? "AVG \(st.avg) J\(st.jitter) L\(st.loss)%" : "NO SAMPLES", rx, sy + 104, 2.15, 0.76, t.fg, maxWidth: rw)
            pen.text(f.v6 == nil ? "V6 OFF" : f.v6 == f.ip ? "V6=PUB" : "V6 ON", rx, sy + 126, 2.15, 0.75,
                     v6Warn ? t.warn : t.dim, maxWidth: 110)
            if !f.asn.isEmpty { pen.text(f.asn, sx + sw - 18, sy + 126, 2.15, 0.75, t.dim, align: .right) }
            pen.text(c.speed.map { "SPD \($0.mbps)M \(Format.age(Date().timeIntervalSince($0.ts)))" } ?? "SPD --",
                     rx, sy + 148, 2.15, 0.75, c.speed == nil ? t.dim : t.accent, maxWidth: rw)

            pen.dottedBar(sx + 18, sy + 178, sw - 36, ratio: c.health, color: live)
            checkDots(sx + 18, sy + 196, maxW: sw - 36)
        }

        let by = 250.0, bh = 56.0, br = 28.0
        let left = 20 + br, right = 680 - 20 - br
        shieldButton(left, by + br, br, 24)
        signalButton(right, by + br, br, 24)

        let px = left + br + 14
        let pw = right - br - 14 - px
        pen.rounded(px, by, pw, bh, br, live)
        let parts = c.offline ? ["OFFLINE"] : [vpnOn ? "VPN ON" : "DIRECT", c.level.rawValue, String(netName.prefix(8))]
        pen.text(parts.filter { !$0.isEmpty }.joined(separator: " - "), px + pw / 2, by + 18, 2.85, 0.84, t.pillFg,
                 align: .center, maxWidth: pw - 28)
    }

    func count() {
        let sx = 20.0, sy = 16.0, sw = 640.0, sh = 288.0
        pen.screen(sx, sy, sw, sh, 22)
        pen.dot(sx + 20, sy + 20, 12, live)
        let label = c.offline ? "OFFLINE" : ["PING MS", f.colo, tls].filter { !$0.isEmpty }.joined(separator: " ")
        pen.text(label, sx + 40, sy + 18, 2.6, 0.74, t.dim, maxWidth: 290)
        pen.text(c.offline ? "ERR" : f.latency.map(String.init) ?? "--", sx + 20, sy + 54, 12.2, 0.8, t.fg, maxWidth: 310)
        pen.waveform(sx + 20, sy + 162, 300, 38, history, activeRatio: c.health > 0 ? c.health : 0.4, groups: 16, rows: 5, color: live)
        let st = stats
        let speed = c.speed.map { " \($0.mbps)M" } ?? ""
        pen.text(st.avg > 0 ? "AVG \(st.avg) J\(st.jitter) L\(st.loss)%\(speed)" : "NO SAMPLES", sx + 20, sy + 212, 2.15, 0.76, t.dim, maxWidth: 310)
        checkDots(sx + 20, sy + 244, maxW: 315)
        pen.vertDots(sx + 344, sy + 20, sy + sh - 20)

        let rx = sx + 362
        let rw = sx + sw - 20 - rx
        if !c.offline, let r {
            pen.text("\(vpnOn ? "VPN ON" : "DIRECT") - \(c.level.rawValue)", rx, sy + 18, 2.75, 0.8, live, maxWidth: rw)
            pen.text(mainIP, rx, sy + 48, 2.9, 0.8, t.fg, maxWidth: rw)
            pen.text(String(f.isp.isEmpty ? "?" : f.isp.prefix(18)), rx, sy + 76, 2.2, 0.74, t.dim, maxWidth: rw)
            pen.text("LOC " + String(location.prefix(15)), rx, sy + 99, 2.2, 0.74, t.dim, maxWidth: rw)
            pen.text(dnsLine, rx, sy + 122, 2.15, 0.74, dnsFailed ? t.bad : t.dim, maxWidth: rw)
            pen.text(publicLine, rx, sy + 145, 2.15, 0.74, t.dim, maxWidth: rw)
            pen.text("\(Format.time(r.checkedAt, twelveHour: c.twelveHour))  \(f.v6 == nil ? "NO V6" : "V6")  \(r.ipChanges)CHG", rx, sy + 168, 2.0, 0.72,
                     v6Warn ? t.warn : t.dim, maxWidth: rw)
        }

        let by = sy + sh - 46, br = 27.0
        shieldButton(rx + 28, by, br, 22)
        pen.button(rx + 102, by, br, fill: live)
        pen.pauseBars(rx + 102, by, 20, t.pillFg)
        signalButton(rx + 176, by, br, 22)
    }

    func small() {
        let w = 320.0
        pen.screen(20, 20, 280, 280, 22)
        pen.dot(42, 42, 12, live)
        pen.text(c.offline ? "OFF" : vpnOn ? "VPN" : "NET", 62, 38, 3.0, 0.72, t.dim)
        pen.text(c.offline ? "ERR" : c.level.rawValue, w - 42, 38, 3.0, 0.76, live, align: .right)
        pen.text(c.offline ? "ERR" : f.latency.map(String.init) ?? "--", w / 2, 88, 12, 0.78, t.fg, align: .center, maxWidth: 230)
        pen.text(c.offline ? "NO ROUTE" : "MS PING", w / 2, 184, 2.6, 0.7, t.dim, align: .center)
        pen.waveform(42, 220, w - 84, 34, history, activeRatio: c.health > 0 ? c.health : 0.4, groups: 12, rows: 4, color: live)
        pen.dottedBar(42, 268, w - 84, ratio: c.health > 0 ? c.health : 0.1, color: live)
    }
}
