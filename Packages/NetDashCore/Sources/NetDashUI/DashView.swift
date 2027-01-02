import SwiftUI
import NetDashCore

/// What a medium widget is about. The large network widget combines the server and local panels.
public enum DashPanel: Sendable { case network, server, local }

public enum DashSize: Sendable {
    case small, medium, large
    var design: CGSize {
        switch self {
        case .small: CGSize(width: 320, height: 320)
        case .medium: CGSize(width: 680, height: 320)
        case .large: CGSize(width: 680, height: 700)
        }
    }
    public var aspect: Double { design.width / design.height }

    static let clockStep = 10.5

    /// Top-left of the large clock in design coordinates, where the widget has one.
    func clockOrigin(_ panel: DashPanel) -> CGPoint? {
        switch self {
        case .small: nil
        case .medium: panel == .local ? CGPoint(x: 42, y: 60) : nil
        case .large: CGPoint(x: 42, y: 358)
        }
    }

    /// Centres and radius of the shield and signal circles, in design coordinates. Small has none.
    func controls(_ layout: MediumLayout) -> (shield: CGPoint, signal: CGPoint, radius: Double)? {
        switch self {
        case .small: nil
        case .large: (CGPoint(x: 59, y: 643), CGPoint(x: 621, y: 643), 35)
        case .medium where layout == .count: (CGPoint(x: 410, y: 258), CGPoint(x: 558, y: 258), 27)
        case .medium: (CGPoint(x: 48, y: 278), CGPoint(x: 632, y: 278), 28)
        }
    }
}

public struct DashContent: Sendable {
    public var reading: Reading?
    public var checks: [CheckResult]
    public var theme: ThemeName
    public var accentHex: String?
    public var twelveHour = false
    public var layout: MediumLayout
    public var speed: SpeedResult?
    public var latencyWarnMs: Int
    public var server: ServerSnapshot?
    public var weather: Weather?
    /// The time the clock shows; a widget timeline sets one per minute.
    public var now = Date()
    public var tailscaleOn = DeviceProbe.switches().tailscale
    public var hotspotOn = Store.shared.hotspotOn

    public init(reading: Reading?, settings: AppSettings, speed: SpeedResult?,
                only: Set<String>? = nil, layout: MediumLayout? = nil, theme: ThemeName? = nil,
                server: ServerSnapshot? = nil, weather: Weather? = nil) {
        self.server = server
        self.weather = weather
        self.reading = reading
        let active = Set(settings.activeCheckIDs)
        self.checks = reading?.visibleChecks(only: only.map { $0.intersection(active) } ?? active) ?? []
        self.theme = theme ?? settings.theme
        self.accentHex = settings.accentHex
        self.twelveHour = settings.usesTwelveHour
        self.layout = layout ?? settings.layout
        self.speed = speed
        self.latencyWarnMs = settings.latencyWarnMs
    }

    var offline: Bool { reading?.offline ?? true }
    var level: SecurityLevel { Reading.level(of: checks) }
    var health: Double { Reading.healthRatio(of: checks) }

    public var accessibilitySummary: String {
        guard let r = reading, !r.offline else { return "NetDash. Offline." }
        let problems = checks.filter { $0.state != .ok }.map { "\($0.label) \($0.message)" }
        return "NetDash. \(level.rawValue). \(r.vpnOn ? "VPN on" : "Direct"). "
            + (r.facts.latency.map { "\($0) milliseconds. " } ?? "")
            + (problems.isEmpty ? "All checks pass." : problems.joined(separator: ", "))
    }
}

public struct DashView: View {
    let content: DashContent
    let size: DashSize
    let interactive: Bool
    let panel: DashPanel

    public init(content: DashContent, size: DashSize, panel: DashPanel = .network, interactive: Bool = false) {
        self.content = content; self.size = size; self.panel = panel; self.interactive = interactive
    }

    public var body: some View {
        let theme = Theme.named(content.theme, accent: content.accentHex)
        Canvas { ctx, area in
            ctx.fill(Path(CGRect(origin: .zero, size: area)), with: .color(theme.chassis))
            let design = size.design
            let scale = min(area.width / design.width, area.height / design.height)
            var inner = ctx
            inner.translateBy(x: (area.width - design.width * scale) / 2, y: (area.height - design.height * scale) / 2)
            inner.scaleBy(x: scale, y: scale)

            // The mesh covers the whole widget, including any margin left by scaling.
            let pitch = 7.5, r = 1.1
            let pad = (x: (area.width / scale - design.width) / 2, y: (area.height / scale - design.height) / 2)
            var mesh = Path()
            for y in stride(from: pitch / 2 - (pad.y / pitch).rounded(.up) * pitch, to: design.height + pad.y, by: pitch) {
                for x in stride(from: pitch / 2 - (pad.x / pitch).rounded(.up) * pitch, to: design.width + pad.x, by: pitch) {
                    mesh.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
                }
            }
            inner.fill(mesh, with: .color(theme.meshDot))

            let renderer = Renderer(pen: Pen(ctx: inner, t: theme), c: content)
            switch size {
            case .small: renderer.small()
            case .large: renderer.combined()
            case .medium:
                switch panel {
                case .server: renderer.serverMedium()
                case .local: renderer.localMedium()
                case .network: content.layout == .count ? renderer.count() : renderer.deck()
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(panel == .network && size != .large ? content.accessibilitySummary : content.panelSummary(panel, size))
        .overlay {
            if let clock = size.clockOrigin(panel) {
                GeometryReader { geo in
                    let design = size.design
                    let scale = min(geo.size.width / design.width, geo.size.height / design.height)
                    ClockDigits(time: Format.hhmm(content.now, twelveHour: content.twelveHour),
                                theme: theme, step: DashSize.clockStep * scale)
                        .offset(x: (geo.size.width - design.width * scale) / 2 + clock.x * scale,
                                y: (geo.size.height - design.height * scale) / 2 + clock.y * scale)
                }
                .accessibilityHidden(true)
            }
        }
        .overlay {
            if interactive, size == .medium, panel == .local {
                Link(destination: DashAction.speed.url) { Color.clear.contentShape(Rectangle()) }
                    .accessibilityLabel(DashAction.speed.title)
            }
            if interactive, panel == .network, let c = size.controls(content.layout) {
                GeometryReader { geo in
                    let design = size.design
                    let scale = min(geo.size.width / design.width, geo.size.height / design.height)
                    let origin = CGPoint(x: (geo.size.width - design.width * scale) / 2,
                                         y: (geo.size.height - design.height * scale) / 2)
                    ForEach([(DashAction.tailscale, c.shield), (DashAction.hotspot, c.signal)], id: \.0) { action, p in
                        Link(destination: action.url) { Color.clear.contentShape(Rectangle()) }
                            // Larger than the drawn circle so it is easy to hit.
                            .frame(width: c.radius * 3 * scale, height: c.radius * 3 * scale)
                            .position(x: origin.x + p.x * scale, y: origin.y + p.y * scale)
                            .accessibilityLabel(action.title)
                    }
                }
            }
        }
    }
}
