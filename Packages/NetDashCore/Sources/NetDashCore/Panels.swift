import Foundation

// MARK: - Server stats (from Server/netdash_agent.py)

public struct ServerStats: Codable, Sendable, Equatable {
    public struct Usage: Codable, Sendable, Equatable {
        public var used: Double
        public var total: Double
        public var ratio: Double { total > 0 ? used / total : 0 }
    }
    public struct Disk: Codable, Sendable, Equatable {
        public var mount: String
        public var used: Double
        public var total: Double
        public var ratio: Double { total > 0 ? used / total : 0 }
    }
    public struct Docker: Codable, Sendable, Equatable {
        public var total: Int
        public var running: Int
        public var unhealthy: [String]
        public var stopped: [String]

        public var healthy: Bool { unhealthy.isEmpty && stopped.isEmpty }

        /// "9/10 HEALTHY" style text: the one container at fault by name, otherwise a count.
        public var summary: String {
            let count = "\(running)/\(total)"
            if unhealthy.count == 1 { return "\(count) BAD \(unhealthy[0])" }
            if unhealthy.count > 1 { return "\(count) \(unhealthy.count) BAD" }
            if stopped.count == 1 { return "\(count) OFF \(stopped[0])" }
            if stopped.count > 1 { return "\(count) \(stopped.count) OFF" }
            return "\(count) HEALTHY"
        }
    }
    public var docker: Docker?
    public var host: String
    public var lan: String
    public var tailscale: String
    public var tempC: Double?
    public var cpu: Int?
    public var uptime: Int?
    public var memory: Usage
    public var disks: [Disk]
    public var vpn: String?
}

/// The last stats received, kept while the server is out of reach.
public struct ServerSnapshot: Codable, Sendable, Equatable {
    public enum Status: String, Codable, Sendable { case ok, away, noAgent, unset }
    public var stats: ServerStats?
    public var received: Date?
    public var status: Status
    public init(stats: ServerStats? = nil, received: Date? = nil, status: Status) {
        self.stats = stats; self.received = received; self.status = status
    }
}

// MARK: - Weather (open-meteo.com)

public struct Weather: Codable, Sendable, Equatable {
    public var place: String
    /// The query it answers, so a changed place is fetched again.
    public var query: String
    public var temp: Double
    public var high: Double
    public var low: Double
    public var code: Int
    public var fahrenheit: Bool
    public var ts: Date

    public init(place: String, query: String, temp: Double, high: Double, low: Double, code: Int,
                fahrenheit: Bool, ts: Date = Date()) {
        self.place = place; self.query = query; self.temp = temp; self.high = high; self.low = low
        self.code = code; self.fahrenheit = fahrenheit; self.ts = ts
    }

    /// WMO weather codes, shortened for the dot lettering.
    public var condition: String {
        switch code {
        case 0: "CLEAR"
        case 1, 2: "PARTLY CLOUDY"
        case 3: "CLOUDY"
        case 45, 48: "FOG"
        case 51...57: "DRIZZLE"
        case 61...67, 80...82: "RAIN"
        case 71...77, 85, 86: "SNOW"
        case 95...99: "STORMS"
        default: "?"
        }
    }
}

public enum WeatherService {
    private struct Places: Decodable {
        struct Place: Decodable { var name: String; var latitude: Double; var longitude: Double }
        var results: [Place]?
    }
    private struct Forecast: Decodable {
        struct Current: Decodable { var temperature_2m: Double; var weather_code: Int }
        struct Daily: Decodable { var temperature_2m_max: [Double]; var temperature_2m_min: [Double] }
        var current: Current
        var daily: Daily
    }

    /// `place` is what the user typed. Without it, the phone's location, then the public IP estimate.
    public static func fetch(place: String, device: Place?, ipCoords: String?, ipCity: String, fahrenheit: Bool,
                             cached: Weather?) async -> Weather? {
        let typed = place.trimmingCharacters(in: .whitespaces)
        let query = typed.isEmpty ? device?.coords ?? ipCoords ?? "" : typed
        guard !query.isEmpty else { return cached }
        if let cached, cached.query == query, cached.fahrenheit == fahrenheit,
           Date().timeIntervalSince(cached.ts) < 30 * 60 { return cached }
        let fallback = cached?.query == query ? cached : nil

        var name = device.map { $0.name.isEmpty ? "HERE" : $0.name } ?? ipCity
        var coords = query.split(separator: ",").compactMap { Double($0) }
        if !typed.isEmpty {
            var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
            c.queryItems = [URLQueryItem(name: "name", value: typed), URLQueryItem(name: "count", value: "1")]
            guard let data = await HTTP.data(c.url!.absoluteString, timeout: 3),
                  let found = (try? JSONDecoder().decode(Places.self, from: data))?.results?.first
            else { return fallback }
            name = found.name
            coords = [found.latitude, found.longitude]
        }
        guard coords.count == 2 else { return fallback }
        let unit = fahrenheit ? "&temperature_unit=fahrenheit" : ""
        let url = "https://api.open-meteo.com/v1/forecast?latitude=\(coords[0])&longitude=\(coords[1])"
            + "&current=temperature_2m,weather_code&daily=temperature_2m_max,temperature_2m_min&timezone=auto&forecast_days=1\(unit)"
        guard let data = await HTTP.data(url, timeout: 3),
              let f = try? JSONDecoder().decode(Forecast.self, from: data),
              let high = f.daily.temperature_2m_max.first, let low = f.daily.temperature_2m_min.first
        else { return fallback }
        return Weather(place: name, query: query, temp: f.current.temperature_2m, high: high, low: low,
                       code: f.current.weather_code, fahrenheit: fahrenheit)
    }
}
