#if canImport(Security)
import Foundation
import Security

/// The bridge as the Silo app uses it: a URLProtocol under the app's own
/// network sessions answers Silo's API for a Jellyfin or Plex server.
enum TZApple {
    static let bridge: TZBridge = {
        let defaults = UserDefaults.standard
        var id = defaults.string(forKey: "tz.bridge.device") ?? ""
        if id.isEmpty {
            id = "tiggztv-" + UUID().uuidString.lowercased()
            defaults.set(id, forKey: "tz.bridge.device")
        }
        #if os(tvOS)
        let name = "Apple TV"
        #else
        let name = ProcessInfo.processInfo.isiOSAppOnMac ? "Mac" : "iPhone or iPad"
        #endif
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        return TZBridge(store: TZDefaultsStore(), secrets: TZKeychainStore(),
                        device: TZDevice(app: "TiggzTV", version: version, name: name, id: id))
    }()

    /// Called once when a network session is made.
    static func protocols(_ config: URLSessionConfiguration) {
        _ = register
        config.protocolClasses = [TZBridgeProtocol.self] + (config.protocolClasses ?? [])
    }

    static let register: Void = { URLProtocol.registerClass(TZBridgeProtocol.self) }()

    static func isBridged(_ serverURL: String) -> Bool { bridge.kind(of: serverURL) != nil }

    /// Looks at a typed address; true when it is Jellyfin or Plex.
    static func learn(_ serverURL: String) async -> Bool {
        _ = register
        return await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(returning: bridge.learn(serverURL) != nil) }
        }
    }

    /// The headers a player or subtitle reader needs for a bridged server's own address, or nil for another address.
    static func mediaHeaders(_ address: String, serverURL: String, token: String?) -> [String: String]? {
        guard isBridged(serverURL), let url = URL(string: address) else { return nil }
        return bridge.mediaHeaders(url, token: token)
    }
}

private final class TZDefaultsStore: TZBridgeStore {
    subscript(key: String) -> String? {
        get { UserDefaults.standard.string(forKey: "tz.bridge." + key) }
        set { UserDefaults.standard.set(newValue, forKey: "tz.bridge." + key) }
    }
}

private final class TZKeychainStore: TZBridgeStore {
    private let cache = TZLocked([String: String]())

    private func query(_ key: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "tech.tiggz.tiggztv.bridge", kSecAttrAccount: key]
    }

    subscript(key: String) -> String? {
        get {
            if let known = cache.with({ $0[key] }) { return known }
            var search = query(key)
            search[kSecReturnData] = true
            search[kSecMatchLimit] = kSecMatchLimitOne
            var found: CFTypeRef?
            guard SecItemCopyMatching(search as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
            let text = String(decoding: data, as: UTF8.self)
            cache.with { $0[key] = text }
            return text
        }
        set {
            cache.with { $0[key] = newValue }
            SecItemDelete(query(key) as CFDictionary)
            guard let newValue else { return }
            var item = query(key)
            item[kSecValueData] = Data(newValue.utf8)
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}

final class TZBridgeProtocol: URLProtocol, @unchecked Sendable {
    private static let handled = "tz.bridge.handled"
    private static let work: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 12
        queue.qualityOfService = .userInitiated
        return queue
    }()
    /// Carries on the requests that only need the sign-in added.
    private static let plain = URLSession(configuration: .default)
    private var forwarded: URLSessionDataTask?
    private let stopped = TZLocked(false)

    override class func canInit(with request: URLRequest) -> Bool {
        guard let url = request.url, URLProtocol.property(forKey: handled, in: request) == nil else { return false }
        if TZApple.bridge.answers(url) { return true }
        return request.value(forHTTPHeaderField: "X-Plex-Token") == nil && request.value(forHTTPHeaderField: "Authorization") == nil
            && TZApple.bridge.signsMedia(url)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        guard TZApple.bridge.answers(url) else { return forward(url) }
        let request = self.request
        let body = request.httpBody ?? request.httpBodyStream.map(Self.read)
        Self.work.addOperation { [weak self] in
            guard let reply = TZApple.bridge.handle(method: request.httpMethod ?? "GET", url: url,
                                                    headers: request.allHTTPHeaderFields ?? [:], body: body),
                  let self, !self.stopped.with({ $0 }),
                  let response = HTTPURLResponse(url: url, statusCode: reply.status, httpVersion: "HTTP/1.1",
                                                 headerFields: ["Content-Type": reply.type, "Content-Length": String(reply.body.count)])
            else { return }
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: reply.body)
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    private func forward(_ url: URL) {
        guard let copy = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else { return }
        for (name, value) in TZApple.bridge.mediaHeaders(url) ?? [:] { copy.setValue(value, forHTTPHeaderField: name) }
        URLProtocol.setProperty(true, forKey: Self.handled, in: copy)
        forwarded = Self.plain.dataTask(with: copy as URLRequest) { [weak self] data, response, error in
            guard let self, !self.stopped.with({ $0 }) else { return }
            if let error { self.client?.urlProtocol(self, didFailWithError: error); return }
            if let response { self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .allowed) }
            if let data { self.client?.urlProtocol(self, didLoad: data) }
            self.client?.urlProtocolDidFinishLoading(self)
        }
        forwarded?.resume()
    }

    override func stopLoading() {
        stopped.with { $0 = true }
        forwarded?.cancel()
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var out = Data()
        var buffer = [UInt8](repeating: 0, count: 16_384)
        while stream.hasBytesAvailable {
            let n = stream.read(&buffer, maxLength: buffer.count)
            if n <= 0 { break }
            out.append(buffer, count: n)
        }
        return out
    }
}
#endif
