import Foundation

enum TZKind: String, CaseIterable { case movie, series, season, episode }

struct TZIds {
    var tmdb: String?
    var imdb: String?
    var tvdb: String?
    var isEmpty: Bool { tmdb == nil && imdb == nil && tvdb == nil }

    static func of(_ tmdb: String?, _ imdb: String?, _ tvdb: String?) -> TZIds {
        func digits(_ s: Substring) -> Bool { !s.isEmpty && s.allSatisfy { $0.isASCII && $0.isNumber } }
        func number(_ s: String?) -> String? { s?.trimmingCharacters(in: .whitespaces).tzIf( { digits($0[...]) }) }
        let i = imdb?.trimmingCharacters(in: .whitespaces).lowercased()
        return TZIds(tmdb: number(tmdb), imdb: i?.tzIf( { $0.hasPrefix("tt") && digits($0.dropFirst(2)) }), tvdb: number(tvdb))
    }
}

extension String {
    func tzIf(_ test: (String) -> Bool) -> String? { test(self) ? self : nil }
}

/// One title as any server describes it. `key` is the server's own id; image addresses hold `{w}` for the width.
struct TZTitle {
    var key: String
    var kind: TZKind
    var name: String
    var ids = TZIds()
    var seriesKey: String?
    var seriesName: String?
    var seriesIds = TZIds()
    var season: Int?
    var episode: Int?
    var episodeEnd: Int?
    var year = 0
    var overview: String?
    var tagline: String?
    var originalTitle: String?
    var genres: [String] = []
    var studios: [String] = []
    var contentRating: String?
    var rating: Double?
    var criticRating: Int?
    var seconds = 0.0
    var released: String?
    var ended: String?
    var added: String?
    var status: String?
    var poster: String?
    var backdrop: String?
    var logo: String?
    var still: String?
    var seriesPoster: String?
    var seriesBackdrop: String?
    var played = false
    var position = 0.0
    var lastPlayed: String?
    var favorite = false
    var unplayed: Int?
    var seasons: Int?
    var episodes: Int?
    var people: [TZCredit] = []
    var versions: [TZVersion] = []
    var markers: [String: (Double, Double)] = [:]
    var trailers: [String] = []
}

struct TZCredit { let key: String; let name: String; let role: String?; let job: String; let photo: String? }
struct TZLibrary { let key: String; let name: String; let type: String; let poster: String? }

struct TZTrack {
    /// The stream's own number in the file, which the other server uses.
    var stream: Int
    var codec: String
    var language: String?
    var title: String?
    var isDefault = false
    var forced = false
    var hearingImpaired = false
    var external = false
    var channels: Int?
    var layout: String?
    var bitrate: Int?
    var sampleRate: Int?
    /// Plex: the stream's id, for a subtitle beside the film.
    var key: String?
}

/// One playable file.
struct TZVersion {
    var titleKey: String
    var key: String
    var name: String?
    var path: String?
    var container: String
    var size = 0
    var seconds = 0.0
    var kbps = 0
    var video: String?
    var width = 0
    var height = 0
    var fps: Double?
    var bitDepth: Int?
    var profile: String?
    var level: String?
    /// sdr, hdr10, hdr10_plus, hlg or dolby_vision, as Silo names them.
    var range = "sdr"
    var dolbyProfile: Int?
    /// Dolby Vision with a layer an ordinary HDR or SDR screen can show.
    var hasBaseLayer = false
    var audio: [TZTrack] = []
    var subtitles: [TZTrack] = []
    var chapters: [(String, Double)] = []
    /// Plex: the address of the file itself.
    var part: String?
    /// Plex: which of the title's files this is.
    var place = 0

    var resolution: String? {
        if width <= 0 && height <= 0 { return nil }
        if width > 2600 || height > 1500 { return "2160p" }
        if width > 1980 || height > 1100 { return "1440p" }
        if width > 1300 || height > 750 { return "1080p" }
        if width > 900 || height > 580 { return "720p" }
        return width > 700 && height > 480 ? "576p" : "480p"
    }
}

struct TZListQuery {
    var library: String?
    var parent: String?
    var person: String?
    var kinds: Set<TZKind> = [.movie, .series]
    var search: String?
    var prefix: String?
    var genres: [String] = []
    var years: ClosedRange<Int>?
    var watched: Bool?
    var inProgress = false
    var favorite = false
    var contentRatings: [String] = []
    var minRating: Double?
    var minCritic: Int?
    var sort = "title"
    var descending = false
    var offset = 0
    var limit = 50
}

struct TZListing { let items: [TZTitle]; let total: Int }
struct TZPerson { let key: String; let name: String; let bio: String?; let born: String?; let died: String?; let birthplace: String?; let photo: String?; let ids: TZIds }
struct TZCollection { let key: String; let name: String; let poster: String?; let count: Int }
struct TZSignedIn { let token: String; let userKey: String; let name: String; var limited = false }

/// How a file is to be played: a stream the server makes.
struct TZStreamAsk {
    let version: TZVersion
    let start: Double
    let audio: Int
    /// A subtitle the picture must carry, as its place in `version.subtitles`.
    let burnIn: Int?
    let maxKbps: Int?
    let maxHeight: Int?
    /// Whether the server may copy the picture as it is.
    let copyVideo: Bool
    let videoCodecs: [String]
    let audioCodecs: [String]
    let session: String
}

struct TZStream { let url: String; let copiesVideo: Bool }
enum TZPlayEvent { case start, progress, stop }

/// One server that is not Silo, in the bridge's own words. Calls block.
protocol TZMediaServer: AnyObject {
    var base: String { get }
    func name() throws -> String
    func me(_ token: String) throws -> TZSignedIn
    func libraries() throws -> [TZLibrary]
    func list(_ query: TZListQuery) throws -> TZListing
    func byKeys(_ keys: [String]) throws -> [TZTitle]
    func detail(_ key: String) throws -> TZTitle?
    func seasons(_ series: String) throws -> [TZTitle]
    func episodes(_ series: String, _ season: Int?) throws -> [TZTitle]
    func resume(_ limit: Int) throws -> [TZTitle]
    func nextUp(_ limit: Int) throws -> [TZTitle]
    func latest(_ library: String, _ limit: Int) throws -> [TZTitle]
    func similar(_ key: String, _ limit: Int) throws -> [TZTitle]
    func genres(_ library: String?) throws -> ([String], [String])
    func person(_ key: String) throws -> TZPerson?
    func people(_ search: String, _ limit: Int) throws -> [TZPerson]
    func collections() throws -> [TZCollection]
    /// Every film and series with its provider ids, to find a title named by its Silo id.
    func index() throws -> [TZTitle]
    func setWatched(_ key: String, _ watched: Bool) throws
    func setFavorite(_ key: String, _ favorite: Bool) throws
    func setPosition(_ key: String, _ seconds: Double) throws
    /// False when the server wants every stream to go through its own streaming route.
    var servesFiles: Bool { get }
    func fileUrl(_ version: TZVersion) -> String
    func subtitleUrl(_ version: TZVersion, _ track: TZTrack) -> String?
    /// What `subtitleUrl` gives: ass, srt or vtt.
    func subtitleFormat(_ track: TZTrack) -> String
    func hls(_ ask: TZStreamAsk) throws -> TZStream
    func report(_ event: TZPlayEvent, _ version: TZVersion, _ session: String, _ seconds: Double, _ paused: Bool, _ converted: Bool, _ audio: Int) throws
    func endConversion(_ session: String) throws
}

/// Silo's own rules for a title's id, so one title has one id on every server.
enum TZContentIds {
    static func of(_ t: TZTitle) -> String {
        var made: String?
        switch t.kind {
        case .movie: made = body(t.ids, movieFirst: true).map { "movie-\($0)" }
        case .series: made = body(t.ids, movieFirst: false).map { "series-\($0)" }
        case .season: if let s = t.season { made = body(t.seriesIds, movieFirst: false).map { "season-\($0)-\(s)" } }
        case .episode: if let s = t.season, let e = t.episode { made = body(t.seriesIds, movieFirst: false).map { "episode-\($0)-\(s)-\(e)" } }
        }
        return made ?? "local-\(t.key)"
    }

    static func series(_ t: TZTitle) -> String? {
        guard let key = t.seriesKey else { return nil }
        return body(t.seriesIds, movieFirst: false).map { "series-\($0)" } ?? "local-\(key)"
    }

    private static func body(_ ids: TZIds, movieFirst: Bool) -> String? {
        let tmdb = ids.tmdb.map { "tmdb-\($0)" }, imdb = ids.imdb.map { "imdb-\($0)" }, tvdb = ids.tvdb.map { "tvdb-\($0)" }
        return movieFirst ? (tmdb ?? imdb ?? tvdb) : (tvdb ?? tmdb ?? imdb)
    }
}

extension Array where Element == TZTitle {
    /// Two copies of one film on a server are one title in the app.
    func tzUnique() -> [TZTitle] { tzDistinct { TZContentIds.of($0) } }
}

/// Numbers for things the other server names with text. The app wants a file and
/// a library as a positive Int and a person as a long number. A number is made
/// from the text itself, so it is the same after a restart. File numbers are
/// above 2^30, where no real Silo server's file numbers are.
final class TZNumbers {
    private let texts = TZLocked([Int: String]())

    func small(_ text: String) -> Int { keep(Int(digest(text) & 0x3FFF_FFFF) | 0x4000_0000, text) }
    func person(_ text: String) -> Int { keep(Int(digest(text) & 0x000F_FFFF_FFFF_FFFF) | (1 << 40), text) }
    func text(_ number: Int) -> String? { texts.with { $0[number] } }

    private func keep(_ number: Int, _ text: String) -> Int {
        texts.with { $0[number] = text }
        return number
    }

    private func digest(_ text: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 0x100_0000_01b3 }
        return h ^ (h >> 31)
    }
}

let tzTextSubtitles: Set<String> = ["srt", "ass", "ssa", "vtt", "mov_text", "ttml", "sami", "microdvd"]

func tzVideoCodec(_ name: String) -> String {
    switch name.lowercased() {
    case "h265": return "hevc"
    case "avc": return "h264"
    case "mpeg2": return "mpeg2video"
    default: return name.lowercased()
    }
}

func tzTrackCodec(_ name: String?) -> String {
    let low = (name ?? "").lowercased()
    switch low {
    case "subrip": return "srt"
    case "webvtt": return "vtt"
    case "pgssub", "hdmv_pgs_subtitle": return "pgs"
    case "dvdsub", "vobsub": return "dvd_subtitle"
    case "dvbsub": return "dvb_subtitle"
    case "dca", "dca-ma", "dts-hd": return "dts"
    default: return low
    }
}

func tzContainer(_ named: String?, _ path: String?) -> String {
    let names = (named ?? "").lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    let file = path ?? ""
    let ending = file.contains(".") ? String(file.split(separator: ".").last ?? "").lowercased() : ""
    let one = names.contains(ending) ? ending : (names.first ?? ending)
    switch one {
    case "matroska": return "mkv"
    case "m4v": return "mp4"
    case "mpegts", "m2ts", "mts": return "ts"
    default: return one
    }
}

func tzFileName(_ path: String?) -> String? { path?.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) }
