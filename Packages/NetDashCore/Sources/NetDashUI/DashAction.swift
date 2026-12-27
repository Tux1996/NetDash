import Foundation

/// Controls on the widget that run a shortcut the user made, through the app.
public enum DashAction: String, CaseIterable, Sendable {
    case tailscale, hotspot, speed

    public var shortcutName: String { self == .tailscale ? "NetDash Tailscale" : "NetDash Hotspot" }
    public var title: String {
        switch self {
        case .tailscale: "Toggle Tailscale"
        case .hotspot: "Toggle Personal Hotspot"
        case .speed: "Run speed test"
        }
    }
    public var url: URL { URL(string: "netdash://\(rawValue)")! }
}
