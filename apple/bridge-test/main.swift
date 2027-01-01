// Runs the bridge against a real Jellyfin or Plex test server and saves every
// answer, so the Mac build can check that the app can read them.
//   swift run tz <address> <user> <password> <folder for answers> [plex stand-in]
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class Memory: TZBridgeStore {
    private var map: [String: String] = [:]
    private let lock = NSLock()
    subscript(key: String) -> String? {
        get { lock.lock(); defer { lock.unlock() }; return map[key] }
        set { lock.lock(); defer { lock.unlock() }; map[key] = newValue }
    }
}

let args = CommandLine.arguments
let address = args[1], user = args[2], password = args[3], out = args[4]
let bridge = TZBridge(store: Memory(), secrets: Memory(), device: TZDevice(app: "TiggzTV", version: "1", name: "test", id: "tz-test"),
                      plexSite: args.count > 5 ? args[5] : "https://plex.tv")
var failures = 0
var token: String?

func check(_ what: String, _ ok: Bool, _ note: String = "") {
    print("\(ok ? "ok  " : "FAIL") \(what) \(note)")
    if !ok { failures += 1 }
}

@discardableResult
func call(_ name: String, _ method: String, _ path: String, _ body: Any? = nil, want: Int = 200) -> TZObject {
    var headers: [String: String] = [:]
    if let token { headers["Authorization"] = "Bearer " + token }
    let url = URL(string: address + "/api/v2/" + path)!
    guard let reply = bridge.handle(method: method, url: url, headers: headers, body: body.map(tzData)) else {
        check(name, false, "not a bridge address"); return [:]
    }
    check(name, reply.status == want, "\(method) \(path) -> \(reply.status)" + (reply.status == want ? "" : " " + String(decoding: reply.body, as: UTF8.self)))
    if !reply.body.isEmpty { try? reply.body.write(to: URL(fileURLWithPath: "\(out)/\(name).json")) }
    return tzParse(reply.body) as? TZObject ?? [:]
}

func fetch(_ what: String, _ address: String) {
    guard let url = URL(string: address) else { return check(what, false, "bad address") }
    var request = URLRequest(url: url)
    for (name, value) in bridge.mediaHeaders(url, token: token) ?? [:] { request.setValue(value, forHTTPHeaderField: name) }
    request.setValue("bytes=0-65535", forHTTPHeaderField: "Range")
    let answer = try? TZNet.run(request)
    check(what, (200 ..< 300).contains(answer?.1.statusCode ?? 0) && (answer?.0.count ?? 0) > 0,
          "\(answer?.1.statusCode ?? 0), \(answer?.0.count ?? 0) bytes, \(answer?.1.value(forHTTPHeaderField: "Content-Type") ?? "")")
    if address.contains("m3u8"), let text = answer.map({ String(decoding: $0.0, as: UTF8.self) }),
       let next = text.split(separator: "\n").first(where: { !$0.hasPrefix("#") && !$0.isEmpty }),
       let full = URL(string: String(next), relativeTo: url) {
        fetch(what + " > next", full.absoluteString)
    }
}

check("learn", bridge.learn(address) != nil, bridge.kind(of: address)?.rawValue ?? "unknown")
call("system-info", "GET", "system/info")
call("system-setup", "GET", "system/setup")
call("branding", "GET", "theme/branding")
call("bad-login", "POST", "auth/login", ["username": user, "password": "wrong"], want: 401)
let login = call("login", "POST", "auth/login", ["username": user, "password": password])
token = login.text("access_token")
call("refresh", "POST", "auth/refresh", ["refresh_token": token ?? ""])
call("account", "GET", "account/me")
call("profiles", "GET", "profiles")
let libraries = call("libraries", "GET", "user/libraries").list("items")
check("two libraries", libraries.count == 2, "\(libraries.count)")
call("home-capabilities", "GET", "home/capabilities")
call("home-layout", "GET", "home/layout")
let home = call("home-sections", "GET", "home/sections")
check("home has rows", !home.list("sections").isEmpty, "\(home.list("sections").map { $0.text("title") ?? "?" })")
for (i, library) in libraries.enumerated() {
    let id = library.text("id") ?? ""
    call("library-sections-\(i)", "GET", "library/\(id)/sections")
    call("library-collections-\(i)", "GET", "library/\(id)/collections")
    call("catalog-\(i)", "GET", "catalog?library_id=\(id)&limit=20&sort=title")
    call("letters-\(i)", "POST", "catalog/letters", ["library_id": id])
}
let all = call("catalog-all", "GET", "catalog?limit=50").list("items")
let film = all.first { $0.text("type") == "movie" }?.text("content_id") ?? ""
let series = all.first { $0.text("type") == "series" }?.text("content_id") ?? ""
print("film \(film), series \(series)")
call("search", "POST", "catalog/query", ["q": "bunny"])
call("query-genre", "POST", "catalog/query", ["match": "all", "groups": [["match": "all", "rules": [["field": "genre", "op": "is", "value": "Animation"]]]]])
call("filters", "GET", "catalog/filters")
let detail = call("film", "GET", "catalog/items/\(film)")
call("film-versions", "GET", "catalog/items/\(film)/versions")
call("series", "GET", "catalog/items/\(series)")
let seasons = call("seasons", "GET", "catalog/series/\(series)/seasons").list("items")
check("one season", seasons.count == 1)
let episodes = call("episodes", "GET", "catalog/series/\(series)/seasons/1/episodes").list("items")
check("three episodes", episodes.count == 3, "\(episodes.count)")
let episode = episodes.first?.text("content_id") ?? ""
call("episode", "GET", "catalog/items/\(episode)")
call("batch", "POST", "catalog/items/batch", ["ids": [film, series, "movie-tmdb-1"]])
call("similar", "GET", "recommendations/similar/\(film)")
call("discover", "GET", "recommendations/discover")
call("watch", "GET", "watch/\(film)")
call("playback-capabilities", "GET", "playback/capabilities")
call("watchlist-add", "PUT", "watchlist/\(film)", want: 204)
call("watchlist-get", "GET", "watchlist/\(film)")
call("watchlist-catalog", "GET", "catalog?source=watchlist")
call("favorite-add", "PUT", "favorites/\(film)", want: 204)
call("favorite-get", "GET", "favorites/\(film)")
call("favorites-catalog", "GET", "catalog?source=favorites")
call("watched", "PUT", "watched/\(episode)", want: 204)
call("history", "GET", "history")
call("unwatched", "DELETE", "watched/\(episode)", want: 204)
call("contract-capabilities", "GET", "settings/contract/capabilities")
call("setting-save", "PUT", "settings/values/test.key?scope=profile", ["value": "on"])
let settings = call("settings-read", "GET", "settings/values/effective?keys=test.key")
check("setting kept", settings.list("items").first?.text("value") == "on")
call("unknown", "GET", "nothing/here", want: 404)

if let art = home.list("sections").flatMap({ $0.list("items") }).compactMap({ $0.text("poster_url") }).first { fetch("poster", art) }
else { check("poster", false, "no poster address") }

// What an iPhone says it can play: MP4 with H.264 or HEVC as it is; anything else by HLS.
func capabilities(_ containers: [String]) -> TZObject {
    ["file_id": Int(detail.list("versions").first?.text("file_id") ?? "") ?? 0, "audio_track_index": 0,
     "client_capabilities": ["codecs_video": ["h264", "hevc"], "codecs_audio": ["aac", "ac3", "eac3"], "containers": containers],
     "client_playback_context": ["deliveries": [
        "original_http": ["enabled": true, "containers": containers, "audio_decode_codecs": ["aac"]],
        "hls": ["video_codecs": ["h264", "hevc"], "audio_decode_codecs": ["aac"]]]]]
}
for (name, containers) in [("direct", ["mp4", "mov"]), ("converted", ["mov"])] {
    var body = capabilities(containers)
    body["subtitle_track_index"] = detail.list("versions").first?.list("subtitle_tracks").isEmpty == false ? 0 : nil
    let start = call("start-\(name)", "POST", "playback/start", body, want: 201)
    let plan = start.obj("playback_plan")
    let stream = plan?.obj("stream")?.text("url") ?? ""
    print("     \(plan?.text("delivery") ?? "no plan") \(stream)")
    fetch("\(name) stream", stream)
    if let subtitle = plan?.obj("subtitle")?.obj("artifact")?.text("url") { fetch("\(name) subtitle", subtitle) }
    let session = start.text("session_id") ?? ""
    check("\(name) session name is a UUID", UUID(uuidString: session)?.uuidString.lowercased() == session, session)
    call("progress-\(name)", "POST", "playback/\(session)/progress", ["sequence": 1, "position": 350.0, "is_paused": false])
    call("progress2-\(name)", "POST", "playback/\(session)/progress", ["sequence": 2, "position": 100.0, "is_paused": false])
    call("stop-\(name)", "DELETE", "playback/\(session)", ["position": 100.0, "stop_id": "s"])
}
Thread.sleep(forTimeInterval: 2)
let resume = call("progress-list", "GET", "progress")
check("place kept", !resume.list("items").isEmpty, "\(resume.list("items").map { $0.number("position_seconds") ?? 0 })")
call("home-after", "GET", "home/sections")
call("dismiss", "DELETE", "home/dismissals/continue_watching/\(film)", want: 204)
call("logout", "POST", "auth/logout", want: 204)
print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
