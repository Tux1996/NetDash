import Foundation
import Network

public enum HTTP {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        c.urlCache = nil
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    /// Body of a GET, or nil on any failure. `timeout` limits the whole request.
    public static func data(_ string: String, timeout: Double) async -> Data? {
        guard let url = URL(string: string) else { return nil }
        return await limited(timeout) {
            try? await session.data(for: URLRequest(url: url, timeoutInterval: timeout)).0
        }
    }

    public static func text(_ string: String, timeout: Double) async -> String? {
        await data(string, timeout: timeout).map { String(decoding: $0, as: UTF8.self) }
    }

    /// True when the server sends any HTTP response. Redirects are not followed and bodies are not downloaded.
    public static func responds(_ string: String, timeout: Double) async -> Bool {
        guard let url = URL(string: string.trimmingCharacters(in: .whitespaces)) else { return false }
        return await limited(timeout) {
            let request = URLRequest(url: url, timeoutInterval: timeout)
            guard let (bytes, response) = try? await session.bytes(for: request, delegate: NoRedirect())
            else { return false }
            bytes.task.cancel()
            return response is HTTPURLResponse
        } ?? false
    }

    private static func limited<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await work() }
            group.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}

/// For services that do not speak HTTP, such as SSH. Connects and closes; nothing is sent.
public enum TCP {
    public static func connects(host: String, port: Int, timeout: Double) async -> Bool {
        guard let number = UInt16(exactly: port), let endpoint = NWEndpoint.Port(rawValue: number) else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: endpoint, using: .tcp)
        let queue = DispatchQueue(label: "netdash.tcp")
        return await withCheckedContinuation { continuation in
            var done = false  // only touched on `queue`
            let finish: (Bool) -> Void = { up in
                guard !done else { return }
                done = true
                connection.cancel()
                continuation.resume(returning: up)
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: finish(true)
                case .failed, .cancelled: finish(false)
                default: break  // .waiting may still recover before the timeout
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { finish(false) }
        }
    }
}

public enum DeviceProbe {
    public static func current() async -> DeviceNetwork {
        let kind = await pathKind()
        let interfaces = addresses()
        // en0 is Wi-Fi on iPhone.
        let lan = kind == .wifi ? interfaces.first { $0.name == "en0" && !$0.address.contains(":") }?.address ?? "" : ""
        let tailscale = interfaces.contains { $0.name.hasPrefix("utun") && isTailscale($0.address) }
        return DeviceNetwork(kind: kind, lan: lan, tailscale: tailscale)
    }

    /// What the widget's two buttons show, read at the moment of drawing.
    public static func switches() -> (tailscale: Bool, hotspot: Bool) {
        let all = addresses()
        return (all.contains { $0.name.hasPrefix("utun") && isTailscale($0.address) },
                // iOS bridges hotspot clients on 172.20.10.x. The bridge shows up once a device connects.
                all.contains { $0.name.hasPrefix("bridge") && $0.address.hasPrefix("172.20.10.") })
    }

    /// Tailscale hands out 100.64.0.0/10 and fd7a:115c:a1e0::/48.
    public static func isTailscale(_ address: String) -> Bool {
        if address.lowercased().hasPrefix("fd7a:115c:a1e0:") { return true }
        let p = address.split(separator: ".").compactMap { Int($0) }
        return p.count == 4 && p[0] == 100 && (64...127).contains(p[1])
    }

    private static func pathKind() async -> DeviceNetwork.Kind {
        let monitor = NWPathMonitor()
        let stream = AsyncStream<NWPath> { c in
            monitor.pathUpdateHandler = { c.yield($0) }
            monitor.start(queue: .global())
        }
        defer { monitor.cancel() }
        for await path in stream {
            guard path.status == .satisfied else { return .none }
            // A VPN tunnel reports as "other" but still lists the physical interface.
            if path.availableInterfaces.contains(where: { $0.type == .wifi }) && !path.usesInterfaceType(.cellular) { return .wifi }
            if path.availableInterfaces.contains(where: { $0.type == .cellular }) { return .cell }
            return .other
        }
        return .none
    }

    private static func addresses() -> [(name: String, address: String)] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return [] }
        defer { freeifaddrs(head) }
        var out: [(String, String)] = []
        var cursor = head
        while let p = cursor {
            defer { cursor = p.pointee.ifa_next }
            guard let addr = p.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) || addr.pointee.sa_family == UInt8(AF_INET6)
            else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                out.append((String(cString: p.pointee.ifa_name), String(cString: host)))
            }
        }
        return out
    }
}
