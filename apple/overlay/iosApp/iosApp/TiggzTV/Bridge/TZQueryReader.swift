import Foundation

/// What a page of titles asks for, from the address or from the body of a query.
final class TZQueryReader {
    private struct Rule { let field: String; let op: String; let values: [String] }
    private struct Group { let all: Bool; let rules: [Rule] }

    let source: String
    let library, collection, person, section, search, prefix, sort, cursor: String?
    let descending: Bool
    let seek: Int?
    let limit: Int
    private(set) var kinds: Set<TZKind>?
    private var rest: [Group] = []
    /// The rules that no question to the server can carry.
    var leftOver: [Any] { rest }

    private static let same: Set<String> = ["is", "contains", "in", "any"]

    private init(source: String, library: String?, collection: String?, person: String?, section: String?, search: String?,
                 prefix: String?, sort: String?, descending: Bool, cursor: String?, seek: Int?, limit: Int,
                 type: String?, matchAll: Bool, groups: [TZObject]) {
        self.source = source; self.library = library; self.collection = collection; self.person = person; self.section = section
        self.search = search; self.prefix = prefix; self.sort = sort; self.descending = descending; self.cursor = cursor
        self.seek = seek; self.limit = limit

        var rules: [Group] = groups.map { g in
            Group(all: g.text("match") != "any", rules: g.list("rules").map { r in
                Rule(field: r.text("field") ?? "", op: r.text("op") ?? "", values: Self.values(r["value"]) + r.texts("values"))
            })
        }.filter { !$0.rules.isEmpty }
        if !matchAll && rules.count >= 2 { rules = [Group(all: false, rules: rules.flatMap(\.rules))] }

        func onlyTypes(_ g: Group) -> Bool { g.rules.allSatisfy { $0.field == "type" && $0.op == "is" } && (!g.all || g.rules.count == 1) }
        var picked: [Set<TZKind>] = []
        if let kind = type.flatMap(Self.kind) { picked.append([kind]) }
        picked += rules.filter(onlyTypes).map { g in Set(g.rules.flatMap(\.values).compactMap(Self.kind)) }
        kinds = picked.first.map { first in picked.dropFirst().reduce(first) { $0.intersection($1) } }
        rest = rules.filter { !onlyTypes($0) }
    }

    func push(_ query: TZListQuery) -> TZListQuery {
        var built = query
        rest = rest.filter { g in
            let single = g.rules.count == 1
            if g.rules.allSatisfy({ $0.field == "genre" && Self.same.contains($0.op) }) && (!g.all || single) && built.genres.isEmpty {
                built.genres = g.rules.flatMap(\.values)
                return false
            }
            if g.rules.allSatisfy({ $0.field == "content_rating" && Self.same.contains($0.op) }) && (!g.all || single) && built.contentRatings.isEmpty {
                built.contentRatings = g.rules.flatMap(\.values)
                return false
            }
            if !single && !g.all { return true }
            var trial = built
            for rule in g.rules {
                guard let next = Self.one(rule, trial) else { return true }
                trial = next
            }
            built = trial
            return false
        }
        return built
    }

    private static func one(_ r: Rule, _ query: TZListQuery) -> TZListQuery? {
        var q = query
        let yes: Bool? = r.values.first == "true" ? true : r.values.first == "false" ? false : nil
        let number = r.values.first.flatMap(Double.init)
        switch r.field {
        case "watched": guard r.op == "is", let yes else { return nil }; q.watched = yes
        case "favorited": guard r.op == "is", yes == true else { return nil }; q.favorite = true
        case "in_progress": guard r.op == "is", yes == true else { return nil }; q.inProgress = true
        case "year":
            guard let range = years(r) else { return nil }
            if let old = q.years {
                let low = max(old.lowerBound, range.lowerBound), high = min(old.upperBound, range.upperBound)
                if low > high { return nil }
                q.years = low ... high
            } else { q.years = range }
        case "rating_imdb", "rating_tmdb": guard r.op == "gte", let number else { return nil }; q.minRating = max(number, q.minRating ?? 0)
        case "rating_rt_critic": guard r.op == "gte", let number else { return nil }; q.minCritic = max(Int(number), q.minCritic ?? 0)
        default: return nil
        }
        return q
    }

    private static func years(_ r: Rule) -> ClosedRange<Int>? {
        let v = r.values.compactMap { Double($0).map { Int($0) } }
        guard let first = v.first else { return nil }
        let last = Calendar(identifier: .gregorian).component(.year, from: Date()) + 2
        switch r.op {
        case "is": return first ... first
        case "gte": return first <= last ? first ... last : nil
        case "lte": return first >= 1900 ? 1900 ... first : nil
        case "between": return v.count == 2 && v[0] <= v[1] ? v[0] ... v[1] : nil
        default: return nil
        }
    }

    /// Checks what the server was not asked. A field the other server does not know never fits.
    func accepts(_ t: TZTitle) -> Bool {
        rest.allSatisfy { g in g.all ? g.rules.allSatisfy { fits($0, t) } : g.rules.contains { fits($0, t) } }
    }

    private func fits(_ r: Rule, _ t: TZTitle) -> Bool {
        var texts: [String]?
        switch r.field {
        case "genre": texts = t.genres
        case "studio", "network": texts = t.studios
        case "content_rating": texts = t.contentRating.map { [$0] } ?? []
        case "type": texts = [t.kind.rawValue]
        case "title": texts = [t.name]
        case "keyword":
            let all = "\(t.name) \(t.overview ?? "")"
            return r.values.contains { word in
                all.range(of: "\\b\(NSRegularExpression.escapedPattern(for: word))(?:s|es)?\\b", options: [.regularExpression, .caseInsensitive]) != nil
            }
        case "watched": texts = [t.played ? "true" : "false"]
        case "favorited": texts = [t.favorite ? "true" : "false"]
        case "in_progress": texts = [t.position > 0 ? "true" : "false"]
        default: texts = nil
        }
        if let texts {
            let has = r.values.contains { v in
                texts.contains { r.op == "contains" && r.field != "genre" ? $0.lowercased().contains(v.lowercased()) : $0.lowercased() == v.lowercased() }
            }
            return r.op == "is_not" || r.op == "not_contains" ? !has : has
        }
        let number: Double?
        switch r.field {
        case "year": number = t.year > 0 ? Double(t.year) : nil
        case "runtime": number = t.seconds > 0 ? t.seconds / 60 : nil
        case "rating_imdb", "rating_tmdb": number = t.rating
        case "rating_rt_critic": number = t.criticRating.map(Double.init)
        default: number = nil
        }
        let v = r.values.compactMap(Double.init)
        guard let number, !v.isEmpty else { return false }
        switch r.op {
        case "gte": return number >= v[0]
        case "lte": return number <= v[0]
        case "gt": return number > v[0]
        case "lt": return number < v[0]
        case "between": return v.count == 2 && v[0] <= number && number <= v[1]
        default: return number == v[0]
        }
    }

    func sorted(_ titles: [TZTitle]) -> [TZTitle] {
        let out: [TZTitle]
        switch sort {
        case "title": out = titles.sorted { $0.name.lowercased() < $1.name.lowercased() }
        case "year", "release_date": out = titles.sorted { ($0.released ?? String($0.year)) < ($1.released ?? String($1.year)) }
        case "rating_imdb": out = titles.sorted { ($0.rating ?? 0) < ($1.rating ?? 0) }
        default: return titles
        }
        return descending ? out.reversed() : out
    }

    private static func kind(_ name: String) -> TZKind? {
        switch name.lowercased() {
        case "movie", "movies": return .movie
        case "series", "show", "shows", "tv": return .series
        case "episode", "episodes": return .episode
        default: return nil
        }
    }

    private static func values(_ value: Any?) -> [String] {
        if let list = value as? [Any] { return list.flatMap { values($0) } }
        guard let value, let text = tzText(value), !text.isEmpty else { return [] }
        return [text]
    }

    static func fromParameters(_ ask: TZAsk) -> TZQueryReader {
        let sort = ask.one("sort")
        return TZQueryReader(
            source: ask.one("source") ?? "query", library: ask.one("library_id"), collection: ask.one("collection_id"),
            person: ask.one("person_id"), section: ask.one("section_id"), search: ask.one("q"), prefix: ask.one("name_prefix"),
            sort: sort.map { $0.hasPrefix("-") ? String($0.dropFirst()) : $0 }, descending: sort?.hasPrefix("-") == true,
            cursor: ask.one("cursor").flatMap { $0 == "w" ? nil : $0 }, seek: ask.one("seek").flatMap(Int.init),
            limit: ask.one("limit").flatMap(Int.init).map { min(max($0, 1), 100) } ?? 50, type: ask.one("type"), matchAll: true, groups: [])
    }

    static func fromBody(_ body: TZObject) -> TZQueryReader {
        TZQueryReader(
            source: body.text("source") ?? "query", library: body.text("library_id"), collection: body.text("collection_id"),
            person: body.text("person_id"), section: body.text("section_id"), search: body.text("q"), prefix: body.text("name_prefix"),
            sort: body.text("sort"), descending: body.text("order") == "desc", cursor: body.text("cursor").flatMap { $0 == "w" ? nil : $0 },
            seek: body.int("seek"), limit: body.int("limit").map { min(max($0, 1), 100) } ?? 50, type: body.text("type"),
            matchAll: body.text("match") != "any", groups: body.list("groups"))
    }
}
