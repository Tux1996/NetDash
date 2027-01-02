import Foundation

/// JSON files in the App Group container, so the app and widget agree.
public struct Store: Sendable {
    public static let appGroup = LocalDefaults.appGroup
    public static let maxHistory = 24
    public static let maxLog = 20

    public enum File: String, CaseIterable, Sendable {
        case settings, state, baseline, shortcut, speed, log, alerts, server, weather, place, hotspot
        var name: String { "netdash_\(rawValue).json" }
    }

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public static var shared: Store {
        let fm = FileManager.default
        let dir = AppGroup.containerURL
            ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Store(directory: dir.appendingPathComponent("NetDash", isDirectory: true))
    }

    private func url(_ file: File) -> URL { directory.appendingPathComponent(file.name) }

    private func read<T: Decodable>(_ type: T.Type, _ file: File) -> T? {
        guard let data = try? Data(contentsOf: url(file)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ file: File) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        // Readable after first unlock so the widget can refresh on a locked phone.
        #if os(iOS)
        try? data.write(to: url(file), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url(file), options: .atomic)
        #endif
    }

    /// Cross-process lock around a read-modify-write.
    public func locked<T>(_ body: () -> T) -> T {
        let fd = open(directory.appendingPathComponent("netdash.lock").path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return body() }
        flock(fd, LOCK_EX)
        defer { flock(fd, LOCK_UN); close(fd) }
        return body()
    }

    public var settings: AppSettings { read(AppSettings.self, .settings) ?? AppSettings() }
    public func save(_ s: AppSettings) { write(s, .settings) }

    public var reading: Reading? { read(Reading.self, .state) }
    public func save(_ r: Reading) { write(r, .state) }

    public var baseline: Baseline? { read(Baseline.self, .baseline) }
    public func save(_ b: Baseline) { write(b, .baseline) }

    public var shortcut: ShortcutInfo? { read(ShortcutInfo.self, .shortcut) }
    public func save(_ s: ShortcutInfo) { write(s, .shortcut) }

    public var speed: SpeedResult? { read(SpeedResult.self, .speed) }
    public func save(_ s: SpeedResult) { write(s, .speed) }

    public var server: ServerSnapshot? { read(ServerSnapshot.self, .server) }
    public func save(_ s: ServerSnapshot) { write(s, .server) }

    public var weather: Weather? { read(Weather.self, .weather) }
    public func save(_ w: Weather) { write(w, .weather) }

    public var place: Place? { read(Place.self, .place) }
    public func save(_ p: Place) { write(p, .place) }

    /// iOS has no way to ask whether the hotspot is on, so the last toggle from NetDash is remembered.
    public var hotspotRemembered: Bool { read(Bool.self, .hotspot) ?? false }
    public func saveHotspot(_ on: Bool) { write(on, .hotspot) }
    public var hotspotOn: Bool { DeviceProbe.switches().hotspot || hotspotRemembered }

    public var log: [LogEvent] { read([LogEvent].self, .log) ?? [] }
    public func append(_ events: [LogEvent]) {
        guard !events.isEmpty else { return }
        write(Array((events.reversed() + log).prefix(Self.maxLog)), .log)
    }

    var alertTimes: [String: Date] { read([String: Date].self, .alerts) ?? [:] }

    /// True when the alert may be sent; records the send time.
    public func claimAlert(_ key: String, cooldownMins: Int, now: Date = Date()) -> Bool {
        var times = alertTimes
        if let last = times[key], now.timeIntervalSince(last) < Double(cooldownMins) * 60 { return false }
        times[key] = now
        write(times, .alerts)
        return true
    }

    /// Clears measurements. Settings are kept.
    public func resetData() {
        for f in File.allCases where f != .settings { try? FileManager.default.removeItem(at: url(f)) }
    }
}
