import Foundation

/// Sideloading tools re-sign the app under a renamed App Group, so the configured name may not be
/// the one that was granted. Try what the tool recorded before giving up.
public enum AppGroup {
    static func candidates(info: [String: Any], profile: Data?, configured: String) -> [String] {
        var groups = info["ALTAppGroups"] as? [String] ?? []          // AltStore, SideStore
        groups.append(configured)                                     // Xcode
        groups += profileGroups(profile)                              // any re-signed copy
        var seen = Set<String>()
        return groups.filter { seen.insert($0).inserted }
    }

    /// The App Groups listed in an embedded provisioning profile (a signed blob around a plist).
    static func profileGroups(_ data: Data?) -> [String] {
        guard let data,
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any]
        else { return [] }
        return entitlements["com.apple.security.application-groups"] as? [String] ?? []
    }

    static var containerURL: URL? {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        return candidates(info: Bundle.main.infoDictionary ?? [:], profile: profile, configured: LocalDefaults.appGroup)
            .lazy.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first
    }
}
