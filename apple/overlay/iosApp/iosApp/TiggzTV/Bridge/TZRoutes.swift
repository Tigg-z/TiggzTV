import Foundation

struct TZAsk {
    let method: String
    let path: [String]
    let query: [String: [String]]
    let body: TZObject
    /// Header names in lower case.
    let headers: [String: String]
    func one(_ name: String) -> String? {
        query[name]?.first.flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
    }
    func header(_ name: String) -> String? { headers[name.lowercased()] }
}

struct TZAnswer {
    let status: Int
    let body: Any?
}

private let tzEnd: TZObject = ["has_more": false]
private let tzRow = 20
private let tzScan = 600

/// Answers Silo's API for one signed-in account on a server that is not Silo.
final class TZRoutes {
    private let server: TZMediaServer
    private let store: TZBridgeStore
    private let numbers: TZNumbers
    private let wire: TZSiloWire
    private let finder: TZTitleFinder
    private let playing: TZPlaying
    private let user: String
    private let seen = TZLocked([String: TZTitle]())
    private let cached = TZLocked<(Date, [TZLibrary])?>(nil)

    init(_ server: TZMediaServer, _ store: TZBridgeStore, _ numbers: TZNumbers, user: String) {
        self.server = server
        self.store = store
        self.numbers = numbers
        self.user = user
        wire = TZSiloWire(numbers: numbers, base: server.base)
        finder = TZTitleFinder(server)
        playing = TZPlaying(server, wire)
        playing.version = { [unowned self] in try self.version($0) }
    }

    /// Where this device keeps this person's own things for this server.
    private var mine: String { user.isEmpty ? server.base : "\(server.base)|\(user)" }

    /// The answer, or nil when Silo has this and the other server does not.
    func answer(_ ask: TZAsk) throws -> TZAnswer? {
        let p = ask.path
        let get = ask.method == "GET"
        func empty(_ extra: TZObject = [:]) -> TZAnswer { ok(extra.merging(["items": [Any]()]) { a, _ in a }) }
        switch p.first {
        case "home": return try home(ask)
        case "library": return try library(ask)
        case "catalog": return try catalog(ask)
        case "watch":
            guard get, p.count == 2 else { return nil }
            return ok(wire.watch(try detail(p[1]), widths(ask)))
        case "playback": return try playback(ask)
        case "user": return get && p[tzAt: 1] == "libraries" ? try libraryList() : nil
        case "progress": return get ? try progress() : nil
        case "sync": return p[tzAt: 1] == "progress" ? try sync(ask) : nil
        case "history": return get ? try history(ask) : nil
        case "watched":
            guard p.count == 2 else { return nil }
            for key in try finder.all(p[1]) { try server.setWatched(key, ask.method != "DELETE") }
            return TZAnswer(status: 204, body: nil)
        case "favorites": return try favorite(ask)
        case "watchlist": return try watchlist(ask)
        case "recommendations": return try recommendations(ask)
        case "settings": return settings(ask)
        case "audio-prefs", "subtitle-prefs", "library-playback-prefs": return get ? empty() : TZAnswer(status: 204, body: nil)
        case "collections": return get && p.count == 1 ? empty(["page": tzEnd]) : nil
        case "images":
            let slots = ["poster", "backdrop", "logo", "still", "photo"]
            return ok(tzMade(["state": "available", "delivery": "direct", "param": "", "sizes": [Any](), "widths": TZObject(),
                            "original_max_width_px": 3840,
                            "slot_width_params": Dictionary(uniqueKeysWithValues: slots.map { ($0, "\($0)_width") })]))
        case "notifications": return get && p[tzAt: 1] == "unread-count" ? ok(["count": 0, "unread_count": 0]) : nil
        default: return nil
        }
    }

    private func ok(_ body: Any) -> TZAnswer { TZAnswer(status: 200, body: body) }

    private func widths(_ ask: TZAsk) -> TZWidths {
        func px(_ name: String, _ usual: Int) -> Int { ask.one(name + "_width").flatMap(Int.init).map { min(max($0, 60), 3840) } ?? usual }
        return TZWidths(poster: px("poster", 400), backdrop: px("backdrop", 1280), still: px("still", 640), logo: px("logo", 600), photo: px("photo", 300))
    }

    // MARK: Libraries and rows

    private func libraries() throws -> [TZLibrary] {
        if let (at, list) = cached.with({ $0 }), -at.timeIntervalSinceNow < 60 { return list }
        let list = try server.libraries()
        cached.with { $0 = (Date(), list) }
        return list
    }

    private func number(_ library: TZLibrary) -> Int { numbers.small("\(server.base)|library|\(library.key)") }

    private func library(numbered text: String?) throws -> TZLibrary? {
        guard let text, let wanted = Int(text) else { return nil }
        guard let found = try libraries().first(where: { number($0) == wanted }) else { throw TZProblem(404, "not_found", "This library is gone.") }
        return found
    }

    private func libraryList() throws -> TZAnswer {
        ok(["items": try libraries().enumerated().map { i, l in
            tzMade(["id": String(number(l)), "name": l.name, "type": l.type, "sort_order": i,
                  "poster_url": l.poster?.replacingOccurrences(of: "{w}", with: "400")])
        }])
    }

    private struct Row {
        let id: String, type: String, title: String
        let library: TZLibrary?
        let load: () throws -> [TZTitle]
    }

    private func homeRows(_ limit: Int) throws -> [Row] {
        var rows = [
            Row(id: "continue", type: "continue_watching", title: "Continue Watching", library: nil) { try self.server.resume(limit) },
            Row(id: "next-up", type: "next_up", title: "Next Up", library: nil) {
                try self.server.nextUp(limit).filter { $0.key != self.store["hidden|\(self.mine)|\($0.seriesKey ?? "")"] }
            },
        ]
        for l in try libraries() {
            rows.append(Row(id: "latest-\(number(l))", type: "recently_added", title: "New in \(l.name)", library: l) {
                try self.server.latest(l.key, limit)
            })
        }
        rows.append(Row(id: "favorites", type: "favorites", title: "Favorites", library: nil) { try self.listed(favorites: true, limit) })
        return rows
    }

    private func kinds(_ l: TZLibrary?) -> Set<TZKind> {
        switch l?.type {
        case "movies": return [.movie]
        case "series": return [.series]
        default: return [.movie, .series]
        }
    }

    private func libraryRows(_ l: TZLibrary, _ limit: Int) -> [Row] {
        func row(_ id: String, _ type: String, _ title: String, _ change: @escaping (inout TZListQuery) -> Void) -> Row {
            Row(id: "\(id)-\(number(l))", type: type, title: title, library: l) {
                var q = TZListQuery()
                change(&q)
                q.library = l.key; q.kinds = self.kinds(l); q.limit = limit
                return try self.server.list(q).items
            }
        }
        return [
            Row(id: "latest-\(number(l))", type: "recently_added", title: "Recently Added", library: l) { try self.server.latest(l.key, limit) },
            row("released", "recently_released", "Recently Released") { $0.sort = "release_date"; $0.descending = true },
            row("top", "custom_filter", "Top Rated") { $0.sort = "rating_imdb"; $0.descending = true; $0.minRating = 7 },
            row("unseen", "custom_filter", "Not Watched Yet") { $0.sort = "random"; $0.watched = false },
        ]
    }

    private func section(_ row: Row, _ w: TZWidths) throws -> TZObject {
        wire.section(row.id, row.type, row.title, remember(try row.load()), w, library: row.library.map(number))
    }

    /// All rows at once. A row the server fails is left out; when all fail, so does the page.
    private func sections(_ rows: [Row], _ w: TZWidths) throws -> TZObject {
        let failure = TZLocked<Error?>(nil)
        let built = tzEach(rows) { row -> TZObject? in
            do { return try self.section(row, w) } catch { failure.with { $0 = error }; return nil }
        }.compactMap { $0 }
        if built.isEmpty, let error = failure.with({ $0 }) { throw error }
        return ["sections": built.filter { !$0.array("items").isEmpty }]
    }

    private func home(_ ask: TZAsk) throws -> TZAnswer? {
        let p = ask.path
        let limit = ask.one("item_limit").flatMap(Int.init).map { min(max($0, 1), 50) } ?? tzRow
        if p[tzAt: 1] == "dismissals" && p.count == 4 {
            let key = try finder.one(p[3])
            if p[2] == "next_up" {
                if let t = try server.byKeys([key]).first { store["hidden|\(mine)|\(t.seriesKey ?? "")"] = t.key }
            } else {
                try server.setPosition(key, 0)
            }
            return TZAnswer(status: 204, body: nil)
        }
        guard ask.method == "GET" else { return nil }
        switch p[tzAt: 1] {
        case "capabilities": return ok(["state": "available", "allowed": true, "section_item_limit_max": 50] as TZObject)
        case "layout": return ok(["sections": try homeRows(limit).map { ["id": $0.id, "section_type": $0.type] }])
        case "sections" where p.count == 2: return ok(try sections(homeRows(limit), widths(ask)))
        case "sections":
            guard let row = try homeRows(tzRow).first(where: { $0.id == p[2] }) else { throw TZProblem.missing }
            return ok(try section(row, widths(ask)))
        default: return nil
        }
    }

    private func library(_ ask: TZAsk) throws -> TZAnswer? {
        let p = ask.path
        if ask.method != "GET" || p.count < 3 { return nil }
        guard let l = try library(numbered: p[1]) else { throw TZProblem.missing }
        let limit = ask.one("item_limit").flatMap(Int.init).map { min(max($0, 1), 50) } ?? tzRow
        if p[2] == "sections" && p.count == 3 { return ok(try sections(libraryRows(l, limit), widths(ask))) }
        if p[2] == "sections" {
            guard let row = libraryRows(l, tzRow).first(where: { $0.id == p[3] }) else { throw TZProblem.missing }
            return ok(try section(row, widths(ask)))
        }
        guard p[2] == "collections" else { return nil }
        // Collections belong to the whole server, so one library shows them, not each.
        let home = try libraries().first { $0.type == "movies" } ?? libraries().first
        let cards = l.key == home?.key ? try server.collections() : []
        return ok(tzMade(["library_id": p[1], "collections": [Any](), "groups": [Any](), "ungrouped": [
            "sort_order": 0,
            "collections": cards.map {
                tzMade(["id": "set-\($0.key)", "title": $0.name, "poster_url": $0.poster?.replacingOccurrences(of: "{w}", with: "400") ?? "",
                      "item_count": $0.count])
            },
        ] as TZObject]))
    }

    // MARK: Titles

    @discardableResult
    private func remember(_ titles: [TZTitle]) -> [TZTitle] { finder.learn(titles); return titles }

    private func detail(_ id: String) throws -> TZTitle {
        let keys = try finder.all(id).sorted()
        var copies = tzEach(Array(keys.prefix(4))) { try self.server.detail($0) }.compactMap { $0 }
        if copies.isEmpty {
            guard let only = try server.detail(keys[0]) else { throw TZProblem.missing }
            copies = [only]
        }
        // A film kept twice, for example in 4K, is one title with more versions.
        var title = copies[0]
        let versions = copies.flatMap(\.versions)
        if !versions.isEmpty { title.versions = versions }
        title.position = copies.map(\.position).max() ?? title.position
        title.played = copies.contains { $0.played }
        remember(copies)
        if !title.versions.isEmpty {
            seen.with { map in
                if map.count > 60 { map.removeAll() }
                for copy in copies { map[copy.key] = copy }
            }
        }
        for v in title.versions { _ = wire.fileNumber(v) }
        return title
    }

    private func version(_ file: Int) throws -> TZVersion {
        let parts = (numbers.text(file) ?? "").split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == server.base else { throw TZProblem.missing }
        let known = seen.with { $0[parts[1]] }
        guard let title = try known ?? server.detail(parts[1]),
              let found = title.versions.first(where: { $0.key == parts[2] }) else { throw TZProblem.missing }
        return found
    }

    private func catalog(_ ask: TZAsk) throws -> TZAnswer? {
        let p = ask.path
        let get = ask.method == "GET"
        let w = widths(ask)
        switch p[tzAt: 1] {
        case nil: return get ? try page(TZQueryReader.fromParameters(ask), w) : nil
        case "query": return try page(TZQueryReader.fromBody(ask.body), w)
        case "items":
            if p[tzAt: 2] == "batch" { return try batch(ask.body.texts("ids"), w) }
            guard get, p.count >= 3 else { return nil }
            if p.count == 3 { return ok(wire.detail(try detail(p[2]), w, inWatchlist: watchlist().contains(p[2]))) }
            switch p[3] {
            case "versions":
                let t = try detail(p[2])
                return ok(["items": t.versions.map { wire.version($0, t) }])
            case "episodes": return ok(["items": try episodes(of: p[2]).map { wire.episode($0, w) }])
            case "collections": return ok(["items": [Any](), "preview_items": [Any]()])
            default: return nil
            }
        case "series":
            guard get else { return nil }
            if p.count == 4 {
                let seasons = remember(try server.seasons(finder.one(p[2]))).tzDistinct { $0.season }
                return ok(["items": seasons.map { wire.season($0, w) }])
            }
            if p.count == 6 {
                let episodes = remember(try server.episodes(finder.one(p[2]), Int(p[4]))).tzUnique().filter { $0.episode != nil }
                return ok(["items": episodes.map { wire.episode($0, w) }])
            }
            return nil
        case "filters": return try filters(ask)
        case "search": return ok(["revision": "bridge", "state": "available", "provider": "bridge"])
        case "people":
            guard get else { return nil }
            if p.count == 2 {
                let found = try ask.one("q").map { try server.people($0, ask.one("limit").flatMap(Int.init) ?? 20) } ?? []
                return ok(["items": found.map { wire.person($0, w) }])
            }
            guard p.count == 3, let key = Int(p[2]).flatMap(numbers.text), let person = try server.person(key) else { throw TZProblem.missing }
            return ok(wire.person(person, w))
        case "letters": return try letters(ask.body)
        default: return nil
        }
    }

    private func episodes(of id: String) throws -> [TZTitle] {
        let key = try finder.one(id)
        guard let title = try server.byKeys([key]).first else { throw TZProblem.missing }
        var found: [TZTitle]
        if title.kind == .season {
            guard let series = title.seriesKey else { throw TZProblem.missing }
            found = try server.episodes(series, title.season)
        } else {
            found = try server.episodes(key, nil)
        }
        return remember(found).tzUnique().filter { $0.episode != nil }
    }

    private func batch(_ ids: [String], _ w: TZWidths) throws -> TZAnswer {
        let wanted = ids.tzDistinct { $0 }
        let keys = wanted.compactMap { try? finder.one($0) }
        let found = Dictionary(remember(try server.byKeys(keys)).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let items = keys.compactMap { found[$0] }
        let had = Set(items.map(TZContentIds.of))
        return ok(["items": items.tzUnique().map { wire.card($0, w) }, "missing_ids": wanted.filter { !had.contains($0) }])
    }

    /// A page of titles. Rules the other server cannot answer are checked here, on the first titles.
    private func page(_ asked: TZQueryReader, _ w: TZWidths) throws -> TZAnswer {
        let offset = asked.cursor.flatMap { Int($0.dropFirst()) } ?? asked.seek ?? 0
        let library = try library(numbered: asked.library)
        var base = TZListQuery()
        base.library = library?.key; base.search = asked.search; base.prefix = asked.prefix
        base.kinds = asked.kinds ?? kinds(library)
        base.sort = asked.sort ?? (asked.search != nil ? "relevance" : "title")
        base.descending = asked.descending
        let listing: TZListing
        switch asked.source {
        case "section":
            let rows = try library.map { libraryRows($0, 50) } ?? homeRows(50)
            guard let row = rows.first(where: { $0.id == asked.section }) else { throw TZProblem.missing }
            let all = try row.load().tzUnique()
            listing = TZListing(items: Array(all.dropFirst(offset).prefix(asked.limit)), total: all.count)
        case "watchlist":
            let all = try cards(watchlist()).filter { (asked.kinds?.contains($0.kind) ?? true) && asked.accepts($0) }
            listing = TZListing(items: Array(asked.sorted(all).dropFirst(offset).prefix(asked.limit)), total: all.count)
        case "user_collection":
            listing = TZListing(items: [], total: 0)
        default:
            var start = base
            switch asked.source {
            case "favorites": start.favorite = true; start.kinds = asked.kinds ?? [.movie, .series]
            case "person":
                guard let key = asked.person.flatMap(Int.init).flatMap(numbers.text) else { throw TZProblem.missing }
                start.person = key
            case "library_collection":
                guard let set = asked.collection else { throw TZProblem.missing }
                start.parent = set.hasPrefix("set-") ? String(set.dropFirst(4)) : set
                start.library = nil
            default: break
            }
            var query = asked.push(start)
            if asked.leftOver.isEmpty {
                query.offset = offset; query.limit = asked.limit
                listing = try server.list(query)
            } else {
                query.limit = tzScan
                let all = try server.list(query).items.filter(asked.accepts)
                listing = TZListing(items: Array(all.dropFirst(offset).prefix(asked.limit)), total: all.count)
            }
        }
        let next = offset + listing.items.count
        let more = !listing.items.isEmpty && next < listing.total
        return ok([
            "items": remember(listing.items).tzUnique().map { wire.card($0, w) }, "total": listing.total, "total_exact": true,
            "window_cursor": "w", "effective_sort": ["field": base.sort, "order": base.descending ? "desc" : "asc"],
            "page": more ? ["has_more": true, "next_cursor": "o\(next)"] as TZObject : tzEnd,
        ] as TZObject)
    }

    private func cards(_ ids: [String]) throws -> [TZTitle] {
        let keys = ids.compactMap { try? finder.one($0) }
        let found = Dictionary(remember(try server.byKeys(keys)).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        return keys.compactMap { found[$0] }
    }

    private func filters(_ ask: TZAsk) throws -> TZAnswer {
        let (genres, ratings) = try server.genres(library(numbered: ask.one("library_id"))?.key)
        if ask.path[tzAt: 2] == "search" {
            let from: [String]
            switch ask.one("facet") {
            case "genre", "genres": from = genres
            case "content_rating", "content_ratings": from = ratings
            default: from = []
            }
            let q = (ask.one("q") ?? "").lowercased()
            return ok(["matches": from.filter { q.isEmpty || $0.lowercased().contains(q) }, "has_more": false] as TZObject)
        }
        var out: TZObject = ["genres": genres, "content_ratings": ratings]
        for name in ["studios", "networks", "countries", "original_languages", "authors", "narrators", "series"] { out[name] = [Any]() }
        return ok(out)
    }

    /// Where each letter starts in a list sorted by name: one count for each letter.
    private func letters(_ body: TZObject) throws -> TZAnswer? {
        let asked = TZQueryReader.fromBody(body)
        if asked.descending { return nil }
        let library = try library(numbered: asked.library)
        var start = TZListQuery()
        start.library = library?.key; start.kinds = asked.kinds ?? kinds(library); start.limit = 1
        let query = asked.push(start)
        if !asked.leftOver.isEmpty { return nil }
        let all = try server.list(query).total
        let names = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
        let counts = tzEach(names) { letter -> Int? in
            var q = query
            q.prefix = letter
            return try self.server.list(q).total
        }
        if counts.contains(where: { $0 == nil }) { return nil }
        let rows = [("#", all - counts.compactMap { $0 }.reduce(0, +))] + zip(names, counts).map { ($0.0, $0.1 ?? 0) }
        var position = 0
        var placed: [(String, Int, Int)] = []
        for (letter, count) in rows where count > 0 {
            placed.append((letter, count, position))
            position += count
        }
        return ok([
            "total": all,
            "letters": placed.map { ["letter": $0.0, "count": $0.1, "position": $0.2] as TZObject },
            "runs": placed.map { ["letter": $0.0, "position": $0.2] as TZObject },
        ] as TZObject)
    }

    // MARK: The viewer's own things

    private func progress() throws -> TZAnswer {
        ok(["page": tzEnd, "items": remember(try server.resume(200)).tzUnique().map {
            ["media_item_id": TZContentIds.of($0), "position_seconds": $0.position, "duration_seconds": $0.seconds,
             "completed": false, "updated_at": $0.lastPlayed ?? "1970-01-01T00:00:00Z"] as TZObject
        }] as TZObject)
    }

    private func sync(_ ask: TZAsk) throws -> TZAnswer {
        ok(["items": try ask.body.list("items").enumerated().map { i, row -> TZObject in
            let id = row.text("media_item_id") ?? ""
            let key = try? finder.one(id)
            let seconds = Double(row.long("position_ms") ?? 0) / 1000, length = Double(row.long("duration_ms") ?? 0) / 1000
            if let key {
                if length > 0 && seconds >= length * 0.9 { try server.setWatched(key, true) } else { try server.setPosition(key, seconds) }
            }
            return tzMade(["index": i, "media_item_id": id, "status": key != nil ? "success" : "error",
                         "failure": key != nil ? nil : ["type": "not_found", "title": "Not found", "status": 404] as TZObject])
        }])
    }

    private func history(_ ask: TZAsk) throws -> TZAnswer {
        let offset = ask.one("cursor").flatMap { Int($0.dropFirst()) } ?? 0
        var q = TZListQuery()
        q.kinds = [.movie, .episode]; q.watched = true; q.sort = "date_viewed"; q.descending = true
        q.offset = offset; q.limit = ask.one("limit").flatMap(Int.init).map { min(max($0, 1), 100) } ?? 40
        let list = try server.list(q)
        let next = offset + list.items.count
        let items = remember(list.items).tzUnique().map { t -> TZObject in
            var card = wire.card(t, widths(ask))
            card["watch"] = ["media_item_id": TZContentIds.of(t), "watched_at": t.lastPlayed ?? "1970-01-01T00:00:00Z",
                             "duration_seconds": t.seconds, "completed": true] as TZObject
            return card
        }
        let more = !list.items.isEmpty && next < list.total
        return ok(["items": items, "page": more ? ["has_more": true, "next_cursor": "o\(next)"] as TZObject : tzEnd] as TZObject)
    }

    private func listed(favorites: Bool, _ limit: Int) throws -> [TZTitle] {
        guard favorites else { return try cards(Array(watchlist().prefix(limit))) }
        var q = TZListQuery()
        q.favorite = true; q.sort = "added_at"; q.descending = true; q.limit = limit
        return try server.list(q).items
    }

    private func favorite(_ ask: TZAsk) throws -> TZAnswer? {
        guard let id = ask.path[tzAt: 1] else { return nil }
        if ask.method != "GET" {
            for key in try finder.all(id) { try server.setFavorite(key, ask.method == "PUT") }
            return TZAnswer(status: 204, body: nil)
        }
        guard let title = try server.byKeys([finder.one(id)]).first, title.favorite else { throw TZProblem.missing }
        return ok(["item_id": id, "added_at": title.added ?? "1970-01-01T00:00:00Z"])
    }

    /// The other servers have no watchlist, so it stays on this device, newest first.
    private func watchlist() -> [String] { (store["watchlist|\(mine)"] ?? "").split(separator: "\n").map(String.init) }

    private func watchlist(_ ask: TZAsk) throws -> TZAnswer? {
        guard let id = ask.path[tzAt: 1] else { return nil }
        let all = watchlist()
        if ask.method == "GET" {
            guard all.contains(id) else { throw TZProblem.missing }
            return ok(["item_id": id, "added_at": "1970-01-01T00:00:00Z"])
        }
        let kept = all.filter { $0 != id }
        store["watchlist|\(mine)"] = (ask.method == "PUT" ? [id] + kept : kept).joined(separator: "\n")
        return TZAnswer(status: 204, body: nil)
    }

    private func recommendations(_ ask: TZAsk) throws -> TZAnswer? {
        guard ask.method == "GET" else { return nil }
        if ask.path[tzAt: 1] == "discover" { return ok(["items": try forYou(widths(ask))]) }
        guard ask.path[tzAt: 1] == "similar", ask.path.count == 3 else { return nil }
        let limit = ask.one("limit").flatMap(Int.init).map { min(max($0, 1), 50) } ?? 12
        let like = remember(try server.similar(finder.one(ask.path[2]), limit)).tzUnique().filter { TZContentIds.of($0) != ask.path[2] }
        return ok(["items": like.prefix(limit).map { wire.card($0, widths(ask)) }])
    }

    /// For You from what was watched last: titles like it that are still unseen.
    private func forYou(_ w: TZWidths) throws -> [TZObject] {
        var q = TZListQuery()
        q.kinds = [.movie, .episode]; q.watched = true; q.sort = "date_viewed"; q.descending = true; q.limit = 20
        let last = Array(try server.list(q).items.tzDistinct { $0.seriesKey ?? $0.key }.prefix(4))
        return tzEach(last) { t -> TZObject? in
            let like = self.remember(try self.server.similar(t.seriesKey ?? t.key, 20)).tzUnique().filter { !$0.played }
            if like.count < 3 { return nil }
            return ["type": "similar", "title": "Because you watched \(t.seriesName ?? t.name)",
                    "key": "like-\(TZContentIds.series(t) ?? TZContentIds.of(t))", "items": like.map { self.wire.card($0, w) }]
        }.compactMap { $0 }
    }

    // MARK: Settings, kept on this device as Silo keeps them on its server

    private func settings(_ ask: TZAsk) -> TZAnswer? {
        let p = ask.path
        if p[tzAt: 1] == "contract" && ask.method == "GET" {
            if p.count == 3 {
                return ok(["api_version": 1, "revision": "bridge", "manifest_revision": 8, "state": "available", "allowed": true, "contract_etag": "bridge", "definition_count": 0,
                           "supports_batched_effective": true, "scopes": [Any](), "client_families": [Any]()] as TZObject)
            }
            return ok(["definitions": [Any]()])
        }
        guard p[tzAt: 1] == "values", p.count == 3 else { return nil }
        let profile = ask.one("profile_id") ?? ask.header("X-Profile-Id")
        if ask.method == "GET" {
            let places = (ask.query["series_ids"] ?? []).map { "profile_series:" + $0 } + (ask.query["library_ids"] ?? []).map { "profile_library:" + $0 }
                + ["profile_device:", "profile_client:", "profile:", "account:"]
            let items = (ask.query["keys"] ?? []).tzDistinct { $0 }.compactMap { key -> TZObject? in
                for place in places {
                    guard let text = store["setting|\(mine)|\(place)|\(key)"], let value = tzParse(Data(text.utf8)) else { continue }
                    let scope = String(place.prefix { $0 != ":" })
                    return ["key": key, "value": value, "source": scope, "scope": scope]
                }
                return nil
            }
            return ok(["revision": 1, "items": items] as TZObject)
        }
        guard let scope = ask.one("scope") else { return nil }
        let place = "setting|\(mine)|\(scope):\(ask.one("series_id") ?? ask.one("library_id") ?? "")|\(p[2])"
        if ask.method == "DELETE" {
            store[place] = nil
            return TZAnswer(status: 204, body: nil)
        }
        let value = ask.body["value"] ?? NSNull()
        store[place] = tzString(value)
        return ok(tzMade([
            "key": p[2], "scope": scope, "value": value, "revision": 1,
            "profile_id": scope != "account" ? profile : nil, "library_id": ask.one("library_id"), "series_id": ask.one("series_id"),
            "device_id": scope == "profile_device" ? ask.header("X-Silo-Device-Id") : nil,
            "client_family": scope == "profile_client" ? ask.header("X-Silo-Client-Family") : nil,
        ]))
    }

    // MARK: Playing

    private func playback(_ ask: TZAsk) throws -> TZAnswer? {
        let p = ask.path
        if p[tzAt: 1] == "capabilities" { return ok(playing.capabilities()) }
        if p[tzAt: 1] == "start" { return TZAnswer(status: 201, body: try playing.start(ask.body)) }
        if p[tzAt: 1] == "route-events" {
            return TZAnswer(status: 202, body: tzMade(["event_id": ask.body.text("event_id"), "outcome": "accepted"]))
        }
        if p.count == 3 && p[2] == "replan" { return ok(try playing.replan(p[1], ask.body)) }
        if p.count == 3 && p[2] == "progress" { return ok(try playing.progress(p[1], ask.body)) }
        if p.count == 2 && ask.method == "DELETE" { return ok(try playing.stop(p[1], ask.body)) }
        return nil
    }
}

/// Finds a server's own title for a Silo id. Titles already shown are known; the rest needs one read of all provider ids.
final class TZTitleFinder {
    private let server: TZMediaServer
    private let known = TZLocked([String: Set<String>]())
    private let read = TZLocked<Date?>(nil)

    init(_ server: TZMediaServer) { self.server = server }

    func learn(_ titles: [TZTitle]) {
        for t in titles {
            note(TZContentIds.of(t), t.key)
            if let key = t.seriesKey, let id = TZContentIds.series(t) { note(id, key) }
        }
    }

    private func note(_ id: String, _ key: String) { known.with { _ = $0[id, default: []].insert(key) } }

    func one(_ id: String) throws -> String { try all(id).sorted()[0] }

    func all(_ id: String) throws -> Set<String> {
        if let found = try lookup(id) { return found }
        throw TZProblem.missing
    }

    private func lookup(_ id: String) throws -> Set<String>? {
        if let found = known.with({ $0[id] }) { return found }
        if id.hasPrefix("local-") { return [String(id.dropFirst(6))] }
        let parts = id.split(separator: "-").map(String.init)
        // episode-<provider>-<id>-<season>-<number> and season-<provider>-<id>-<season>
        let episode = parts.count == 5 && parts[0] == "episode"
        if episode || (parts.count == 4 && parts[0] == "season") {
            guard let series = try lookup("series-\(parts[1])-\(parts[2])"), let number = Int(parts[3]) else { return nil }
            for key in series { learn(episode ? try server.episodes(key, number) : try server.seasons(key)) }
            return known.with { $0[id] }
        }
        try readAll()
        return known.with { $0[id] }
    }

    private func readAll() throws {
        if let at = read.with({ $0 }), -at.timeIntervalSinceNow < 600 { return }
        for t in try server.index() {
            let kind = t.kind.rawValue
            if let v = t.ids.tmdb { note("\(kind)-tmdb-\(v)", t.key) }
            if let v = t.ids.tvdb { note("\(kind)-tvdb-\(v)", t.key) }
            if let v = t.ids.imdb { note("\(kind)-imdb-\(v)", t.key) }
        }
        read.with { $0 = Date() }
    }
}
