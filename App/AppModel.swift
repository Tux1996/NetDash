import Observation
import SwiftUI
import WidgetKit
import NetDashCore

@MainActor @Observable
final class AppModel {
    private let engine = Engine()
    private var store: Store { engine.store }

    private(set) var settings = AppSettings()
    private(set) var reading: Reading?
    private(set) var speed: SpeedResult?
    private(set) var server: ServerSnapshot?
    private(set) var weather: Weather?
    private(set) var baseline: Baseline?
    private(set) var shortcut: ShortcutInfo?
    private(set) var log: [LogEvent] = []
    private(set) var busy = false
    private(set) var testingSpeed = false

    init() { reload() }

    func reload() {
        settings = store.settings
        reading = store.reading
        speed = store.speed
        server = store.server
        weather = store.weather
        baseline = store.baseline
        shortcut = store.shortcut
        log = store.log
    }

    func refresh(maxAge: TimeInterval = 0) async {
        guard !busy else { return }
        busy = true
        reading = await engine.refresh(maxAge: maxAge)
        speed = store.speed
        server = store.server
        weather = store.weather
        shortcut = store.shortcut
        log = store.log
        busy = false
        WidgetCenter.shared.reloadAllTimelines()
    }

    func save(_ new: AppSettings) async {
        store.save(new)
        settings = new
        WidgetCenter.shared.reloadAllTimelines()
        await refresh()
    }

    func runSpeedTest() async -> Double? {
        testingSpeed = true
        let result = await engine.speedTest()
        testingSpeed = false
        reload()
        WidgetCenter.shared.reloadAllTimelines()
        return result
    }

    func setBaseline() async {
        guard let reading else { return }
        engine.setBaseline(from: reading)
        reload()
        await refresh()
    }

    func report() -> String { reading.map(engine.report) ?? "" }

    func reset() async {
        store.locked { store.resetData() }
        reload()
        await refresh()
    }
}
