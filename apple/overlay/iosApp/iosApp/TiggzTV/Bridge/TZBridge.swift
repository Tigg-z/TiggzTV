import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct TZReply {
    let status: Int
    let type: String
    let body: Data
}

private let tzTenYears = 315_360_000
private let tzEpoch = "1970-01-01T00:00:00Z"
private let tzCodeSeconds = 540

/// The one door to every Jellyfin and Plex server this device uses. The app
/// talks Silo to it; it talks to the server.
final class TZBridge: @unchecked Sendable {
    private let store: TZBridgeStore
    /// Sign-ins. Kept apart from `store` so the app can put them in the Keychain.
    private let secrets: TZBridgeStore
    let device: TZDevice
    let plexSite: String
    private let numbers = TZNumbers()
    private let lock = NSRecursiveLock()
    private var accounts: [String: TZRoutes] = [:]
    private var known: [String: TZServerKind]
    private var lookedAt = Date.distantPast

    init(store: TZBridgeStore, secrets: TZBridgeStore, device: TZDevice, plexSite: String = "https://plex.tv") {
        self.store = store
        self.secrets = secrets
        self.device = device
        self.plexSite = plexSite
        var map: [String: TZServerKind] = [:]
        for line in (store["servers"] ?? "").split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2, let kind = TZServerKind(rawValue: parts[0]) { map[parts[1]] = kind }
        }
        known = map
    }

    // MARK: Which server is which

    static func clean(_ base: String) -> String {
        var out = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while out.hasSuffix("/") { out.removeLast() }
        return out
    }

    private func plexBase(_ base: String) -> Bool {
        let host = URL(string: base)?.host?.lowercased()
        return base == plexSite || host == "plex.tv" || host == "app.plex.tv" || host == "www.plex.tv"
    }

    /// Looks at a typed address and remembers it when it is Jellyfin or Plex. Blocks.
    @discardableResult
    func learn(_ typed: String) -> TZServerKind? {
        let base = Self.clean(typed)
        if let kind = kind(of: base) { return kind }
        if plexBase(base) { return remember(base, .plex) }
        // Silo first: it can also answer as Jellyfin does, and it is better asked as itself.
        if isSilo(base) { return nil }
        guard let url = URL(string: base + "/System/Info/Public") else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? TZNet.run(request), response.statusCode == 200,
              let body = tzParse(data) as? TZObject, body.text("ProductName")?.contains("Jellyfin") == true else { return nil }
        return remember(base, .jellyfin)
    }

    private func isSilo(_ base: String) -> Bool {
        guard let url = URL(string: base + "/api/v2/system/info") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? TZNet.run(request), response.statusCode == 200 else { return false }
        return (tzParse(data) as? TZObject)?.int("api_major") != nil
    }

    private func remember(_ base: String, _ kind: TZServerKind) -> TZServerKind {
        lock.lock(); defer { lock.unlock() }
        known[base] = kind
        store["servers"] = known.map { "\($0.value.rawValue) \($0.key)" }.sorted().joined(separator: "\n")
        return kind
    }

    /// The address is a Silo server after all.
    func forget(_ typed: String) {
        lock.lock(); defer { lock.unlock() }
        guard known.removeValue(forKey: Self.clean(typed)) != nil else { return }
        store["servers"] = known.map { "\($0.value.rawValue) \($0.key)" }.sorted().joined(separator: "\n")
    }

    func kind(of base: String) -> TZServerKind? {
        lock.lock(); defer { lock.unlock() }
        return known[Self.clean(base)]
    }

    private func under(_ url: String, _ base: String) -> Bool {
        url == base || url.hasPrefix(base + "/") || url.hasPrefix(base + "?")
    }

    /// The saved server that a Silo call is meant for.
    private func api(_ url: URL) -> (base: String, kind: TZServerKind, path: [String])? {
        lock.lock(); let all = known; lock.unlock()
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.query = nil
        parts.fragment = nil
        let text = parts.string ?? ""
        for (base, kind) in all {
            let root = base + "/api/v2/"
            if text.hasPrefix(root) {
                let path = text.dropFirst(root.count).split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }
                return (base, kind, path)
            }
        }
        return nil
    }

    func answers(_ url: URL) -> Bool { api(url) != nil }

    /// True for a picture, film or subtitle of a Plex server, which must carry the sign-in.
    func signsMedia(_ url: URL) -> Bool { mediaHeaders(url) != nil }

    /// What a request to a bridged server's own files carries.
    func mediaHeaders(_ url: URL, token given: String? = nil) -> [String: String]? {
        lock.lock(); let all = known; lock.unlock()
        let text = url.absoluteString
        if let home = home(), under(text, home.address) { return TZPlex.headers(home.key, device) }
        for (base, kind) in all where under(text, base) {
            if text.hasPrefix(base + "/api/v2/") { return nil }
            let token = given ?? secrets["token|" + base]
            if kind == .jellyfin { return ["Authorization": TZJellyfin.authorization(token, device)] }
            return TZPlex.headers(token, device)
        }
        return nil
    }

    // MARK: Answering

    func handle(method: String, url: URL, headers: [String: String], body: Data?) -> TZReply? {
        guard let (base, kind, path) = api(url) else { return nil }
        var query: [String: [String]] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            query[item.name, default: []].append(item.value ?? "")
        }
        var lower: [String: String] = [:]
        for (name, value) in headers { lower[name.lowercased()] = value }
        let json = body.flatMap(tzParse) as? TZObject ?? [:]
        let ask = TZAsk(method: method.uppercased(), path: path, query: query, body: json, headers: lower)
        let token = lower["authorization"].flatMap { $0.hasPrefix("Bearer ") ? String($0.dropFirst(7)) : nil }
        do {
            let answer = try account(ask, base, kind, token) ?? signedIn(ask, base, kind, token)
            guard let answer else { return problem(404, "not_supported", "This server does not have this.") }
            guard let value = answer.body else { return TZReply(status: answer.status, type: "application/json", body: Data()) }
            return TZReply(status: answer.status, type: "application/json", body: tzData(value))
        } catch let failure as TZProblem {
            return problem(failure.status, failure.code, failure.message)
        } catch {
            if kind == .plex && plexBase(base) { moved() }
            return problem(503, "server_unreachable", "The server did not answer.")
        }
    }

    private func problem(_ status: Int, _ code: String, _ text: String) -> TZReply {
        TZReply(status: status, type: "application/problem+json", body: tzData(
            ["type": "https://silo.dev/problems/\(code)", "title": text, "status": status, "detail": text] as TZObject))
    }

    // MARK: Plex account

    private var plex: TZPlexAccount { TZPlexAccount(device: device, site: plexSite) }

    private struct Home { let id: String; let name: String; let address: String; let key: String; let local: Bool }

    private func home() -> Home? {
        guard let text = secrets["plex-home"], let o = tzParse(Data(text.utf8)) as? TZObject,
              let id = o.text("id"), let address = o.text("address"), let key = o.text("key") else { return nil }
        return Home(id: id, name: o.text("name") ?? "Plex", address: address, key: key, local: o.flag("local"))
    }

    private func keep(_ found: TZPlexHome) {
        secrets["plex-home"] = tzString(["id": found.id, "name": found.name, "address": found.address, "key": found.key, "local": found.local] as TZObject)
    }

    /// The server's new address when it no longer answers at the old one, such as after the person left home.
    /// Asked once a minute at most.
    private func moved() {
        lock.lock(); defer { lock.unlock() }
        guard -lookedAt.timeIntervalSinceNow > 60, let from = home(), let account = secrets["plex-account"] else { return }
        lookedAt = Date()
        guard let found = (try? plex.homes(account))?.first(where: { $0.id == from.id }) else { return }
        keep(found)
        if found.address != from.address { accounts.removeAll() }
    }

    /// Keeps a Plex account and its first server that answers, own servers first.
    private func adopt(_ account: String, _ base: String) throws -> TZSignedIn {
        guard let found = try plex.homes(account).first else { throw TZProblem(403, "forbidden", "No Plex server of this account answers now.") }
        secrets["plex-account"] = account
        keep(found)
        store[TZPlex.userPlace + base] = try plex.name(account)
        lock.lock(); accounts.removeAll(); lock.unlock()
        return try server(.plex, base, found.key).me(found.key)
    }

    // MARK: Sign-in and the few questions that come before one

    private func server(_ kind: TZServerKind, _ base: String, _ token: String?) throws -> TZMediaServer {
        switch kind {
        case .jellyfin: return TZJellyfin(base, device, token: { token })
        case .plex:
            if plexBase(base) {
                return TZPlex(base, device, store,
                              address: { [weak self] in self?.home()?.address ?? "" },
                              token: { token },
                              away: { [weak self] in self?.home()?.local == false })
            }
            return TZPlex(base, device, store, address: { base }, token: { token })
        case .silo: throw TZProblem(501, "not_supported", "This kind of server is not supported.")
        }
    }

    private func name(_ kind: TZServerKind, _ base: String, _ token: String?) throws -> String {
        if kind == .plex && plexBase(base) { return home()?.name ?? "Plex" }
        return try server(kind, base, token).name()
    }

    private func user(_ me: TZSignedIn) -> TZObject {
        ["id": me.userKey, "username": me.name, "email": "", "role": "user", "download_allowed": false]
    }

    private func pair(_ me: TZSignedIn, _ base: String) -> TZObject {
        secrets["token|" + base] = me.token
        return ["access_token": me.token, "refresh_token": me.token, "expires_in": tzTenYears, "user": user(me)]
    }

    private func poll(_ status: String) -> TZObject {
        ["status": status, "poll_after": 4, "profile_id": "", "profile_token": "", "temporary": false]
    }

    private func account(_ ask: TZAsk, _ base: String, _ kind: TZServerKind, _ token: String?) throws -> TZAnswer? {
        func ok(_ body: Any, _ status: Int = 200) -> TZAnswer { TZAnswer(status: status, body: body) }
        let onAccount = kind == .plex && plexBase(base)
        func me() throws -> TZSignedIn {
            guard let token else { throw TZProblem.signIn }
            return try server(kind, base, token).me(token)
        }
        switch ask.path.joined(separator: "/") {
        case "system/info":
            return ok(["server_version": "bridge", "api_major": 2, "contract_digest": "bridge", "server_name": try name(kind, base, token),
                       "links": ["openapi": "/api/v2/openapi.json", "capabilities": "/api/v2/capabilities"]] as TZObject)
        case "system/setup": return ok(["needs_setup": false])
        // Public in Silo and unknown here: a 401 would start the app's sign-in renewal.
        case "system/identity": throw TZProblem.missing
        case "theme/branding": return ok(["server_name": try name(kind, base, token)])
        case "auth/signup": return ask.method == "GET" ? ok(["enabled": false, "signup_enabled": false]) : nil
        case "auth/login":
            let login = ask.body.text("username") ?? "", password = ask.body.text("password") ?? ""
            if kind == .jellyfin {
                return ok(pair(try TZJellyfin(base, device, token: { nil }).signIn(login, password), base))
            }
            guard onAccount else { return nil }
            return ok(pair(try adopt(plex.signIn(login, password), base), base))
        case "auth/device/capability":
            guard kind == .jellyfin || onAccount else { return nil }
            let on = kind == .plex || TZJellyfin(base, device, token: { nil }).codeInUse()
            return ok(["revision": "bridge", "state": on ? "available" : "not_configured", "remote_playback_handoff": false,
                       "protocol_versions": [Int]()] as TZObject)
        case "auth/device/start":
            guard kind == .jellyfin || onAccount else { return nil }
            let secret: String, code: String
            if kind == .plex {
                (secret, code) = try plex.start()
            } else {
                guard let made = try TZJellyfin(base, device, token: { nil }).startCode() else { return nil }
                (secret, code) = made
            }
            let page = kind == .plex ? "\(plexSite)/link" : "\(base)/web/#/quickconnect"
            let expires = ISO8601DateFormatter().string(from: Date().addingTimeInterval(TimeInterval(tzCodeSeconds)))
            return ok(["device_code": secret, "user_code": code, "match_code": "", "verification_uri": page, "verification_uri_complete": page,
                       "expires_at": expires, "expires_in": tzCodeSeconds, "interval": 4,
                       "device_name": ask.body.text("device_name") ?? "", "device_platform": ask.body.text("device_platform") ?? ""] as TZObject, 201)
        case "auth/device/poll":
            guard kind == .jellyfin || onAccount, let secret = ask.body.text("device_code") else { return nil }
            let signed: TZSignedIn?
            do {
                if kind == .plex { signed = try plex.finish(secret).map { try adopt($0, base) } }
                else { signed = try TZJellyfin(base, device, token: { nil }).finishCode(secret) }
            } catch let failure as TZProblem where failure.status == 404 {
                return ok(poll("expired"))
            }
            guard let signed else { return ok(poll("pending")) }
            var out = poll("approved")
            out["tokens"] = pair(signed, base)
            return ok(out)
        case "auth/refresh":
            // These servers' sign-ins do not expire, so the same one goes back once it still works.
            guard let held = ask.body.text("refresh_token") else { throw TZProblem(401, "unauthorized", "Sign in again.") }
            do {
                return ok(pair(try server(kind, base, held).me(held), base))
            } catch let failure as TZProblem where failure.status == 401 {
                // Plex can give the account a new key to its server.
                guard onAccount, let account = secrets["plex-account"] else { throw failure }
                return ok(pair(try adopt(account, base), base))
            }
        case "auth/logout":
            if let token {
                if kind == .jellyfin { TZJellyfin(base, device, token: { token }).signOut() }
                lock.lock(); accounts["\(base)|\(token)"] = nil; lock.unlock()
            }
            secrets["token|" + base] = nil
            if onAccount {
                secrets["plex-home"] = nil
                secrets["plex-account"] = nil
            }
            return TZAnswer(status: 204, body: nil)
        case "account/me": return ok(user(try me()))
        case "profiles":
            guard ask.method == "GET" else { return nil }
            let who = try me()
            let row: TZObject = ["id": who.userKey, "name": who.name, "is_primary": true, "is_child": who.limited,
                                 "avatar": "", "has_pin": false, "preferred_metadata_language": "",
                                 "subtitle_language": "", "subtitle_mode": "auto", "show_forced_subtitles": true,
                                 "created_at": tzEpoch, "updated_at": tzEpoch]
            return ok(["max_profiles": 1, "items": [row]] as TZObject)
        default: return nil
        }
    }

    private func signedIn(_ ask: TZAsk, _ base: String, _ kind: TZServerKind, _ token: String?) throws -> TZAnswer? {
        guard let token else { throw TZProblem.signIn }
        if secrets["token|" + base] != token { secrets["token|" + base] = token }
        let key = "\(base)|\(token)"
        lock.lock()
        var routes = accounts[key]
        lock.unlock()
        if routes == nil {
            let server = try server(kind, base, token)
            // The server's id of the person, asked once and then remembered, so it is there offline.
            let place = "who|\(base)|\(TZNumbers().small(token))"
            var user = store[place]
            if user == nil {
                user = try server.me(token).userKey
                store[place] = user
            }
            lock.lock()
            routes = accounts[key] ?? TZRoutes(server, store, numbers, user: user ?? "")
            accounts[key] = routes
            lock.unlock()
        }
        return try routes?.answer(ask)
    }
}
