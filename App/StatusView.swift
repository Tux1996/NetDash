import SwiftUI
import NetDashCore
import NetDashUI

struct StatusView: View {
    @Environment(AppModel.self) private var model
    @State private var message: String?

    var body: some View {
        let content = DashContent(reading: model.reading, settings: model.settings, speed: model.speed,
                                  server: model.server, weather: model.weather)
        NavigationStack {
            List {
                Section {
                    preview(content, .medium)
                } footer: {
                    Text(footer)
                }

                Section("\(LocalDefaults.serverName) and today") {
                    preview(content, .medium, .server)
                    preview(content, .medium, .local)
                }

                if let r = model.reading {
                    Section("Checks") {
                        ForEach(r.checks) { check in
                            LabeledContent {
                                Text(check.message).foregroundStyle(check.state == .ok ? .secondary : check.state == .warn ? Color.orange : .red)
                            } label: {
                                Text(title(check))
                            }
                        }
                    }
                    Section("Network") {
                        row("Public IP", r.facts.ip)
                        row("Provider", r.facts.org)
                        row("Estimated location", [r.facts.city, r.facts.region, r.facts.country].filter { !$0.isEmpty }.joined(separator: ", "))
                        row("DNS resolver", r.facts.dnsIp.map { "\($0) \(r.dnsTag)" })
                        row("VPN estimate", r.vpnOn ? "ON (\(r.vpnWhy))" : "DIRECT")
                        row("Tailscale", r.network.tailscale ? "Connected" : "Not detected")
                        row("Wi-Fi name", model.shortcut.map { $0.isStale ? "\($0.ssid) (stale)" : $0.ssid } ?? "Needs a Shortcut")
                    }
                }

                Section {
                    Button(model.testingSpeed ? "Testing…" : "Run speed test (about 7 MB)") {
                        Task { message = await model.runSpeedTest().map { "\($0) Mbps download" } ?? "Speed test failed or timed out." }
                    }
                    .disabled(model.testingSpeed)
                    Button("Set home baseline") { Task { await model.setBaseline(); message = "Home baseline saved." } }
                        .disabled(model.reading == nil || model.reading?.cached == true)
                    Button("Copy diagnostic report") {
                        UIPasteboard.general.string = model.report()
                        message = "Report copied."
                    }
                    .disabled(model.reading == nil)
                } footer: {
                    Text("Set the baseline at home with your VPN off. " + (model.baseline.map {
                        "Saved: \($0.asn) \($0.country) \($0.ssid)."
                    } ?? "None saved yet."))
                }

                Section("Other sizes") {
                    preview(content, .small).frame(maxWidth: 170)
                    preview(content, .large)
                }
            }
            .navigationTitle("NetDash")
            .refreshable { await model.refresh() }
            .toolbar {
                if model.busy {
                    ProgressView()
                } else {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                }
            }
            .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {}
        }
    }

    private var footer: String {
        guard let r = model.reading else { return "Measuring…" }
        let st = LatencyStats(r.history)
        return "Checked \(Format.time(r.checkedAt, twelveHour: model.settings.usesTwelveHour)). "
            + "Loss \(st.loss)% is inferred: the share of failed checks in saved history (\(r.history.count) so far). It does not measure packet loss."
    }

    private func preview(_ content: DashContent, _ size: DashSize, _ panel: DashPanel = .network) -> some View {
        TimelineView(.everyMinute) { timeline in
            var c = content
            c.now = timeline.date
            return DashView(content: c, size: size, panel: panel)
        }
            .aspectRatio(size.aspect, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
    }

    private func title(_ check: CheckResult) -> String {
        if let server = model.settings.servers.first(where: { $0.id == check.id }) { return "\(check.label) · \(server.title)" }
        return "\(check.label) · \(BuiltInCheck(rawValue: check.id)?.summary ?? "")"
    }

    private func row(_ name: String, _ value: String?) -> some View {
        LabeledContent(name, value: value?.isEmpty == false ? value! : "?").textSelection(.enabled)
    }
}
