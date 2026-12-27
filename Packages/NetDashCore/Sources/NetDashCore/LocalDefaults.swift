import Foundation

/// Values set at build time through Config.xcconfig and Local.xcconfig, read from the Info.plist.
public enum LocalDefaults {
    private static func value(_ key: String, _ fallback: String) -> String {
        let v = Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
        return v.isEmpty || v.contains("$(") ? fallback : v
    }
    public static let appGroup = value("NDAppGroup", "group.com.example.netdash")
    public static let serverID = value("NDServerID", "server")
    public static let serverName = value("NDServerName", "My Server")
    public static let serverLabel = value("NDServerLabel", "SRV")
    public static let serverHost = value("NDServerHost", "server.example.ts.net")
    public static let serverIP = value("NDServerIP", "100.64.0.1")
    /// False in a build without its own values, such as the released .ipa.
    public static var hasServer: Bool { serverHost != "server.example.ts.net" }
}
