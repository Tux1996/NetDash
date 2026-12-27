import SwiftUI
import NetDashUI

/// netdash://tailscale runs the user's shortcut; Shortcuts then calls back with netdash://done or netdash://failed.
struct ShortcutRunner: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var missing: DashAction?

    func body(content: Content) -> some View {
        content
            .onOpenURL(perform: handle)
            .alert("Shortcut did not run", isPresented: Binding(get: { missing != nil }, set: { if !$0 { missing = nil } })) {
                Button("Open Shortcuts") { openURL(URL(string: "shortcuts://")!) }
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check that you have a shortcut named “\(missing?.shortcutName ?? "")”. Settings in NetDash explains how to make it.")
            }
    }

    private func handle(_ url: URL) {
        guard url.scheme == "netdash", let host = url.host else { return }
        if host == DashAction.speed.rawValue {
            Task { await model.runSpeedTest() }
        } else if let action = DashAction(rawValue: host) {
            run(action)
        } else if host == "failed" {
            missing = DashAction(rawValue: url.pathComponents.dropFirst().first ?? "")
        } else if host == "done" {
            // Give the connection a moment to change before measuring.
            Task { try? await Task.sleep(for: .seconds(2)); await model.refresh() }
        }
    }

    private func run(_ action: DashAction) {
        var c = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")!
        c.queryItems = [
            URLQueryItem(name: "name", value: action.shortcutName),
            URLQueryItem(name: "x-success", value: "netdash://done"),
            URLQueryItem(name: "x-cancel", value: "netdash://done"),
            URLQueryItem(name: "x-error", value: "netdash://failed/\(action.rawValue)"),
        ]
        openURL(c.url!)
    }
}
