// Lets the app use a Jellyfin or Plex server as if it were Silo. A port of the
// Android bridge (shared/.../bridge). The files here without `#if` are
// Foundation only, so apple/bridge-test can run them on Linux.
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

typealias TZObject = [String: Any]

enum TZServerKind: String { case silo = "Silo", jellyfin = "Jellyfin", plex = "Plex" }

/// A small key-value file for what a bridged server cannot keep itself.
protocol TZBridgeStore: AnyObject {
    subscript(key: String) -> String? { get set }
}

/// An answer the other server gave that the app must hear as a Silo problem.
struct TZProblem: Error {
    let status: Int
    let code: String
    let message: String
    init(_ status: Int, _ code: String, _ message: String) { self.status = status; self.code = code; self.message = message }
    static let missing = TZProblem(404, "not_found", "The server does not have this title.")
    static let signIn = TZProblem(401, "unauthorized", "Sign in first.")
}

/// How this app names itself to a Jellyfin or Plex server.
struct TZDevice { let app: String; let version: String; let name: String; let id: String }

// MARK: - Reading and writing JSON

/// A JSON object without its empty fields.
func tzMade(_ fields: KeyValuePairs<String, Any?>) -> TZObject {
    var out = TZObject()
    for (name, value) in fields {
        if let value { out[name] = value }
    }
    return out
}

func tzIsBool(_ n: NSNumber) -> Bool {
    let t = String(cString: n.objCType)
    return t == "c" || t == "B"
}

extension Dictionary where Key == String, Value == Any {
    func obj(_ name: String) -> TZObject? { self[name] as? TZObject }
    func list(_ name: String) -> [TZObject] { (self[name] as? [Any])?.compactMap { $0 as? TZObject } ?? [] }
    func array(_ name: String) -> [Any] { self[name] as? [Any] ?? [] }
    func texts(_ name: String) -> [String] { array(name).compactMap(tzText) }
    func text(_ name: String) -> String? {
        guard let v = self[name], let s = tzText(v), !s.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return s
    }
    func number(_ name: String) -> Double? {
        if let n = self[name] as? NSNumber { return tzIsBool(n) ? nil : n.doubleValue }
        return (self[name] as? String).flatMap(Double.init)
    }
    func long(_ name: String) -> Int? {
        guard let d = number(name), d.isFinite, abs(d) < 9e18 else { return nil }
        return Int(d)
    }
    func int(_ name: String) -> Int? { long(name) }
    func flag(_ name: String) -> Bool {
        if let n = self[name] as? NSNumber { return n.doubleValue != 0 }
        let s = self[name] as? String
        return s == "true" || s == "1"
    }
}

func tzText(_ value: Any) -> String? {
    if let s = value as? String { return s }
    guard let n = value as? NSNumber else { return nil }
    if tzIsBool(n) { return n.boolValue ? "true" : "false" }
    return n.stringValue
}

func tzParse(_ data: Data) -> Any? { try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) }
func tzData(_ value: Any) -> Data { (try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])) ?? Data() }
func tzString(_ value: Any) -> String { String(decoding: tzData(value), as: UTF8.self) }

extension Array {
    func tzDistinct<K: Hashable>(_ key: (Element) -> K) -> [Element] {
        var seen = Set<K>()
        return filter { seen.insert(key($0)).inserted }
    }
    func tzChunks(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0 ..< Swift.min($0 + size, count)]) }
    }
    subscript(tzAt i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: - Calls to the other server

final class TZLocked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()
    init(_ value: Value) { self.value = value }
    func with<R>(_ work: (inout Value) throws -> R) rethrows -> R {
        lock.lock(); defer { lock.unlock() }
        return try work(&value)
    }
}

/// Runs `work` for each item at the same time and keeps their order; a failed one gives nil.
func tzEach<A, B>(_ items: [A], _ work: @escaping (A) throws -> B?) -> [B?] {
    let out = TZLocked([B?](repeating: nil, count: items.count))
    DispatchQueue.concurrentPerform(iterations: items.count) { i in
        let made = (try? work(items[i])) ?? nil
        out.with { $0[i] = made }
    }
    return out.with { $0 }
}

/// One blocking request. Only ever called from the bridge's own queue.
struct TZNet {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    static func run(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        let done = DispatchSemaphore(value: 0)
        let out = TZLocked<(Data?, URLResponse?, Error?)>((nil, nil, nil))
        session.dataTask(with: request) { data, response, error in
            out.with { $0 = (data, response, error) }
            done.signal()
        }.resume()
        let started = Date()
        done.wait()
        #if DEBUG
        if Date().timeIntervalSince(started) > 2 {
            NSLog("TZBridge slow server call %@ %.0f s", request.url?.path ?? "", Date().timeIntervalSince(started))
        }
        #endif
        let (data, response, error) = out.with { $0 }
        if let error { throw error }
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data ?? Data(), http)
    }
}

private let tzQueryAllowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

func tzEncode(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: tzQueryAllowed) ?? "" }

/// `base` + `path` with the query fields that have a value.
func tzAddress(_ base: String, _ path: String, _ query: [(String, String?)] = []) -> String {
    let fields = query.compactMap { name, value in value.map { "\(tzEncode(name).replacingOccurrences(of: "%3A", with: ":"))=\(tzEncode($0))" } }
    return base + path + (fields.isEmpty ? "" : (path.contains("?") ? "&" : "?") + fields.joined(separator: "&"))
}

/// Plain JSON calls to one server that is not Silo. `headers` signs each call.
struct TZHTTP {
    let base: String
    let headers: () -> [String: String]

    func get(_ path: String, _ query: [(String, String?)] = []) throws -> Any { try call("GET", path, query, nil) }

    @discardableResult
    func send(_ method: String, _ path: String, body: Any? = nil, _ query: [(String, String?)] = []) throws -> Any {
        try call(method, path, query, body.map { (tzData($0), "application/json; charset=utf-8") })
    }

    /// A call that sends `fields` as a web form does.
    func form(_ path: String, _ fields: [(String, String)]) throws -> Any {
        let text = fields.map { "\(tzEncode($0.0))=\(tzEncode($0.1))" }.joined(separator: "&")
        return try call("POST", path, [], (Data(text.utf8), "application/x-www-form-urlencoded"))
    }

    /// A call whose answer says nothing.
    func tell(_ method: String, _ path: String, _ query: [(String, String?)] = []) throws {
        _ = try raw(method, path, query, nil)
    }

    private func raw(_ method: String, _ path: String, _ query: [(String, String?)], _ body: (Data, String)?) throws -> Data {
        guard let url = URL(string: tzAddress(base, path, query)) else { throw TZProblem(400, "bad_request", "This is not a server address.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in headers() { request.setValue(value, forHTTPHeaderField: name) }
        if let body {
            request.httpBody = body.0
            request.setValue(body.1, forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try TZNet.run(request)
        guard (200 ..< 300).contains(response.statusCode) else {
            switch response.statusCode {
            case 401: throw TZProblem(401, "unauthorized", "The server no longer accepts this sign-in.")
            case 403: throw TZProblem(403, "forbidden", "This account may not do that on the server.")
            case 404: throw TZProblem.missing
            default: throw TZProblem(502, "server_error", "The server answered with error \(response.statusCode).")
            }
        }
        return data
    }

    private func call(_ method: String, _ path: String, _ query: [(String, String?)], _ body: (Data, String)?) throws -> Any {
        let data = try raw(method, path, query, body)
        if String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return NSNull() }
        guard let parsed = tzParse(data) else {
            throw TZProblem(502, "server_error", "The server's answer was not data. Is the address complete?")
        }
        return parsed
    }
}
