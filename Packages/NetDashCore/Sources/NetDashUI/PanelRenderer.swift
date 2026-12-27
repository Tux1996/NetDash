import SwiftUI
import NetDashCore

extension DashContent {
    func panelSummary(_ panel: DashPanel, _ size: DashSize) -> String {
        var parts: [String] = []
        if panel == .server || size == .large {
            if let s = server?.stats {
                parts.append("Server \(s.host). " + (server?.status == .ok ? "Online. " : "Showing old data. ")
                             + (s.docker.map { "Docker \($0.summary). " } ?? "")
                             + (s.tempC.map { "Temperature \(Int($0)) Celsius. " } ?? "")
                             + s.disks.filter { !$0.mount.hasPrefix("/boot") }.map { "Drive \($0.mount) \(Int($0.ratio * 100)) percent used." }.joined(separator: " "))
            } else {
                parts.append("No server data.")
            }
        }
        if panel == .local || size == .large, let w = weather {
            parts.append("\(w.place): \(Int(w.temp.rounded())) degrees, \(w.condition). High \(Int(w.high.rounded())), low \(Int(w.low.rounded())).")
        }
        return parts.joined(separator: " ")
    }
}

extension Renderer {
    private static func bytes(_ v: Double) -> String {
        if v >= 1e12 { return String(format: "%.1fT", v / 1e12) }
        return "\(Int((v / 1e9).rounded()))G"
    }

    private static func uptime(_ seconds: Int) -> String {
        let d = seconds / 86400, h = seconds / 3600 % 24, m = seconds / 60 % 60
        return d > 0 ? "\(d)D \(h)H" : h > 0 ? "\(h)H \(m)M" : "\(m)M"
    }

    private func level(_ ratio: Double, warn: Double = 0.75, bad: Double = 0.9) -> Color {
        ratio >= bad ? t.bad : ratio >= warn ? t.warn : t.accent
    }

    private func meter(_ name: String, _ value: String, _ ratio: Double, _ color: Color, x: Double, y: Double, w: Double) {
        pen.text(name, x, y, 2.4, 0.76, t.dim)
        pen.text(value, x + w, y, 2.4, 0.78, t.fg, align: .right, maxWidth: w - 70)
        pen.dottedBar(x, y + 24, w, ratio: ratio, color: color)
    }

    /// Header, identity on the left, meters on the right, drives along the bottom. About 240 units tall from `y`.
    private func server(at y: Double) {
        let snap = c.server
        let s = snap?.stats
        let ok = snap?.status == .ok
        let state: String = switch snap?.status {
        case .ok: "ONLINE"
        case .away: "AWAY"
        case .noAgent: "NO STATS"
        case .unset: "NOT SET UP"
        case nil: "NO DATA"
        }
        pen.dot(42, y + 20, 10, ok ? t.accent : t.warn)
        pen.text((s?.host ?? LocalDefaults.serverName).uppercased(), 62, y + 16, 2.8, 0.78, t.fg, maxWidth: 360)
        pen.text(state, 638, y + 16, 2.8, 0.78, ok ? t.accent : t.warn, align: .right)

        guard let s else {
            pen.text("NO SERVER STATS YET", 42, y + 80, 3.0, 0.76, t.fg, maxWidth: 596)
            pen.text(snap?.status == .away ? "TURN ON TAILSCALE" : snap?.status == .unset ? "ADD THE STATS ADDRESS IN SETTINGS" : "INSTALL THE AGENT ON THE SERVER", 42, y + 124, 2.4, 0.74, t.dim, maxWidth: 596)
            return
        }
        pen.text(s.lan.isEmpty ? s.tailscale : s.lan, 42, y + 48, 3.4, 0.8, t.fg, maxWidth: 300)
        pen.text("TS " + s.tailscale, 42, y + 78, 2.2, 0.74, t.dim, maxWidth: 300)
        let ping = r?.checks.first { $0.ms != nil && $0.id == LocalDefaults.serverID }?.ms.map { "  \($0)MS" } ?? ""
        let age = snap?.received.map { "SEEN \(Format.age(c.now.timeIntervalSince($0))) AGO" } ?? ""
        pen.text(ok ? "UP " + (s.uptime.map(Self.uptime) ?? "?") + ping : age, 42, y + 101, 2.4, 0.76, ok ? t.fg : t.warn, maxWidth: 300)
        if let vpn = s.vpn {
            pen.text("MULLVAD " + vpn.uppercased(), 42, y + 124, 2.4, 0.76, vpn == "on" ? t.accent : t.warn, maxWidth: 300)
        }
        if let d = s.docker {
            let color = !d.unhealthy.isEmpty ? t.bad : d.stopped.isEmpty ? t.accent : t.warn
            pen.text("DOCKER " + d.summary.uppercased(), 42, y + 147, 2.1, 0.76, color, maxWidth: 300)
        }

        pen.vertDots(356, y + 46, y + 154)
        let x = 374.0, w = 264.0
        let temp = s.tempC
        let tempText = temp.map { c.weather?.fahrenheit ?? (Locale.current.measurementSystem == .us) ? "\(Int(($0 * 9 / 5 + 32).rounded()))°F" : "\(Int($0.rounded()))°C" } ?? "?"
        meter("TEMP", tempText, (temp ?? 0) / 100, level((temp ?? 0) / 100, warn: 0.7, bad: 0.85), x: x, y: y + 46, w: w)
        meter("CPU", s.cpu.map { "\($0)%" } ?? "?", Double(s.cpu ?? 0) / 100, level(Double(s.cpu ?? 0) / 100), x: x, y: y + 86, w: w)
        meter("MEM", "\(Int((s.memory.ratio * 100).rounded()))%", s.memory.ratio, level(s.memory.ratio), x: x, y: y + 126, w: w)

        // One column per drive; the boot partition is not a drive of its own.
        let disks = Array(s.disks.filter { !$0.mount.hasPrefix("/boot") }.prefix(4))
        guard !disks.isEmpty else { return }
        for dotX in stride(from: 42.0, to: 638, by: 6) { pen.dot(dotX, y + 170, 1.8, t.unlit) }
        let gap = 18.0
        let column = (596 - gap * Double(disks.count - 1)) / Double(disks.count)
        for (i, disk) in disks.enumerated() {
            let left = 42 + Double(i) * (column + gap)
            let name = disk.mount == "/" ? "SYSTEM" : (disk.mount as NSString).lastPathComponent.uppercased()
            pen.text(name, left, y + 184, 2.2, 0.74, t.dim, maxWidth: column)
            pen.text("\(Self.bytes(disk.used))/\(Self.bytes(disk.total))", left, y + 208, 2.6, 0.78, t.fg, maxWidth: column)
            pen.dottedBar(left, y + 236, column, ratio: disk.ratio, color: level(disk.ratio))
        }
    }

    /// Clock and date on the left, weather on the right, speed along the bottom. 260 units tall from `y`.
    private func local(at y: Double) {
        let date = c.now.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "en_US")))
        let clockWidth = pen.text(Format.hhmm(c.now, twelveHour: c.twelveHour), 42, y + 24, 10.5, 0.8, t.fg, maxWidth: 320)
        if c.twelveHour { pen.text(Format.meridiem(c.now), 42 + clockWidth + 10, y + 76, 3.0, 0.78, t.dim) }
        pen.text(date.replacingOccurrences(of: ",", with: "").uppercased(), 42, y + 118, 3.2, 0.76, t.accent, maxWidth: 320)
        let place = c.weather?.place ?? f.city
        pen.text(place.isEmpty ? "?" : place.uppercased(), 42, y + 158, 2.8, 0.76, t.dim, maxWidth: 320)

        pen.vertDots(380, y + 24, y + 180)
        if let w = c.weather {
            pen.text("\(Int(w.temp.rounded()))°", 638, y + 24, 8.6, 0.8, t.fg, align: .right, maxWidth: 240)
            pen.text(w.condition, 638, y + 100, 2.6, 0.76, t.dim, align: .right, maxWidth: 240)
            pen.text("H \(Int(w.high.rounded()))°  L \(Int(w.low.rounded()))°", 638, y + 134, 3.0, 0.78, t.accent, align: .right, maxWidth: 240)
            if c.now.timeIntervalSince(w.ts) > 3 * 3600 {
                pen.text("\(Format.age(c.now.timeIntervalSince(w.ts))) OLD", 638, y + 166, 2.0, 0.72, t.warn, align: .right)
            }
        } else {
            pen.text("NO WEATHER", 638, y + 70, 3.0, 0.76, t.dim, align: .right)
        }

        for x in stride(from: 42.0, to: 638, by: 6) { pen.dot(x, y + 196, 1.8, t.unlit) }
        if let s = c.speed {
            pen.text("DOWN \(s.mbps)M", 42, y + 214, 3.0, 0.78, t.fg, maxWidth: 230)
            pen.text("UP " + (s.upMbps.map { "\($0)M" } ?? "--"), 290, y + 214, 3.0, 0.78, t.fg, maxWidth: 210)
            pen.text("\(Format.age(c.now.timeIntervalSince(s.ts))) AGO", 638, y + 218, 2.2, 0.72, t.dim, align: .right)
        } else {
            pen.text("SPEED  TAP TO TEST", 42, y + 214, 3.0, 0.76, t.dim, maxWidth: 596)
        }
    }

    func serverMedium() {
        pen.screen(20, 20, 640, 280, 22)
        server(at: 38)
    }

    func localMedium() {
        pen.screen(20, 20, 640, 280, 22)
        local(at: 36)
    }

    func combined() {
        pen.screen(24, 24, 632, 294, 22)
        server(at: 42)
        pen.screen(24, 334, 632, 256, 22)
        local(at: 334)

        let by = 608.0, bh = 70.0, br = 35.0
        pen.button(24 + br, by + br, br, fill: t.btnBg, edge: tailscaleOn ? t.accent : t.btnEdge, width: tailscaleOn ? 2.6 : 1.8)
        pen.shield(24 + br, by + br, 28, tailscaleOn ? t.accent : t.btnFg, filled: tailscaleOn)
        pen.button(680 - 24 - br, by + br, br, fill: t.btnBg, edge: t.btnEdge, width: 1.8)
        pen.signal(680 - 24 - br, by + br, 28, hasNet ? t.btnFg : t.dim, cellular: isCell)
        let px = 24 + bh + 18
        let pw = 680 - px * 2
        pen.rounded(px, by, pw, bh, br, live)
        pen.text(c.offline ? "OFFLINE" : "\(vpnOn ? "VPN ON" : "DIRECT") - \(c.level.rawValue)", px + pw / 2, by + 23, 3.4, 0.82,
                 t.pillFg, align: .center)
    }
}
