import Foundation

/// The widths the screen asked for; a server that is not Silo scales its own pictures.
struct TZWidths { var poster = 400, backdrop = 1280, still = 640, logo = 600, photo = 300 }

/// Writes another server's titles the way Silo's own API does.
struct TZSiloWire {
    let numbers: TZNumbers
    let base: String

    private func at(_ url: String?, _ width: Int) -> String? { url?.replacingOccurrences(of: "{w}", with: String(width)) }
    private func minutes(_ t: TZTitle) -> Int? { let m = Int(t.seconds / 60); return m > 0 ? m : nil }

    func card(_ t: TZTitle, _ w: TZWidths) -> TZObject {
        tzMade([
            "content_id": TZContentIds.of(t), "type": t.kind.rawValue, "title": t.name, "year": t.year, "genres": t.genres,
            "content_rating": t.contentRating, "status": "matched", "rating_imdb": t.rating, "rating_rt_critic": t.criticRating,
            "runtime": minutes(t), "studios": t.studios, "networks": t.kind == .series ? t.studios : [],
            "show_status": t.status, "overview": t.overview,
            "poster_url": at(t.poster ?? t.still, w.poster),
            "poster_is_episode_still": t.poster == nil && t.still != nil ? true : nil,
            "backdrop_url": at(t.still, w.still) ?? at(t.backdrop, w.backdrop),
            "backdrop_is_episode_still": t.still != nil ? true : nil,
            "series_poster_url": at(t.seriesPoster, w.poster), "series_backdrop_url": at(t.seriesBackdrop, w.backdrop),
            "logo_url": at(t.logo, w.logo), "added_at": t.added, "release_date": t.released, "last_air_date": t.ended,
            "air_date": t.kind == .episode ? t.released : nil, "user_state": state(t),
            "series_id": TZContentIds.series(t), "series_title": t.seriesName, "season_number": t.season, "episode_number": t.episode,
            "position_seconds": t.position > 0 ? t.position : nil, "duration_seconds": t.seconds > 0 ? t.seconds : nil,
            "progress_updated_at": t.lastPlayed,
        ])
    }

    private func state(_ t: TZTitle) -> TZObject {
        tzMade(["played": t.played, "is_favorite": t.favorite, "in_watchlist": false, "unplayed_count": t.unplayed])
    }

    func userData(_ t: TZTitle) -> TZObject {
        tzMade(["played": t.played, "is_in_progress": t.position > 0, "position_seconds": t.position, "duration_seconds": t.seconds,
                "watched_count": t.played ? 1 : 0, "unplayed_count": t.played ? 0 : 1, "in_progress_count": t.position > 0 ? 1 : 0])
    }

    private static let cast: Set<String> = ["Actor", "GuestStar", "Guest star"]

    func detail(_ t: TZTitle, _ w: TZWidths, inWatchlist: Bool) -> TZObject {
        var user = state(t)
        user["in_watchlist"] = inWatchlist
        let cast = t.people.filter { Self.cast.contains($0.job) }.enumerated().map { i, p in
            tzMade(["name": p.name, "character": p.role, "order": i, "person_id": String(numbers.person(p.key)), "photo_url": at(p.photo, w.photo)])
        }
        let crew = t.people.filter { !Self.cast.contains($0.job) }.map { p in
            tzMade(["name": p.name, "job": p.job, "person_id": String(numbers.person(p.key)), "photo_url": at(p.photo, w.photo)])
        }
        var out = tzMade([
            "content_id": TZContentIds.of(t), "type": t.kind.rawValue, "status": "matched", "title": t.name,
            "original_title": t.originalTitle, "show_status": t.status, "year": t.year, "overview": t.overview, "tagline": t.tagline,
            "runtime": minutes(t) ?? 0, "content_rating": t.contentRating, "genres": t.genres,
            "rating_imdb": t.rating, "rating_rt_critic": t.criticRating,
            "imdb_id": t.ids.imdb, "tmdb_id": t.ids.tmdb, "tvdb_id": t.ids.tvdb,
            "cast": cast, "crew": crew, "studios": t.studios, "networks": t.kind == .series ? t.studios : [],
            "release_date": t.kind == .movie ? t.released : nil,
            "first_air_date": t.kind == .series ? t.released : nil,
            "last_air_date": t.kind == .series ? t.ended : nil,
            "air_date": t.kind == .episode ? t.released : nil,
            "poster_url": at(t.poster, w.poster),
            "backdrop_url": at(t.still, w.backdrop) ?? at(t.backdrop, w.backdrop),
            "backdrop_is_episode_still": t.still != nil ? true : nil,
            "series_poster_url": at(t.seriesPoster, w.poster), "series_backdrop_url": at(t.seriesBackdrop, w.backdrop),
            "logo_url": at(t.logo, w.logo), "season_count": t.seasons,
            "episode_count": t.kind != .movie ? t.episodes : nil,
            "series_id": TZContentIds.series(t), "series_title": t.seriesName,
            "season_number": t.season, "episode_number": t.episode,
            "is_specials": t.season == 0 && t.kind == .season ? true : nil,
            "user_data": t.kind == .movie || t.kind == .episode ? userData(t) : nil,
            "user_state": user,
            "versions": t.versions.map { version($0, t) },
            "subtitles": (t.versions.first?.subtitles ?? []).map {
                tzMade(["source": $0.external ? "external" : "embedded", "language": $0.language, "codec": $0.codec, "forced": $0.forced, "title": $0.title])
            },
            "videos": t.trailers.compactMap(trailer),
        ])
        for (kind, range) in t.markers { out[kind] = ["start": range.0, "end": range.1] }
        return out
    }

    private func trailer(_ url: String) -> TZObject? {
        guard let found = url.range(of: "(?:v=|youtu\\.be/|embed/)[A-Za-z0-9_-]{11}", options: .regularExpression) else { return nil }
        return tzMade(["kind": "trailer", "is_official": false, "site": "youtube", "site_key": String(url[found].suffix(11))])
    }

    /// What the player reads before a start: like `detail`, with the markers named as the watch route does.
    func watch(_ t: TZTitle, _ w: TZWidths) -> TZObject {
        var out = detail(t, w, inWatchlist: false)
        for (kind, range) in t.markers { out[kind] = ["start_seconds": range.0, "end_seconds": range.1] }
        return out
    }

    func fileNumber(_ v: TZVersion) -> Int { numbers.small("\(base)|\(v.titleKey)|\(v.key)") }

    func version(_ v: TZVersion, _ t: TZTitle? = nil) -> TZObject {
        let many = (t?.versions.count ?? 0) > 1
        let videoTrack = tzMade([
            "index": 0, "codec": v.video, "dolby_vision": v.range == "dolby_vision" ? "dolby_vision" : nil,
            "dv_profile": v.dolbyProfile, "resolution": v.resolution, "width": v.width, "height": v.height,
            "frame_rate": v.fps.map { String(format: "%g", $0) }, "bitrate": v.kbps, "hdr": v.range != "sdr",
            "hdr_format": v.range != "sdr" ? v.range : nil, "hdr10_plus": v.range == "hdr10_plus",
            "profile": v.profile, "level": v.level.flatMap { Int($0) }, "bit_depth": v.bitDepth,
        ])
        return tzMade([
            "file_id": String(fileNumber(v)), "added_at": t?.added ?? "1970-01-01T00:00:00Z", "file_name": tzFileName(v.path), "resolution": v.resolution,
            "codec_video": v.video, "codec_audio": v.audio.first?.codec, "hdr": v.range != "sdr", "container": v.container,
            "file_size": v.size, "duration": v.seconds, "duration_seconds": v.seconds, "bitrate": v.kbps,
            "video_tracks": [videoTrack],
            "audio_tracks": v.audio.enumerated().map { i, a in
                tzMade(["index": i, "codec": a.codec, "channels": a.channels, "layout": a.layout, "bitrate": a.bitrate,
                      "sample_rate": a.sampleRate, "language": a.language, "title": a.title, "embedded_title": a.title, "default": a.isDefault])
            },
            "effective_audio_track_index": v.audio.firstIndex { $0.isDefault },
            "subtitle_tracks": v.subtitles.enumerated().map { i, s in
                tzMade(["index": i, "codec": s.codec, "language": s.language, "title": s.title, "forced": s.forced,
                      "default": s.isDefault, "external": s.external, "hearing_impaired": s.hearingImpaired])
            },
            "chapters": v.chapters.enumerated().map { i, chapter in
                tzMade(["index": i, "title": chapter.0, "source": "embedded", "start_seconds": chapter.1,
                      "end_seconds": v.chapters[tzAt: i + 1]?.1 ?? max(v.seconds, chapter.1)])
            },
            "edition_raw": many ? v.name : nil, "edition_key": many ? v.name : nil,
            "trickplay_available": false,
        ])
    }

    func season(_ t: TZTitle, _ w: TZWidths) -> TZObject {
        tzMade([
            "content_id": TZContentIds.of(t), "season_number": t.season ?? 0, "is_specials": t.season == 0, "title": t.name,
            "overview": t.overview, "air_date": t.released, "episode_count": t.episodes ?? 0, "poster_url": at(t.poster, w.poster),
            "user_data": tzMade(["played": t.played, "unplayed_count": t.unplayed ?? 0,
                               "watched_count": max((t.episodes ?? 0) - (t.unplayed ?? 0), 0), "in_progress_count": 0]),
        ])
    }

    func episode(_ t: TZTitle, _ w: TZWidths) -> TZObject {
        tzMade([
            "content_id": TZContentIds.of(t), "season_number": t.season ?? 0, "episode_number": t.episode ?? 0, "title": t.name,
            "overview": t.overview, "air_date": t.released, "runtime": minutes(t) ?? 0, "still_url": at(t.still, w.still),
            "still_is_episode_still": t.still != nil ? true : nil, "imdb_id": t.ids.imdb, "tmdb_id": t.ids.tmdb,
            "tvdb_id": t.ids.tvdb, "user_data": userData(t), "episode_number_end": t.episodeEnd,
        ])
    }

    func person(_ p: TZPerson, _ w: TZWidths) -> TZObject {
        tzMade([
            "id": String(numbers.person(p.key)), "name": p.name, "bio": p.bio, "birth_date": p.born, "death_date": p.died,
            "birthplace": p.birthplace, "photo_url": at(p.photo, w.poster), "tmdb_id": p.ids.tmdb, "imdb_id": p.ids.imdb,
        ])
    }

    func section(_ id: String, _ type: String, _ title: String, _ items: [TZTitle], _ w: TZWidths, library: Int? = nil) -> TZObject {
        tzMade([
            "id": id, "section_type": type, "title": title, "featured": false, "item_limit": items.count,
            "total_count": items.count, "items": items.tzUnique().map { card($0, w) }, "library_id": library.map(String.init),
        ])
    }
}
