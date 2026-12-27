import SwiftUI
import UserNotifications
import NetDashCore
import NetDashUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var draft = AppSettings()
    /// The draft is loaded once; reloading on every reappearance would drop edits made in ServerEditor.
    @State private var loaded = false
    @State private var notifications: UNAuthorizationStatus = .notDetermined
    @State private var confirmReset = false

    private var accent: Binding<Color> {
        Binding(
            get: { Theme.named(draft.theme, accent: draft.accentHex).accent },
            set: { color in
                let c = color.resolve(in: EnvironmentValues())
                let byte = { (v: Float) in Int((min(1, max(0, v)) * 255).rounded()) }
                draft.accentHex = String(format: "%02X%02X%02X", byte(c.red), byte(c.green), byte(c.blue))
            })
    }

    private var problem: String? {
        for s in draft.servers {
            if s.label.isEmpty || s.title.isEmpty { return "Every server needs a name and a short label." }
            if s.urls.allSatisfy({ $0.isEmpty }) { return "\(s.title) needs an address." }
            if let p = s.urls.filter({ !$0.isEmpty }).compactMap(ServerCheckConfig.problem).first { return "\(s.title): \(p)" }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($draft.servers) { $server in
                        NavigationLink {
                            ServerEditor(server: $server)
                        } label: {
                            LabeledContent("\(server.label) · \(server.title)", value: server.enabled ? "On" : "Off")
                        }
                    }
                    .onDelete { draft.servers.remove(atOffsets: $0) }
                    Button("Add server check", systemImage: "plus") {
                        draft.servers.append(ServerCheckConfig(title: "New server", label: "SRV", urls: ["http://"]))
                    }
                } header: {
                    Text("Servers")
                } footer: {
                    Text(problem ?? "Web addresses: any response counts as up. tcp:// addresses: an open port counts as up.")
                        .foregroundStyle(problem == nil ? Color.secondary : .red)
                }

                Section {
                    TextField(AppSettings.defaultStatsURL, text: Binding(
                        get: { draft.statsURL ?? "" }, set: { draft.statsURL = $0.isEmpty ? nil : $0 }))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Server stats address")
                } footer: {
                    Text(LocalDefaults.hasServer ? "Where the NetDash agent on your server answers. Leave empty for \(LocalDefaults.serverName)."
                         : "Where the NetDash agent on your server answers, such as http://your-server:9785/stats.")
                }

                Section {
                    Toggle("Use my location", isOn: Binding(
                        get: { draft.usesLocation },
                        set: { draft.useLocation = $0; if $0 { LocationPermission.shared.request() } }))
                    TextField("City, for example Columbus", text: Binding(
                        get: { draft.weatherPlace ?? "" }, set: { draft.weatherPlace = $0.isEmpty ? nil : $0 }))
                        .autocorrectionDisabled()
                } header: {
                    Text("Weather location")
                } footer: {
                    Text("A city typed here wins. Otherwise your location is used if allowed, then an estimate from your public IP. Coordinates, rounded to about 1 km, go to open-meteo.com for the forecast.")
                }

                Section("Built-in checks") {
                    ForEach(BuiltInCheck.allCases) { check in
                        Toggle(isOn: Binding(
                            get: { draft.builtIns.contains(check) },
                            set: { if $0 { draft.builtIns.insert(check) } else { draft.builtIns.remove(check) } }
                        )) {
                            Text(check.label)
                            Text(check.summary)
                        }
                    }
                }

                Section("Thresholds") {
                    Stepper("Warn above \(draft.latencyWarnMs) ms", value: $draft.latencyWarnMs, in: 50...3000, step: 50)
                    Stepper("Request timeout \(Int(draft.timeout)) s", value: $draft.timeout, in: 2...8)
                }

                Section("Look") {
                    Picker("Theme", selection: $draft.theme) {
                        ForEach(ThemeName.allCases) { Text($0.rawValue.capitalized).tag($0) }
                    }
                    ColorPicker("Accent color", selection: accent, supportsOpacity: false)
                    if draft.accentHex != nil {
                        Button("Use the theme’s color") { draft.accentHex = nil }
                    }
                    Picker("Clock", selection: Binding(
                        get: { draft.usesTwelveHour }, set: { draft.twelveHour = $0 })) {
                        Text("12-hour").tag(true)
                        Text("24-hour").tag(false)
                    }
                    Picker("Medium layout", selection: $draft.layout) {
                        Text("Dot Deck").tag(MediumLayout.deck)
                        Text("Dot Count").tag(MediumLayout.count)
                    }
                }

                Section {
                    switch notifications {
                    case .notDetermined:
                        Button("Allow notifications") { Task { await requestNotifications() } }
                    case .denied:
                        Text("Notifications are off. Turn them on in the Settings app under NetDash.")
                    default:
                        Text("Notifications are allowed.")
                    }
                    Toggle("VPN dropped", isOn: $draft.alertOnVpnDrop)
                    Toggle("VPN IP changed", isOn: $draft.alertOnIpChange)
                    Toggle("Captive portal", isOn: $draft.alertOnPortal)
                    Stepper("Cooldown \(draft.alertCooldownMins) min", value: $draft.alertCooldownMins, in: 1...120)
                } header: {
                    Text("Alerts")
                } footer: {
                    Text("Changes are noticed only when the app or a widget refreshes. iOS decides how often widgets do, typically every 15 minutes or more.")
                }

                Section {
                    Text("In the Shortcuts app, make two shortcuts with these exact names.\n\n“NetDash Tailscale”: add Tailscale’s Toggle action.\n\n“NetDash Hotspot”: add Set Personal Hotspot and choose Toggle.")
                        .font(.footnote)
                } header: {
                    Text("Widget controls")
                } footer: {
                    Text("On medium and large widgets, the shield runs the first and the signal icon runs the second. NetDash opens briefly to start them.")
                }

                Section("Wi-Fi name (optional)") {
                    Text("iOS does not give this app the network name. In Shortcuts, add an automation for “Wi-Fi: when joining”, add Get Network Details (Network Name), then NetDash’s “Update network info” and pass the name to it. The WIF check needs this.")
                        .font(.footnote)
                }

                Section {
                    Link("NetDash by Nagarjun04 on GitHub",
                         destination: URL(string: "https://github.com/Nagarjun04/NetDash")!)
                } header: {
                    Text("Credits")
                } footer: {
                    Text("Based on a script by Nagarjun04, who also inspired this app. Used with permission.")
                }

                Section {
                    Button("Reset saved data", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("Clears history, baseline, speed result and event log. Settings are kept.")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                if draft != model.settings {
                    ToolbarItem(placement: .topBarLeading) { Button("Revert") { draft = model.settings } }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Save") {
                            var clean = draft
                            for i in clean.servers.indices {
                                clean.servers[i].urls = clean.servers[i].urls
                                    .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                            }
                            draft = clean
                            Task { await model.save(clean) }
                        }
                        .disabled(problem != nil)
                    }
                }
            }
            .confirmationDialog("Reset NetDash data?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Reset all", role: .destructive) { Task { await model.reset() } }
            }
            .task {
                if !loaded { draft = model.settings; loaded = true }
                notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            }
        }
    }

    private func requestNotifications() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}

struct ServerEditor: View {
    @Binding var server: ServerCheckConfig

    var body: some View {
        Form {
            Section("Name") {
                LabeledContent("Name") { TextField(LocalDefaults.serverName, text: $server.title).multilineTextAlignment(.trailing) }
                LabeledContent("Widget label") {
                    TextField(LocalDefaults.serverLabel, text: Binding(get: { server.label }, set: { server.label = String($0.uppercased().prefix(4)) }))
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                }
            }
            Section {
                ForEach(server.urls.indices, id: \.self) { i in
                    TextField("http://host or tcp://host:22", text: Binding(
                        get: { i < server.urls.count ? server.urls[i] : "" },
                        set: { if i < server.urls.count { server.urls[i] = $0 } }))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .onDelete { server.urls.remove(atOffsets: $0) }
                Button("Add fallback address", systemImage: "plus") { server.urls.append("") }
            } header: {
                Text("Addresses")
            } footer: {
                Text("Tried in order. Use http:// or https:// for a web service, tcp://host:port for anything else, such as SSH.")
            }
            Section("Behaviour") {
                Toggle("Check enabled", isOn: $server.enabled)
                Stepper("Timeout \(Int(server.timeout)) s", value: $server.timeout, in: 1...8)
                Toggle("Notify on down and back up", isOn: $server.alertOnChange)
                Toggle("Reached over Tailscale", isOn: $server.tailscaleOnly)
            }
        }
        .navigationTitle(server.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
