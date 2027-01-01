import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Plex Media Server. Plex keeps favourites on its website and not on the
/// server, so here they stay on this device, as the watchlist does.
final class TZPlex: TZMediaServer {
    /// The account's id and name, kept at sign-in.
    static let userPlace = "plex-user|"

    let base: String
    private let device: TZDevice
    private let store: TZBridgeStore
    private let address: () -> String
    private let token: () -> String?
    /// True when the server is reached over the internet and not on the home network.
    private let away: () -> Bool
    private let seriesIds = TZLocked([String: TZIds]())

    private static let guids = ("includeGuids", "1" as String?)
    private static let library = ("identifier", "com.plexapp.plugins.library" as String?)

    /// `base` is the address the app knows; `address` is where the server answers now.
    init(_ base: String, _ device: TZDevice, _ store: TZBridgeStore, address: @escaping () -> String,
         token: @escaping () -> String?, away: @escaping () -> Bool = { false }) {
        self.base = base; self.device = device; self.store = store; self.address = address; self.token = token; self.away = away
    }

    /// Away from home, Plex decides who may watch (a Plex Pass or a Remote Watch Pass). That rule is in Plex's own
    /// streaming route, so there the file is never fetched directly.
    var servesFiles: Bool { !away() }

    static func headers(_ token: String?, _ device: TZDevice) -> [String: String] {
        var out = [
            "X-Plex-Client-Identifier": device.id, "X-Plex-Product": device.app, "X-Plex-Version": device.version,
            "X-Plex-Platform": "iOS",
            "X-Plex-Device-Name": String(device.name.unicodeScalars.filter { (32 ... 126).contains($0.value) }),
        ]
        if let token { out["X-Plex-Token"] = token }
        return out
    }

    private var http: TZHTTP { TZHTTP(base: address()) { [device, token] in Self.headers(token(), device) } }

    private func box(_ path: String, _ query: [(String, String?)] = []) throws -> TZObject {
        (try http.get(path, query) as? TZObject)?.obj("MediaContainer") ?? [:]
    }

    private func metadata(_ path: String, _ query: [(String, String?)] = []) throws -> [TZObject] { try box(path, query).list("Metadata") }

    func name() throws -> String { try box("/").text("friendlyName") ?? "Plex" }

    /// The server says only whether the sign-in still works; the name came from plex.tv with the sign-in.
    func me(_ token: String) throws -> TZSignedIn {
        _ = try box("/")
        let saved = (store[Self.userPlace + base] ?? "").split(separator: "|", maxSplits: 1).map(String.init)
        return TZSignedIn(token: token, userKey: saved.count == 2 ? saved[0] : "plex", name: saved.count == 2 ? saved[1] : "Plex")
    }

    func libraries() throws -> [TZLibrary] {
        try box("/library/sections").list("Directory").compactMap { row in
            let type: String
            switch row.text("type") {
            case "movie": type = "movies"
            case "show": type = "series"
            default: return nil
            }
            guard let key = row.text("key") else { return nil }
            return TZLibrary(key: key, name: row.text("title") ?? "", type: type, poster: nil)
        }
    }

    private static func plexType(_ kind: TZKind) -> String {
        switch kind {
        case .movie: return "1"
        case .series: return "2"
        case .season: return "3"
        case .episode: return "4"
        }
    }

    func list(_ q: TZListQuery) throws -> TZListing {
        if let parent = q.parent {
            let all = try titles(metadata("/library/collections/\(parent)/children", [Self.guids]))
            return TZListing(items: Array(all.dropFirst(q.offset).prefix(q.limit)), total: all.count)
        }
        if q.favorite {
            let all = try byKeys(favorites()).filter { q.kinds.contains($0.kind) && (q.watched == nil || $0.played == q.watched) }
            return TZListing(items: Array(all.dropFirst(q.offset).prefix(q.limit)), total: all.count)
        }
        let kinds = q.kinds.sorted { $0.rawValue < $1.rawValue }
        // Plex lists one kind at a time. For more, each list is read as far as this page and then they are put together.
        if kinds.count == 1 { return try page(q, kinds[0], q.offset, q.limit) }
        let parts = tzEach(kinds) { try self.page(q, $0, 0, q.offset + q.limit) }.compactMap { $0 }
        if parts.isEmpty && !kinds.isEmpty { return try page(q, kinds[0], q.offset, q.limit) }
        var all = parts.flatMap(\.items)
        if q.sort == "random" { all.shuffle() }
        else { all.sort { q.descending ? Self.before($1, $0, q.sort) : Self.before($0, $1, q.sort) } }
        return TZListing(items: Array(all.dropFirst(q.offset).prefix(q.limit)), total: parts.reduce(0) { $0 + $1.total })
    }

    private static func before(_ a: TZTitle, _ b: TZTitle, _ sort: String) -> Bool {
        func name(_ t: TZTitle) -> String {
            var n = t.name.lowercased()
            for article in ["the ", "a "] where n.hasPrefix(article) { n.removeFirst(article.count) }
            return n
        }
        switch sort {
        case "added_at", "latest_episode_added": return (a.added ?? "") < (b.added ?? "")
        case "release_date", "last_air_date": return (a.released ?? "") < (b.released ?? "")
        case "year": return a.year < b.year
        case "content_rating": return (a.contentRating ?? "") < (b.contentRating ?? "")
        case "runtime": return a.seconds < b.seconds
        case "rating_imdb", "rating_tmdb": return (a.rating ?? 0) < (b.rating ?? 0)
        case "rating_rt_critic", "rating_rt_audience": return (a.criticRating ?? 0) < (b.criticRating ?? 0)
        case "date_viewed", "progress": return (a.lastPlayed ?? "") < (b.lastPlayed ?? "")
        default: return name(a) < name(b)
        }
    }

    private static func sortOf(_ sort: String) -> String {
        switch sort {
        case "added_at", "latest_episode_added": return "addedAt"
        case "release_date", "last_air_date": return "originallyAvailableAt"
        case "year": return "year"
        case "content_rating": return "contentRating"
        case "runtime": return "duration"
        case "rating_imdb", "rating_tmdb": return "audienceRating"
        case "rating_rt_critic", "rating_rt_audience": return "rating"
        case "date_viewed", "progress": return "lastViewedAt"
        case "plays": return "viewCount"
        default: return "titleSort"
        }
    }

    private func page(_ q: TZListQuery, _ kind: TZKind, _ offset: Int, _ limit: Int) throws -> TZListing {
        let body = try box(q.library.map { "/library/sections/\($0)/all" } ?? "/library/all", [
            ("type", Self.plexType(kind)),
            Self.guids,
            ("actor", q.person.map { String($0.prefix { $0 != "~" }) }),
            ("title", q.search),
            ("title<", q.prefix),
            ("genre", q.genres.isEmpty ? nil : q.genres.joined(separator: ",")),
            ("contentRating", q.contentRatings.isEmpty ? nil : q.contentRatings.joined(separator: ",")),
            ("year>", q.years.map { String($0.lowerBound) }),
            ("year<", q.years.map { String($0.upperBound) }),
            (kind == .series ? "unwatchedLeaves" : "unwatched", q.watched.map { $0 ? "0" : "1" }),
            ("inProgress", q.inProgress ? "1" : nil),
            ("audienceRating>", q.minRating.map { String($0) }),
            ("rating>", q.minCritic.map { String(Double($0) / 10) }),
            ("sort", q.sort == "random" ? "random" : "\(Self.sortOf(q.sort)):\(q.descending ? "desc" : "asc")"),
            ("X-Plex-Container-Start", String(offset)),
            ("X-Plex-Container-Size", String(limit)),
        ])
        let items = try titles(body.list("Metadata"))
        return TZListing(items: items, total: body.int("totalSize") ?? items.count)
    }

    func byKeys(_ keys: [String]) throws -> [TZTitle] {
        try keys.tzDistinct { $0 }.tzChunks(100).flatMap { some -> [TZTitle] in
            do { return try titles(metadata("/library/metadata/\(some.joined(separator: ","))", [Self.guids])) }
            catch let problem as TZProblem where problem.status == 404 { return [] }
        }
    }

    func detail(_ key: String) throws -> TZTitle? {
        let rows = try metadata("/library/metadata/\(key)", [Self.guids, ("includeMarkers", "1"), ("includeChapters", "1")])
        guard let item = rows.first, var title = try titles([item]).first else { return nil }
        title.tagline = item.text("tagline")
        title.originalTitle = item.text("originalTitle")
        title.people = credits(item, "Role", "Actor") + credits(item, "Director", "Director") + credits(item, "Writer", "Writer")
        title.versions = title.kind == .movie || title.kind == .episode ? versions(item, key) : []
        for marker in item.list("Marker") {
            guard let kind = marker.text("type"), kind == "intro" || kind == "credits" else { continue }
            let from = Double(marker.long("startTimeOffset") ?? 0) / 1000, to = Double(marker.long("endTimeOffset") ?? 0) / 1000
            if to > from { title.markers[kind] = (from, to) }
        }
        return title
    }

    func seasons(_ series: String) throws -> [TZTitle] { try titles(metadata("/library/metadata/\(series)/children", [Self.guids])) }

    func episodes(_ series: String, _ season: Int?) throws -> [TZTitle] {
        try titles(metadata("/library/metadata/\(series)/allLeaves", [Self.guids])).filter { season == nil || $0.season == season }
    }

    /// Plex keeps one row for a title in progress and for the next episode.
    private func continued() throws -> [TZTitle] { try titles(metadata("/hubs/continueWatching/items", [Self.guids])) }

    func resume(_ limit: Int) throws -> [TZTitle] { Array(try continued().filter { $0.position > 0 }.prefix(limit)) }
    func nextUp(_ limit: Int) throws -> [TZTitle] { Array(try continued().filter { $0.position <= 0 && $0.kind == .episode }.prefix(limit)) }

    func latest(_ library: String, _ limit: Int) throws -> [TZTitle] {
        let shows = try libraries().first { $0.key == library }?.type == "series"
        return try titles(metadata("/library/sections/\(library)/all", [
            ("type", Self.plexType(shows ? .series : .movie)), Self.guids, ("sort", shows ? "episode.addedAt:desc" : "addedAt:desc"),
            ("X-Plex-Container-Start", "0"), ("X-Plex-Container-Size", String(limit)),
        ]))
    }

    func similar(_ key: String, _ limit: Int) throws -> [TZTitle] {
        let known = (try? titles(metadata("/library/metadata/\(key)/similar", [Self.guids, ("count", String(limit))]))) ?? []
        if !known.isEmpty { return Array(known.prefix(limit)) }
        // Without Plex's own list: well-rated titles of the same first kinds.
        guard let title = try byKeys([key]).first, !title.genres.isEmpty else { return [] }
        var query = TZListQuery()
        query.kinds = [title.kind]; query.genres = [title.genres[0]]; query.sort = "rating_imdb"; query.descending = true; query.limit = limit + 1
        return Array(try list(query).items.filter { $0.key != key }.prefix(limit))
    }

    func genres(_ library: String?) throws -> ([String], [String]) {
        let from = try library.map { [$0] } ?? libraries().map(\.key)
        func read(_ what: String) -> [String] {
            tzEach(from) { try self.box("/library/sections/\($0)/\(what)").list("Directory").compactMap { $0.text("title") } }
                .compactMap { $0 }.flatMap { $0 }.filter { $0 != "None" }.tzDistinct { $0 }.sorted()
        }
        return (read("genre"), read("contentRating"))
    }

    /// A person's key is Plex's number and the name, because Plex has no page for a person.
    func person(_ key: String) throws -> TZPerson? {
        guard let cut = key.firstIndex(of: "~"), key.index(after: cut) < key.endIndex else { return nil }
        return TZPerson(key: key, name: String(key[key.index(after: cut)...]), bio: nil, born: nil, died: nil, birthplace: nil, photo: nil, ids: TZIds())
    }

    func people(_ search: String, _ limit: Int) throws -> [TZPerson] {
        let found = try box("/hubs/search", [("query", search), ("limit", String(limit))]).list("Hub")
            .filter { $0.text("type") == "actor" }.flatMap { $0.list("Directory") }
            .compactMap { row -> TZPerson? in
                guard let name = row.text("tag"), let id = row.text("id") else { return nil }
                return TZPerson(key: "\(id)~\(name)", name: name, bio: nil, born: nil, died: nil, birthplace: nil, photo: row.text("thumb"), ids: TZIds())
            }
        return Array(found.tzDistinct { $0.name }.prefix(limit))
    }

    func collections() throws -> [TZCollection] {
        try metadata("/library/all", [("type", "18"), ("sort", "titleSort")]).compactMap { set in
            guard let key = set.text("ratingKey") else { return nil }
            return TZCollection(key: key, name: set.text("title") ?? "", poster: picture(set.text("thumb")), count: set.int("childCount") ?? 0)
        }
    }

    func index() throws -> [TZTitle] {
        try [TZKind.movie, .series].flatMap { kind -> [TZTitle] in
            var all: [TZObject] = []
            while true {
                let page = try metadata("/library/all", [
                    ("type", Self.plexType(kind)), Self.guids, ("excludeElements", "Media,Genre,Country,Director,Writer,Role,Image"),
                    ("excludeFields", "summary,tagline"), ("X-Plex-Container-Start", String(all.count)), ("X-Plex-Container-Size", "2000"),
                ])
                all += page
                if page.count < 2000 { break }
            }
            return try titles(all)
        }
    }

    // MARK: The viewer's marks

    func setWatched(_ key: String, _ watched: Bool) throws {
        try http.tell("GET", "/:/" + (watched ? "scrobble" : "unscrobble"), [("key", key), Self.library])
    }

    func setPosition(_ key: String, _ seconds: Double) throws {
        if seconds <= 0 { try setWatched(key, false) }
        else { try http.tell("GET", "/:/progress", [("key", key), Self.library, ("time", millis(seconds)), ("state", "stopped")]) }
    }

    private func favorites() -> [String] { (store["favorites|" + base] ?? "").split(separator: "\n").map(String.init) }

    func setFavorite(_ key: String, _ favorite: Bool) throws {
        let kept = favorites().filter { $0 != key }
        store["favorites|" + base] = (favorite ? [key] + kept : kept).joined(separator: "\n")
    }

    // MARK: Playing

    func fileUrl(_ version: TZVersion) -> String { address() + (version.part ?? "") }

    /// Only a subtitle beside the film has an address; one in the file is read by the player from the file.
    func subtitleUrl(_ version: TZVersion, _ track: TZTrack) -> String? {
        guard let key = track.key, track.external, ["srt", "ass", "ssa", "vtt"].contains(track.codec) else { return nil }
        return address() + "/library/streams/\(key)"
    }

    func subtitleFormat(_ track: TZTrack) -> String { track.codec == "ssa" ? "ass" : track.codec }

    func hls(_ ask: TZStreamAsk) throws -> TZStream {
        let version = ask.version
        let burn = ask.burnIn.flatMap { version.subtitles[tzAt: $0]?.key }
        // Plex takes the sound and the subtitle from the file's own choice, not from the address.
        let pieces = (version.part ?? "").split(separator: "/", omittingEmptySubsequences: false)
        if pieces.count > 3 {
            try http.tell("PUT", "/library/parts/\(pieces[3])", [("audioStreamID", version.audio[tzAt: ask.audio]?.key),
                ("subtitleStreamID", burn ?? "0"), ("allParts", "1")])
        }
        var video = ask.copyVideo ? ask.videoCodecs.filter { $0 == "h264" || $0 == "hevc" } : []
        if video.isEmpty { video = ["h264"] }
        var sound = ask.audioCodecs.filter { ["aac", "ac3", "eac3", "mp3"].contains($0) }
        if sound.isEmpty { sound = ["aac"] }
        let target = "add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts"
            + "&videoCodec=\(video.joined(separator: ","))&audioCodec=\(sound.joined(separator: ","))&replace=true)"
        let query: [(String, String?)] = [
            ("path", "/library/metadata/\(version.titleKey)"), ("mediaIndex", String(version.place)), ("partIndex", "0"), ("protocol", "hls"),
            ("session", ask.session), ("X-Plex-Session-Identifier", ask.session), ("hasMDE", "1"), ("location", "wan"), ("copyts", "1"),
            ("directPlay", "0"), ("directStream", ask.copyVideo ? "1" : "0"), ("directStreamAudio", "1"),
            ("maxVideoBitrate", (ask.maxKbps ?? (ask.copyVideo ? nil : 20_000)).map(String.init)),
            ("videoResolution", ask.maxHeight.map { "\($0 * 16 / 9 / 2 * 2)x\($0)" }), ("videoQuality", "100"),
            ("subtitles", burn != nil ? "burn" : "none"), ("X-Plex-Client-Profile-Name", "Generic"), ("X-Plex-Client-Profile-Extra", target),
            ("X-Plex-Client-Identifier", device.id), ("X-Plex-Product", device.app), ("X-Plex-Platform", "iOS"),
        ]
        let decision: TZObject
        do {
            decision = try box("/video/:/transcode/universal/decision", query)
        } catch let problem as TZProblem where away() && (problem.status == 401 || problem.status == 403) {
            throw TZProblem(403, "forbidden", "Plex does not allow this away from home. It can ask for a Plex Pass or a Remote Watch Pass.")
        }
        if (decision.int("generalDecisionCode") ?? 1000) >= 2000 {
            throw TZProblem(502, "playback_unavailable", (decision.text("generalDecisionText") ?? "The server cannot convert this file.")
                + (away() ? " Away from home, Plex can ask for a Plex Pass or a Remote Watch Pass." : ""))
        }
        let copies = decision.list("Metadata").first?.list("Media").first?.list("Part").first?.list("Stream")
            .first { $0.int("streamType") == 1 }?.text("decision") == "copy"
        return TZStream(url: tzAddress(address(), "/video/:/transcode/universal/start.m3u8", query), copiesVideo: copies)
    }

    func report(_ event: TZPlayEvent, _ version: TZVersion, _ session: String, _ seconds: Double, _ paused: Bool, _ converted: Bool, _ audio: Int) throws {
        try http.tell("GET", "/:/timeline", [
            ("ratingKey", version.titleKey), ("key", "/library/metadata/\(version.titleKey)"), Self.library,
            ("state", event == .stop ? "stopped" : paused ? "paused" : "playing"),
            ("time", millis(seconds)), ("duration", millis(version.seconds)), ("X-Plex-Session-Identifier", session),
        ])
        if event == .stop && converted { try? endConversion(session) }
    }

    func endConversion(_ session: String) throws { try http.tell("GET", "/video/:/transcode/universal/stop", [("session", session)]) }

    // MARK: Reading Plex's items

    private func seriesKey(_ o: TZObject) -> String? {
        switch o.text("type") {
        case "episode": return o.text("grandparentRatingKey")
        case "season": return o.text("parentRatingKey")
        default: return nil
        }
    }

    /// Episodes and seasons name their series but not its provider ids, so those are fetched once for each series.
    private func titles(_ rows: [TZObject]) throws -> [TZTitle] {
        let unknown = rows.compactMap(seriesKey).tzDistinct { $0 }.filter { id in seriesIds.with { $0[id] == nil } }
        for some in unknown.tzChunks(100) {
            for series in try metadata("/library/metadata/\(some.joined(separator: ","))", [Self.guids]) {
                if let id = series.text("ratingKey") { let found = providers(series); seriesIds.with { $0[id] = found } }
            }
        }
        let liked = Set(favorites())
        return rows.compactMap { title($0, liked) }
    }

    private func title(_ o: TZObject, _ liked: Set<String>) -> TZTitle? {
        guard let key = o.text("ratingKey") else { return nil }
        let kind: TZKind
        switch o.text("type") {
        case "movie": kind = .movie
        case "show": kind = .series
        case "season": kind = .season
        case "episode": kind = .episode
        default: return nil
        }
        let series = seriesKey(o)
        let ids = providers(o)
        if kind == .series { seriesIds.with { $0[key] = ids } }
        let leaves = o.int("leafCount"), seen = o.int("viewedLeafCount")
        let seriesPoster = picture(o.text("grandparentThumb") ?? (kind == .season ? o.text("parentThumb") : nil))
        let thumb = picture(o.text("thumb"))
        let backdrop = picture(o.text("art") ?? o.text("grandparentArt"))

        var t = TZTitle(key: key, kind: kind, name: o.text("title") ?? "")
        t.ids = ids
        t.seriesKey = series
        t.seriesName = o.text("grandparentTitle") ?? (kind == .season ? o.text("parentTitle") : nil)
        t.seriesIds = series.flatMap { id in seriesIds.with { $0[id] } } ?? TZIds()
        t.season = kind == .season ? o.int("index") : o.int("parentIndex")
        t.episode = kind == .episode ? o.int("index") : nil
        t.year = o.int("year") ?? 0
        t.overview = o.text("summary")
        t.genres = o.list("Genre").compactMap { $0.text("tag") }
        t.studios = o.text("studio").map { [$0] } ?? []
        t.contentRating = o.text("contentRating")
        t.rating = (o.text("audienceRatingImage") ?? "").hasPrefix("rottentomatoes") ? nil : o.number("audienceRating")
        t.criticRating = (o.text("ratingImage") ?? "").hasPrefix("rottentomatoes") ? o.number("rating").map { Int($0 * 10) } : nil
        t.seconds = Double(o.long("duration") ?? 0) / 1000
        t.released = o.text("originallyAvailableAt").map { String($0.prefix(10)) }
        t.added = moment(o, "addedAt")
        t.poster = kind == .episode ? seriesPoster : thumb ?? seriesPoster
        t.backdrop = backdrop
        t.logo = o.list("Image").first { $0.text("type") == "clearLogo" }.flatMap { picture($0.text("url")) }
        t.still = kind == .episode ? thumb : nil
        t.seriesPoster = seriesPoster
        t.seriesBackdrop = series != nil ? backdrop : nil
        if let leaves { t.played = leaves > 0 && (seen ?? 0) >= leaves } else { t.played = (o.int("viewCount") ?? 0) > 0 }
        t.position = Double(o.long("viewOffset") ?? 0) / 1000
        t.lastPlayed = moment(o, "lastViewedAt")
        t.favorite = liked.contains(key)
        t.unplayed = leaves.map { $0 - (seen ?? 0) }
        t.seasons = kind == .series ? o.int("childCount") : nil
        t.episodes = leaves
        return t
    }

    private func versions(_ item: TZObject, _ titleKey: String) -> [TZVersion] {
        item.list("Media").enumerated().compactMap { place, media in
            guard let part = media.list("Part").first, let key = media.text("id") else { return nil }
            let streams = part.list("Stream")
            let video = streams.first { $0.int("streamType") == 1 }
            let file = part.text("file")
            var v = TZVersion(titleKey: titleKey, key: key, name: tzFileName(file), path: file,
                              container: tzContainer(part.text("container") ?? media.text("container"), file))
            v.size = part.long("size") ?? 0
            v.seconds = Double(part.long("duration") ?? media.long("duration") ?? item.long("duration") ?? 0) / 1000
            v.kbps = media.int("bitrate") ?? 0
            v.video = (video?.text("codec") ?? media.text("videoCodec")).map(tzVideoCodec)
            v.width = video?.int("width") ?? media.int("width") ?? 0
            v.height = video?.int("height") ?? media.int("height") ?? 0
            v.fps = video?.number("frameRate")
            v.bitDepth = video?.int("bitDepth")
            v.profile = video?.text("profile")
            v.level = video?.text("level")
            if let video {
                if video.flag("DOVIPresent") { v.range = "dolby_vision" }
                else if video.text("colorTrc") == "smpte2084" { v.range = "hdr10" }
                else if video.text("colorTrc") == "arib-std-b67" { v.range = "hlg" }
            }
            v.dolbyProfile = video?.int("DOVIProfile")
            v.hasBaseLayer = (video?.int("DOVIBLCompatID") ?? 0) > 0
            v.audio = streams.filter { $0.int("streamType") == 2 }.map(track)
            v.subtitles = streams.filter { $0.int("streamType") == 3 }.map(track)
            v.chapters = item.list("Chapter").map { ($0.text("tag") ?? "", Double($0.long("startTimeOffset") ?? 0) / 1000) }
            v.part = part.text("key")
            v.place = place
            return v
        }
    }

    private func track(_ o: TZObject) -> TZTrack {
        var t = TZTrack(stream: o.int("index") ?? -1, codec: tzTrackCodec(o.text("codec")))
        t.language = o.text("languageCode") ?? o.text("languageTag")
        t.title = o.text("title")
        t.isDefault = o.flag("default")
        t.forced = o.flag("forced")
        t.hearingImpaired = o.flag("hearingImpaired")
        t.external = o.text("key") != nil
        t.channels = o.int("channels")
        t.layout = o.text("audioChannelLayout")
        t.bitrate = o.int("bitrate")
        t.sampleRate = o.int("samplingRate")
        t.key = o.text("id")
        return t
    }

    private func credits(_ item: TZObject, _ list: String, _ job: String) -> [TZCredit] {
        item.list(list).compactMap { row in
            guard let name = row.text("tag"), let id = row.text("id") else { return nil }
            return TZCredit(key: "\(id)~\(name)", name: name, role: row.text("role"), job: job, photo: row.text("thumb"))
        }
    }

    /// Newer libraries name every provider; an older one only its own, inside the title's guid.
    private func providers(_ o: TZObject) -> TZIds {
        var named: [String: String] = [:]
        for id in o.list("Guid").compactMap({ $0.text("id") }) {
            let parts = id.components(separatedBy: "://")
            if parts.count == 2 { named[parts[0]] = parts[1] }
        }
        if !named.isEmpty { return TZIds.of(named["tmdb"], named["imdb"], named["tvdb"]) }
        let parts = (o.text("guid") ?? "").components(separatedBy: "://")
        guard parts.count == 2 else { return TZIds() }
        let id = String(parts[1].prefix { $0 != "?" && $0 != "/" })
        switch parts[0].split(separator: ".").last.map(String.init) {
        case "imdb": return TZIds.of(nil, id, nil)
        case "themoviedb": return TZIds.of(id, nil, nil)
        case "thetvdb": return TZIds.of(nil, nil, id)
        default: return TZIds()
        }
    }

    private func moment(_ o: TZObject, _ name: String) -> String? {
        o.long(name).map { ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: TimeInterval($0))) }
    }

    /// The server makes the picture fit in a box; a very high box leaves the width to decide.
    private func picture(_ path: String?) -> String? {
        guard let path else { return nil }
        if path.hasPrefix("http") { return path }
        return tzAddress(address(), "/photo/:/transcode", [("width", "WIDTH"), ("height", "WIDTH0"), ("minSize", "0"), ("upscale", "0"), ("url", path)])
            .replacingOccurrences(of: "WIDTH", with: "{w}")
    }

    private func millis(_ seconds: Double) -> String { String(max(Int(seconds * 1000), 0)) }
}

/// One Plex server the account may use. `local` is true when `address` is on the same network as this device.
struct TZPlexHome { let id: String; let name: String; let address: String; let key: String; let owned: Bool; let local: Bool }

/// Sign-in with a Plex account. Plex keeps accounts on plex.tv.
struct TZPlexAccount {
    let device: TZDevice
    var site = "https://plex.tv"

    private func http(_ token: String? = nil) -> TZHTTP { TZHTTP(base: site) { [device] in TZPlex.headers(token, device) } }

    func start() throws -> (id: String, code: String) {
        let pin = try http().send("POST", "/api/v2/pins") as? TZObject ?? [:]
        guard let id = pin.text("id"), let code = pin.text("code") else { throw TZProblem(502, "server_error", "Plex gave no code.") }
        return (id, code)
    }

    /// The account's sign-in once the code was typed at plex.tv/link; nil while it waits. A code that is gone gives 404.
    func finish(_ id: String) throws -> String? { (try http().get("/api/v2/pins/\(tzEncode(id))") as? TZObject)?.text("authToken") }

    /// With two-step sign-in, Plex wants the 6-digit code right after the password.
    func signIn(_ login: String, _ password: String) throws -> String {
        do {
            let answer = try http().form("/api/v2/users/signin", [("login", login), ("password", password), ("rememberMe", "true")])
            guard let token = (answer as? TZObject)?.text("authToken") else { throw TZProblem(502, "server_error", "Plex gave no sign-in.") }
            return token
        } catch let problem as TZProblem where problem.status == 401 {
            throw TZProblem(401, "invalid_credentials", "The email or the password is wrong. With two-step sign-in, type the 6-digit code right after the password.")
        }
    }

    /// The account's id and name, joined as the bridge's sign-in wants them.
    func name(_ account: String) throws -> String {
        let user = try http(account).get("/api/v2/user") as? TZObject ?? [:]
        return "\(user.text("id") ?? "plex")|\(user.text("friendlyName") ?? user.text("title") ?? user.text("username") ?? "Plex")"
    }

    /// The account's servers, own servers first, each at the first of its addresses that answers.
    func homes(_ account: String) throws -> [TZPlexHome] {
        let rows = try http(account).get("/api/v2/resources", [("includeHttps", "1"), ("includeRelay", "1"), ("includeIPv6", "1")]) as? [Any]
        let servers = (rows ?? []).compactMap { $0 as? TZObject }
            .filter { ($0.text("provides") ?? "").split(separator: ",").contains("server") }
        let found = tzEach(servers) { server -> TZPlexHome? in
            guard let key = server.text("accessToken"), let id = server.text("clientIdentifier") else { return nil }
            // At home first, then over the internet, and Plex's own relay last: it is slow. An address
            // without encryption only when there is no other.
            let rank: (TZObject) -> Int = { way in
                ((way.text("uri") ?? "").hasPrefix("https://") ? 0 : 10) + (way.flag("relay") ? 2 : way.flag("local") ? 0 : 1)
            }
            let ways = server.list("connections").sorted { rank($0) < rank($1) }
            let answers = tzEach(ways) { way -> TZObject? in
                guard let uri = way.text("uri"), self.reaches(uri, key) else { return nil }
                return way
            }
            guard let way = answers.compactMap({ $0 }).first, let uri = way.text("uri") else { return nil }
            return TZPlexHome(id: id, name: server.text("name") ?? "Plex", address: uri.hasSuffix("/") ? String(uri.dropLast()) : uri,
                              key: key, owned: server.flag("owned"), local: way.flag("local"))
        }.compactMap { $0 }
        return found.filter(\.owned) + found.filter { !$0.owned }
    }

    private func reaches(_ address: String, _ key: String) -> Bool {
        guard let url = URL(string: address.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/identity") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue(key, forHTTPHeaderField: "X-Plex-Token")
        return (try? TZNet.run(request)).map { (200 ..< 300).contains($0.1.statusCode) } ?? false
    }
}
