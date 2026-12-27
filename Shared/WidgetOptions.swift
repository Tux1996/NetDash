import AppIntents
import NetDashCore

// Compiled into the app and the widget so both know the widget's options.

enum LayoutChoice: String, AppEnum {
    case app, deck, count
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Medium layout"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] = [.app: "App setting", .deck: "Dot Deck", .count: "Dot Count"]
}

enum ThemeChoice: String, AppEnum {
    case app, vermilion, mono, matrix
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Theme"
    static var caseDisplayRepresentations: [Self: DisplayRepresentation] =
        [.app: "App setting", .vermilion: "Vermilion", .mono: "Mono", .matrix: "Matrix"]
}

struct CheckEntity: AppEntity {
    let id: String
    let name: String
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Check"
    static var defaultQuery = CheckQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    static var all: [CheckEntity] {
        let s = Store.shared.settings
        return s.servers.filter(\.enabled).map { CheckEntity(id: $0.id, name: "\($0.label) · \($0.title)") }
            + BuiltInCheck.allCases.filter { s.builtIns.contains($0) }.map { CheckEntity(id: $0.id, name: "\($0.label) · \($0.summary)") }
    }
}

struct CheckQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [CheckEntity] { CheckEntity.all.filter { identifiers.contains($0.id) } }
    func suggestedEntities() async throws -> [CheckEntity] { CheckEntity.all }
}

struct NetDashConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "NetDash"
    static var description = IntentDescription("Choose what this widget shows.")

    @Parameter(title: "Layout (medium)", default: .app) var layout: LayoutChoice
    @Parameter(title: "Theme", default: .app) var theme: ThemeChoice
    /// Empty means every check that is on in the app.
    @Parameter(title: "Checks (empty = all)") var checks: [CheckEntity]?
}

