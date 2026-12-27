import AppIntents
import WidgetKit
import NetDashCore

/// Replaces the script's Shortcut parameter.
struct UpdateNetworkInfoIntent: AppIntent {
    static var title: LocalizedStringResource = "Update network info"
    static var description = IntentDescription("Tell NetDash the Wi-Fi name, and optionally that a VPN is connected.")

    @Parameter(title: "Wi-Fi name", default: "") var ssid: String
    @Parameter(title: "VPN connected", default: false) var vpn: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Update NetDash with Wi-Fi \(\.$ssid)") { \.$vpn }
    }

    func perform() async throws -> some IntentResult {
        Engine().record(ShortcutInfo(ssid: ssid, vpn: vpn))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
