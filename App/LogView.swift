import SwiftUI
import NetDashCore

struct LogView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            List(model.log) { event in
                VStack(alignment: .leading) {
                    Text("\(event.type)  \(event.detail)").font(.system(.body, design: .monospaced))
                    Text(event.ts.formatted(date: .abbreviated, time: .omitted) + ", " + Format.time(event.ts, twelveHour: model.settings.usesTwelveHour)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .overlay {
                if model.log.isEmpty { ContentUnavailableView("No events yet", systemImage: "list.bullet") }
            }
            .navigationTitle("Event Log")
            .onAppear { model.reload() }
            .refreshable { model.reload() }
        }
    }
}
