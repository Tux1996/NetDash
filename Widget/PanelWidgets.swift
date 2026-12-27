import SwiftUI
import WidgetKit
import NetDashCore
import NetDashUI

/// One entry a minute, so a drawn clock stays right between data refreshes.
func minuteEntries(_ content: DashContent) -> [Entry] {
    let now = Date()
    let next = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 60).rounded(.down) * 60 + 60)
    return ([now] + (0..<30).map { next.addingTimeInterval(Double($0) * 60) }).map {
        var c = content
        c.now = $0
        return Entry(date: $0, content: c)
    }
}

struct PanelProvider: TimelineProvider {
    private func content(_ reading: Reading?) -> DashContent {
        let store = Store.shared
        return DashContent(reading: reading, settings: store.settings, speed: store.speed,
                           server: store.server, weather: store.weather)
    }

    func placeholder(in context: Context) -> Entry { Entry(date: Date(), content: content(Store.shared.reading)) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(placeholder(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let reading = await Engine().refresh(maxAge: 60)
            completion(Timeline(entries: minuteEntries(content(reading)),
                                policy: .after(Date().addingTimeInterval(15 * 60))))
        }
    }
}

private func panelWidget(kind: String, panel: DashPanel, name: String, description: String) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: PanelProvider()) { entry in
        DashView(content: entry.content, size: .medium, panel: panel, interactive: true)
            .containerBackground(for: .widget) { Color.black }
    }
    .configurationDisplayName(name)
    .description(description)
    .supportedFamilies([.systemMedium])
    .contentMarginsDisabled()
}

struct ServerWidget: Widget {
    var body: some WidgetConfiguration {
        panelWidget(kind: "NetDashServer", panel: .server, name: LocalDefaults.serverName,
                    description: "Server address, temperature, uptime, load and disk space.")
    }
}

struct LocalWidget: Widget {
    var body: some WidgetConfiguration {
        panelWidget(kind: "NetDashLocal", panel: .local, name: "Today",
                    description: "Time, date, location, weather and internet speed.")
    }
}

@main
struct NetDashWidgets: WidgetBundle {
    var body: some Widget {
        NetDashWidget()
        ServerWidget()
        LocalWidget()
    }
}
