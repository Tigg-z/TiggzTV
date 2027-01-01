import Foundation

/// Jellyfin 10.9 and later. Everything is asked as the signed-in user.
final class TZJellyfin: TZMediaServer {
    let base: String
    private let device: TZDevice
    private let token: () -> String?
    private let seriesIds = TZLocked([String: TZIds]())
    private var http: TZHTTP { TZHTTP(base: base) { [device, token] in ["Authorization": Self.authorization(token(), device)] } }
    /// Calls that come before a sign-in.
    private var open: TZHTTP { TZHTTP(base: base) { [device] in ["Authorization": Self.authorization(nil, device)] } }

    private static let cardFields = "ProviderIds,Genres,Overview,DateCreated,Studios"

    init(_ base: String, _ device: TZDevice, token: @escaping () -> String?) {
        self.base = base; self.device = device; self.token = token
    }

    /// Jellyfin 12 reads only this header.
    static func authorization(_ token: String?, _ device: TZDevice) -> String {
        func clean(_ s: String) -> String {
            let kept = String(s.unicodeScalars.filter { (32 ... 126).contains($0.value) && $0 != "\"" && $0 != "," })
            return kept.isEmpty ? "Apple" : kept
        }
        var parts: [String] = []
        if let token { parts.append("Token=\"\(token)\"") }
        parts += ["Client=\"\(clean(device.app))\"", "Device=\"\(clean(device.name))\"",
                  "DeviceId=\"\(clean(device.id))\"", "Version=\"\(clean(device.version))\""]
        return "MediaBrowser " + parts.joined(separator: ", ")
    }

    private func object(_ value: Any) -> TZObject { value as? TZObject ?? [:] }
    private func items(_ value: Any) -> [TZObject] { object(value).list("Items") }

    func name() throws -> String { object(try http.get("/System/Info/Public")).text("ServerName") ?? "Jellyfin" }

    // MARK: Sign-in

    func signIn(_ name: String, _ password: String) throws -> TZSignedIn {
        do {
            return try signed(try open.send("POST", "/Users/AuthenticateByName", body: ["Username": name, "Pw": password]), name)
        } catch let problem as TZProblem where problem.status == 401 {
            throw TZProblem(401, "invalid_credentials", "The name or the password is wrong.")
        }
    }

    private func signed(_ answer: Any, _ name: String) throws -> TZSignedIn {
        let body = object(answer)
        guard let token = body.text("AccessToken") else { throw TZProblem(502, "server_error", "The server gave no sign-in.") }
        let user = body.obj("User") ?? [:]
        return TZSignedIn(token: token, userKey: user.text("Id") ?? "", name: user.text("Name") ?? name)
    }

    func codeInUse() -> Bool { ((try? open.get("/QuickConnect/Enabled")) as? NSNumber)?.boolValue == true }

    /// Quick Connect: a code to approve in Jellyfin. Gives the secret and the code, or nil when it is off.
    func startCode() throws -> (String, String)? {
        do {
            let body = object(try open.send("POST", "/QuickConnect/Initiate"))
            guard let secret = body.text("Secret"), let code = body.text("Code") else { return nil }
            return (secret, code)
        } catch let problem as TZProblem where [401, 403, 404].contains(problem.status) {
            return nil
        }
    }

    /// The sign-in once the code was approved, nil while it waits; a code that is gone gives 404.
    func finishCode(_ secret: String) throws -> TZSignedIn? {
        if !object(try open.get("/QuickConnect/Connect", [("secret", secret)])).flag("Authenticated") { return nil }
        return try signed(try open.send("POST", "/Users/AuthenticateWithQuickConnect", body: ["Secret": secret]), "")
    }

    func me(_ token: String) throws -> TZSignedIn {
        let user = object(try http.get("/Users/Me"))
        let policy = user.obj("Policy")
        let limited = policy?.flag("IsAdministrator") != true && policy?.int("MaxParentalRating") != nil
        return TZSignedIn(token: token, userKey: user.text("Id") ?? "", name: user.text("Name") ?? "", limited: limited)
    }

    func signOut() { _ = try? http.send("POST", "/Sessions/Logout") }

    // MARK: Lists

    func libraries() throws -> [TZLibrary] {
        items(try http.get("/UserViews")).compactMap { view in
            let type: String
            switch view.text("CollectionType") {
            case "movies": type = "movies"
            case "tvshows": type = "series"
            case nil, "homevideos": type = "mixed"
            default: return nil // music, books, live TV, playlists, box sets
            }
            guard let key = view.text("Id") else { return nil }
            return TZLibrary(key: key, name: view.text("Name") ?? "", type: type, poster: image(view, key, "Primary"))
        }
    }

    private static func sortOf(_ sort: String) -> String {
        switch sort {
        case "added_at": return "DateCreated,SortName"
        case "release_date", "last_air_date": return "PremiereDate,ProductionYear,SortName"
        case "latest_episode_added": return "DateLastContentAdded,SortName"
        case "year": return "ProductionYear,PremiereDate,SortName"
        case "content_rating": return "OfficialRating,SortName"
        case "runtime": return "Runtime,SortName"
        case "rating_imdb", "rating_tmdb": return "CommunityRating,SortName"
        case "rating_rt_critic", "rating_rt_audience": return "CriticRating,SortName"
        case "date_viewed", "progress": return "DatePlayed,SortName"
        case "plays": return "PlayCount,SortName"
        case "random": return "Random"
        default: return "SortName"
        }
    }

    func list(_ q: TZListQuery) throws -> TZListing {
        let filters = [q.inProgress ? "IsResumable" : nil, q.favorite ? "IsFavorite" : nil].compactMap { $0 }
        let body = try http.get("/Items", [
            ("recursive", "true"),
            ("parentId", q.parent ?? q.library),
            ("personIds", q.person),
            ("includeItemTypes", q.kinds.map { $0.rawValue.capitalized }.sorted().joined(separator: ",")),
            ("searchTerm", q.search),
            ("nameStartsWith", q.prefix),
            ("genres", q.genres.isEmpty ? nil : q.genres.joined(separator: "|")),
            ("officialRatings", q.contentRatings.isEmpty ? nil : q.contentRatings.joined(separator: "|")),
            ("years", q.years.map { $0.prefix(150).map(String.init).joined(separator: ",") }),
            ("isPlayed", q.watched.map { $0 ? "true" : "false" }),
            ("filters", filters.isEmpty ? nil : filters.joined(separator: ",")),
            ("minCommunityRating", q.minRating.map { String($0) }),
            ("minCriticRating", q.minCritic.map { String($0) }),
            ("sortBy", q.search == nil || q.sort != "relevance" ? Self.sortOf(q.sort) : nil),
            ("sortOrder", q.descending ? "Descending" : "Ascending"),
            ("startIndex", String(q.offset)),
            ("limit", String(q.limit)),
            ("fields", Self.cardFields),
        ])
        return TZListing(items: try titles(items(body)), total: object(body).int("TotalRecordCount") ?? 0)
    }

    func byKeys(_ keys: [String]) throws -> [TZTitle] {
        try keys.tzDistinct { $0 }.tzChunks(100).flatMap { some in
            try titles(items(try http.get("/Items", [("ids", some.joined(separator: ",")), ("fields", Self.cardFields)])))
        }
    }

    func detail(_ key: String) throws -> TZTitle? {
        let item = object(try http.get("/Items/\(key)", [("fields", "Trickplay,Chapters")]))
        guard var title = try titles([item]).first else { return nil }
        title.tagline = item.texts("Taglines").first
        title.originalTitle = item.text("OriginalTitle")
        title.people = item.list("People").compactMap(credit)
        title.versions = title.kind == .movie || title.kind == .episode ? versions(item, key) : []
        title.markers = (try? markers(key)) ?? [:]
        title.trailers = item.list("RemoteTrailers").compactMap { $0.text("Url") }
        return title
    }

    private func markers(_ key: String) throws -> [String: (Double, Double)] {
        var out: [String: (Double, Double)] = [:]
        for row in items(try http.get("/MediaSegments/\(key)")) {
            let kind: String
            switch row.text("Type") {
            case "Intro": kind = "intro"
            case "Outro": kind = "credits"
            case "Recap": kind = "recap"
            case "Preview": kind = "preview"
            default: continue
            }
            let from = Self.seconds(row.long("StartTicks")), to = Self.seconds(row.long("EndTicks"))
            if to > from { out[kind] = (from, to) }
        }
        return out
    }

    func seasons(_ series: String) throws -> [TZTitle] {
        try titles(items(try http.get("/Shows/\(series)/Seasons", [("fields", Self.cardFields + ",ChildCount")])))
    }

    func episodes(_ series: String, _ season: Int?) throws -> [TZTitle] {
        try titles(items(try http.get("/Shows/\(series)/Episodes", [("season", season.map(String.init)), ("fields", Self.cardFields)])))
            .filter { season == nil || $0.season == season }
    }

    func resume(_ limit: Int) throws -> [TZTitle] {
        try titles(items(try http.get("/UserItems/Resume", [("mediaTypes", "Video"), ("limit", String(limit)), ("fields", Self.cardFields)])))
    }

    func nextUp(_ limit: Int) throws -> [TZTitle] {
        try titles(items(try http.get("/Shows/NextUp", [("limit", String(limit)), ("enableResumable", "false"), ("fields", Self.cardFields)])))
    }

    func latest(_ library: String, _ limit: Int) throws -> [TZTitle] {
        let body = try http.get("/Items/Latest", [("parentId", library), ("limit", String(limit)),
            ("includeItemTypes", "Movie,Series,Episode"), ("groupItems", "true"), ("fields", Self.cardFields)])
        return try titles((body as? [Any])?.compactMap { $0 as? TZObject } ?? [])
    }

    func similar(_ key: String, _ limit: Int) throws -> [TZTitle] {
        try titles(items(try http.get("/Items/\(key)/Similar", [("limit", String(limit)), ("fields", Self.cardFields)])))
    }

    func genres(_ library: String?) throws -> ([String], [String]) {
        let filters = object(try http.get("/Items/Filters", [("parentId", library), ("includeItemTypes", "Movie,Series")]))
        return (filters.texts("Genres"), filters.texts("OfficialRatings"))
    }

    func person(_ key: String) throws -> TZPerson? { personFrom(object(try http.get("/Items/\(key)"))) }

    func people(_ search: String, _ limit: Int) throws -> [TZPerson] {
        items(try http.get("/Persons", [("searchTerm", search), ("limit", String(limit))])).compactMap(personFrom)
    }

    func collections() throws -> [TZCollection] {
        items(try http.get("/Items", [("recursive", "true"), ("includeItemTypes", "BoxSet"), ("sortBy", "SortName"), ("fields", "ChildCount")]))
            .compactMap { set in
                guard let key = set.text("Id") else { return nil }
                return TZCollection(key: key, name: set.text("Name") ?? "", poster: image(set, key, "Primary"), count: set.int("ChildCount") ?? 0)
            }
    }

    func index() throws -> [TZTitle] {
        var all: [TZObject] = []
        while true {
            let page = items(try http.get("/Items", [("recursive", "true"), ("includeItemTypes", "Movie,Series"), ("fields", "ProviderIds"),
                ("enableImages", "false"), ("enableUserData", "false"), ("enableTotalRecordCount", "false"),
                ("sortBy", "DateCreated"), ("startIndex", String(all.count)), ("limit", "5000")]))
            all += page
            if page.count < 5000 { return try titles(all) }
        }
    }

    // MARK: The viewer's marks

    func setWatched(_ key: String, _ watched: Bool) throws { try http.send(watched ? "POST" : "DELETE", "/UserPlayedItems/\(key)") }
    func setFavorite(_ key: String, _ favorite: Bool) throws { try http.send(favorite ? "POST" : "DELETE", "/UserFavoriteItems/\(key)") }

    func setPosition(_ key: String, _ seconds: Double) throws {
        // With the time of it, or Jellyfin keeps the title out of the order of what was played last.
        try http.send("POST", "/UserItems/\(key)/UserData", body: [
            "PlaybackPositionTicks": Self.ticks(seconds), "LastPlayedDate": ISO8601DateFormatter().string(from: Date()),
        ] as TZObject)
    }

    // MARK: Playing

    var servesFiles: Bool { true }

    func fileUrl(_ version: TZVersion) -> String {
        tzAddress(base, "/Videos/\(version.titleKey)/stream", [("static", "true"), ("mediaSourceId", version.key)])
    }

    func subtitleFormat(_ track: TZTrack) -> String { track.codec == "ass" || track.codec == "ssa" ? "ass" : "vtt" }

    func subtitleUrl(_ version: TZVersion, _ track: TZTrack) -> String? {
        guard tzTextSubtitles.contains(track.codec) else { return nil }
        return tzAddress(base, "/Videos/\(version.titleKey)/\(version.key)/Subtitles/\(track.stream)/0/Stream.\(subtitleFormat(track))")
    }

    func hls(_ ask: TZStreamAsk) throws -> TZStream {
        let version = ask.version
        // Jellyfin copies a picture only into a stream whose profile allows its codec.
        var video = ask.copyVideo ? ask.videoCodecs.filter { ["h264", "hevc", "av1"].contains($0) } : []
        if video.isEmpty { video = ["h264"] }
        let container = video.contains { $0 != "h264" } ? "mp4" : "ts"
        let limit = ask.maxKbps ?? (ask.copyVideo ? 200_000 : 20_000)
        var audio = ask.audioCodecs.filter { ["aac", "ac3", "eac3", "mp3"].contains($0) }
        if audio.isEmpty { audio = ["aac"] }
        var codecProfiles: [TZObject] = []
        if let height = ask.maxHeight {
            // Jellyfin 12 makes the picture smaller only when both sides have a limit.
            func condition(_ property: String, _ value: Int) -> TZObject {
                ["Condition": "LessThanEqual", "Property": property, "Value": String(value), "IsRequired": false]
            }
            codecProfiles = [["Type": "Video", "Conditions": [condition("Height", height), condition("Width", height * 16 / 9 / 2 * 2)]]]
        }
        let profile: TZObject = [
            "MaxStreamingBitrate": limit * 1000,
            "DirectPlayProfiles": [TZObject](),
            "TranscodingProfiles": [[
                "Type": "Video", "Container": container, "Protocol": "hls", "Context": "Streaming",
                "VideoCodec": video.joined(separator: ","), "AudioCodec": audio.joined(separator: ","),
                "MaxAudioChannels": "6", "MinSegments": 1, "BreakOnNonKeyFrames": container == "ts",
            ] as TZObject],
            "CodecProfiles": codecProfiles,
            "SubtitleProfiles": ["pgssub", "dvdsub", "dvbsub", "ass", "srt", "vtt"].map { ["Format": $0, "Method": "Encode"] },
        ]
        let body: TZObject = [
            "MediaSourceId": version.key,
            "AudioStreamIndex": version.audio[tzAt: ask.audio]?.stream ?? -1,
            "SubtitleStreamIndex": ask.burnIn.flatMap { version.subtitles[tzAt: $0]?.stream } ?? -1,
            "MaxStreamingBitrate": limit * 1000, "StartTimeTicks": 0,
            "EnableDirectPlay": false, "EnableDirectStream": true, "EnableTranscoding": true,
            "AllowVideoStreamCopy": ask.copyVideo, "AllowAudioStreamCopy": true,
            "AlwaysBurnInSubtitleWhenTranscoding": ask.burnIn != nil,
            "DeviceProfile": profile,
        ]
        let answer = object(try http.send("POST", "/Items/\(version.titleKey)/PlaybackInfo", body: body))
        guard let made = answer.list("MediaSources").first?.text("TranscodingUrl") else {
            throw TZProblem(502, "playback_unavailable", "The server cannot convert this file.")
        }
        guard var parts = URLComponents(string: made.hasPrefix("http") ? made : base + made) else {
            throw TZProblem(502, "server_error", "The server gave no stream.")
        }
        // The address must not carry the sign-in: it goes in a header instead.
        var query = (parts.queryItems ?? []).filter { !["apikey", "api_key", "playsessionid", "deviceid"].contains($0.name.lowercased()) }
        query += [URLQueryItem(name: "PlaySessionId", value: ask.session), URLQueryItem(name: "DeviceId", value: device.id)]
        if !ask.copyVideo {
            query.removeAll { $0.name == "AllowVideoStreamCopy" }
            query.append(URLQueryItem(name: "AllowVideoStreamCopy", value: "false"))
        }
        parts.queryItems = query
        guard let url = parts.url?.absoluteString else { throw TZProblem(502, "server_error", "The server gave no stream.") }
        let pictureReasons: Set<String> = [
            "VideoCodecNotSupported", "VideoProfileNotSupported", "VideoLevelNotSupported", "VideoResolutionNotSupported",
            "VideoBitDepthNotSupported", "VideoFramerateNotSupported", "VideoBitrateNotSupported", "ContainerBitrateExceedsLimit",
            "VideoRangeTypeNotSupported", "SubtitleCodecNotSupported", "AnamorphicVideoNotSupported", "InterlacedVideoNotSupported",
        ]
        let reasons = query.first { $0.name == "TranscodeReasons" }?.value?.split(separator: ",").map(String.init) ?? []
        let copies = ask.copyVideo && ask.burnIn == nil && video.contains(version.video ?? "") && !reasons.contains { pictureReasons.contains($0) }
        return TZStream(url: url, copiesVideo: copies)
    }

    func report(_ event: TZPlayEvent, _ version: TZVersion, _ session: String, _ seconds: Double, _ paused: Bool, _ converted: Bool, _ audio: Int) throws {
        var body: TZObject = [
            "ItemId": version.titleKey, "MediaSourceId": version.key, "PlaySessionId": session,
            "PositionTicks": Self.ticks(seconds), "IsPaused": paused, "CanSeek": true, "PlayMethod": converted ? "Transcode" : "DirectPlay",
        ]
        if let track = version.audio[tzAt: audio] { body["AudioStreamIndex"] = track.stream }
        let path: String
        switch event {
        case .start: path = "/Sessions/Playing"
        case .progress: path = "/Sessions/Playing/Progress"
        case .stop: path = "/Sessions/Playing/Stopped"
        }
        try http.send("POST", path, body: body)
        if event == .stop && converted { try? endConversion(session) }
    }

    func endConversion(_ session: String) throws {
        try http.send("DELETE", "/Videos/ActiveEncodings", [("deviceId", device.id), ("playSessionId", session)])
    }

    // MARK: Reading Jellyfin's items

    static func seconds(_ ticks: Int?) -> Double { Double(ticks ?? 0) / 10_000_000 }
    static func ticks(_ seconds: Double) -> Int { Int(max(seconds, 0) * 10_000_000) }

    /// Seven digits after the second are too many for the app's date reader.
    private static func instant(_ text: String) -> String {
        let cut = text.replacingOccurrences(of: "\\.[0-9]+", with: "", options: .regularExpression)
        return cut.hasSuffix("Z") || cut.contains("+") ? cut : cut + "Z"
    }

    /// Episodes and seasons name their series but not its provider ids, so those are fetched once for each series.
    private func titles(_ rows: [TZObject]) throws -> [TZTitle] {
        let unknown = rows.compactMap { $0.text("SeriesId") }.tzDistinct { $0 }.filter { id in seriesIds.with { $0[id] == nil } }
        for some in unknown.tzChunks(100) {
            for series in items(try http.get("/Items", [("ids", some.joined(separator: ",")), ("fields", "ProviderIds"), ("enableImages", "false")])) {
                if let id = series.text("Id") { let found = providers(series); seriesIds.with { $0[id] = found } }
            }
        }
        return rows.compactMap(title)
    }

    private func title(_ o: TZObject) -> TZTitle? {
        guard let key = o.text("Id") else { return nil }
        let kind: TZKind
        switch o.text("Type") {
        case "Movie", "Video": kind = .movie
        case "Series": kind = .series
        case "Season": kind = .season
        case "Episode": kind = .episode
        default: return nil
        }
        let series = o.text("SeriesId")
        let user = o.obj("UserData") ?? [:]
        let ids = providers(o)
        if kind == .series && !ids.isEmpty { seriesIds.with { $0[key] = ids } }
        let primary = image(o, key, "Primary")
        var backdrop = o.texts("BackdropImageTags").first.flatMap { picture(key, "Backdrop", $0) }
        if backdrop == nil, let tag = o.texts("ParentBackdropImageTags").first, let parent = o.text("ParentBackdropItemId") {
            backdrop = picture(parent, "Backdrop", tag)
        }
        let seriesPoster = series.flatMap { picture($0, "Primary", o.text("SeriesPrimaryImageTag")) }
        var logo = o.obj("ImageTags")?.text("Logo").flatMap { picture(key, "Logo", $0) }
        if logo == nil, let tag = o.text("ParentLogoImageTag"), let parent = o.text("ParentLogoItemId") { logo = picture(parent, "Logo", tag) }

        var t = TZTitle(key: key, kind: kind, name: o.text("Name") ?? "")
        t.ids = ids
        t.seriesKey = series
        t.seriesName = o.text("SeriesName")
        t.seriesIds = series.flatMap { id in seriesIds.with { $0[id] } } ?? TZIds()
        t.season = kind == .season ? o.int("IndexNumber") : o.int("ParentIndexNumber")
        t.episode = kind == .episode ? o.int("IndexNumber") : nil
        t.episodeEnd = o.int("IndexNumberEnd")
        t.year = o.int("ProductionYear") ?? 0
        t.overview = o.text("Overview")
        t.genres = o.texts("Genres")
        t.studios = o.list("Studios").compactMap { $0.text("Name") }
        t.contentRating = o.text("OfficialRating")
        t.rating = o.number("CommunityRating")
        t.criticRating = o.int("CriticRating")
        t.seconds = Self.seconds(o.long("RunTimeTicks"))
        t.released = o.text("PremiereDate").map { String($0.prefix(10)) }
        t.ended = o.text("EndDate").map { String($0.prefix(10)) }
        t.added = o.text("DateCreated").map(Self.instant)
        t.status = o.text("Status")
        t.poster = kind == .episode ? seriesPoster : primary ?? seriesPoster
        t.backdrop = backdrop
        t.logo = logo
        t.still = kind == .episode ? primary : nil
        t.seriesPoster = seriesPoster
        t.seriesBackdrop = series != nil ? backdrop : nil
        t.played = user.flag("Played")
        t.position = Self.seconds(user.long("PlaybackPositionTicks"))
        t.lastPlayed = user.text("LastPlayedDate").map(Self.instant)
        t.favorite = user.flag("IsFavorite")
        t.unplayed = user.int("UnplayedItemCount")
        t.seasons = kind == .series ? o.int("ChildCount") : nil
        t.episodes = o.int("RecursiveItemCount") ?? o.int("ChildCount")
        return t
    }

    private func versions(_ item: TZObject, _ titleKey: String) -> [TZVersion] {
        item.list("MediaSources").compactMap { source in
            guard let key = source.text("Id") else { return nil }
            let streams = source.list("MediaStreams")
            let video = streams.first { $0.text("Type") == "Video" }
            let range = video?.text("VideoRangeType")?.uppercased() ?? ""
            let path = source.text("Path")
            var v = TZVersion(titleKey: titleKey, key: key, name: source.text("Name"), path: path,
                              container: tzContainer(source.text("Container"), path))
            v.size = source.long("Size") ?? 0
            v.seconds = Self.seconds(source.long("RunTimeTicks") ?? item.long("RunTimeTicks"))
            v.kbps = (source.long("Bitrate") ?? 0) / 1000
            v.video = video?.text("Codec").map(tzVideoCodec)
            v.width = video?.int("Width") ?? 0
            v.height = video?.int("Height") ?? 0
            v.fps = video?.number("RealFrameRate") ?? video?.number("AverageFrameRate")
            v.bitDepth = video?.int("BitDepth")
            v.profile = video?.text("Profile")
            v.level = video?.text("Level")
            if range.hasPrefix("DOVI") { v.range = "dolby_vision" }
            else if range == "HDR10PLUS" { v.range = "hdr10_plus" }
            else if range == "HDR10" { v.range = "hdr10" }
            else if range == "HLG" { v.range = "hlg" }
            v.dolbyProfile = video?.int("DvProfile")
            v.hasBaseLayer = range.hasPrefix("DOVI") && range != "DOVI"
            v.audio = streams.filter { $0.text("Type") == "Audio" }.map(track)
            v.subtitles = streams.filter { $0.text("Type") == "Subtitle" }.map(track)
            v.chapters = item.list("Chapters").map { ($0.text("Name") ?? "", Self.seconds($0.long("StartPositionTicks"))) }
            return v
        }
    }

    private func track(_ o: TZObject) -> TZTrack {
        var t = TZTrack(stream: o.int("Index") ?? 0, codec: tzTrackCodec(o.text("Codec")))
        t.language = o.text("Language").flatMap { $0 == "und" ? nil : $0 }
        t.title = o.text("Title")
        t.isDefault = o.flag("IsDefault")
        t.forced = o.flag("IsForced")
        t.hearingImpaired = o.flag("IsHearingImpaired")
        t.external = o.flag("IsExternal")
        t.channels = o.int("Channels")
        t.layout = o.text("ChannelLayout")
        t.bitrate = o.int("BitRate")
        t.sampleRate = o.int("SampleRate")
        return t
    }

    private func credit(_ o: TZObject) -> TZCredit? {
        guard let key = o.text("Id"), let name = o.text("Name") else { return nil }
        return TZCredit(key: key, name: name, role: o.text("Role"), job: o.text("Type") ?? "Actor",
                        photo: o.text("PrimaryImageTag").flatMap { picture(key, "Primary", $0) })
    }

    private func personFrom(_ o: TZObject) -> TZPerson? {
        guard let key = o.text("Id"), let name = o.text("Name") else { return nil }
        return TZPerson(key: key, name: name, bio: o.text("Overview"), born: o.text("PremiereDate").map { String($0.prefix(10)) },
                        died: o.text("EndDate").map { String($0.prefix(10)) }, birthplace: o.texts("ProductionLocations").first,
                        photo: image(o, key, "Primary"), ids: providers(o))
    }

    private func providers(_ o: TZObject) -> TZIds {
        let ids = o.obj("ProviderIds") ?? [:]
        return TZIds.of(ids.text("Tmdb"), ids.text("Imdb"), ids.text("Tvdb"))
    }

    private func image(_ o: TZObject, _ key: String, _ type: String) -> String? { picture(key, type, o.obj("ImageTags")?.text(type)) }

    private func picture(_ key: String, _ type: String, _ tag: String?) -> String? {
        tag.map { "\(base)/Items/\(key)/Images/\(type)?tag=\($0)&quality=90&maxWidth={w}" }
    }
}
