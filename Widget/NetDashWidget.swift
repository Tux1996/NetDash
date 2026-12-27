import AppIntents
import SwiftUI
import WidgetKit
import NetDashCore
import NetDashUI

struct Entry: TimelineEntry {
    let date: Date
    let content: DashContent
}

struct Provider: AppIntentTimelineProvider {
    private func entry(_ config: NetDashConfiguration, _ reading: Reading?) -> Entry {
        let store = Store.shared
        let only = config.checks.flatMap { $0.isEmpty ? nil : Set($0.map(\.id)) }
        return Entry(date: Date(), content: DashContent(
            reading: reading, settings: store.settings, speed: store.speed, only: only,
            layout: MediumLayout(rawValue: config.layout.rawValue),
            theme: ThemeName(rawValue: config.theme.rawValue),
            server: store.server, weather: store.weather))
    }

    func placeholder(in context: Context) -> Entry { entry(NetDashConfiguration(), Store.shared.reading) }

    func snapshot(for configuration: NetDashConfiguration, in context: Context) async -> Entry {
        entry(configuration, Store.shared.reading)
    }

    func timeline(for configuration: NetDashConfiguration, in context: Context) async -> Timeline<Entry> {
        let reading = await Engine().refresh(maxAge: 60)
        // A request, not a promise: iOS decides when widgets actually refresh.
        return Timeline(entries: minuteEntries(entry(configuration, reading).content), policy: .after(Date().addingTimeInterval(15 * 60)))
    }
}

struct WidgetBody: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        DashView(content: entry.content, size: family == .systemSmall ? .small : family == .systemLarge ? .large : .medium,
                 interactive: true)
            .containerBackground(for: .widget) { Color.black }
    }
}

struct NetDashWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "NetDash", intent: NetDashConfiguration.self, provider: Provider()) {
            WidgetBody(entry: $0)
        }
        .configurationDisplayName("NetDash")
        .description("Network status. The large size adds your server, weather and speed.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
