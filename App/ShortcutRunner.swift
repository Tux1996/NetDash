import SwiftUI
import WidgetKit
import NetDashCore
import NetDashUI

/// netdash://tailscale runs the user's shortcut; Shortcuts then calls back with netdash://done, cancelled or failed.
struct ShortcutRunner: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var missing: DashAction?
    @State private var reason: String?

    func body(content: Content) -> some View {
        content
            .onOpenURL(perform: handle)
            .alert("Shortcut did not run", isPresented: Binding(get: { missing != nil }, set: { if !$0 { missing = nil } })) {
                Button("Open Shortcuts") { openURL(URL(string: "shortcuts://")!) }
                Button("OK", role: .cancel) {}
            } message: {
                Text([reason.map { "Shortcuts said: \($0)" },
                      "Check that “\(missing?.shortcutName ?? "")” exists and runs from the Shortcuts app."]
                    .compactMap { $0 }.joined(separator: "\n\n"))
            }
    }

    private func handle(_ url: URL) {
        guard url.scheme == "netdash", let host = url.host else { return }
        if host == DashAction.speed.rawValue {
            Task { await model.runSpeedTest() }
        } else if let action = DashAction(rawValue: host) {
            run(action)
        } else if host == "failed" {
            reason = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "errorMessage" }?.value
            missing = DashAction(rawValue: url.pathComponents.dropFirst().first ?? "")
        } else if host == "done" {
            let path = url.pathComponents.dropFirst()
            if path.first == DashAction.hotspot.rawValue {
                Store.shared.saveHotspot(path.last == "on")
                WidgetCenter.shared.reloadAllTimelines()
            }
            // Give the connection a moment to change before measuring.
            Task { try? await Task.sleep(for: .seconds(2)); await model.refresh() }
        }
    }

    private func run(_ action: DashAction) {
        // Toggling flips whatever the button shows now.
        let next = action == .hotspot && !Store.shared.hotspotOn ? "on" : "off"
        var c = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")!
        c.queryItems = [
            URLQueryItem(name: "name", value: action.shortcutName),
            URLQueryItem(name: "x-success", value: "netdash://done/\(action.rawValue)/\(next)"),
            URLQueryItem(name: "x-cancel", value: "netdash://cancelled"),
            URLQueryItem(name: "x-error", value: "netdash://failed/\(action.rawValue)"),
        ]
        openURL(c.url!)
    }
}
