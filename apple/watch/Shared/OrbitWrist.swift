import Foundation

// MARK: - What Orbit says on the wrist (the reading, both ends)
//
// The iPhone builds one `WatchSnapshot` (the shared kit's wire format) from the reading its own screens already hold
// (`OData`, published by the signed-in page, the same answer the Home Screen widgets and the Lock Screen card use):
//   • four counts: programs down, programs that need a look, programs working, programs that can be checked;
//   • the names of the programs that are down or need a look, the operator's own programs (at most 24). None when the
//     iPhone's Focus filter says «hide program names» (`OrbitFocus.hideNames`): counts only;
//   • three moments: when the iPhone first saw the open incident, when it saw everything back, when the server last checked.
// Each program crosses as one `WatchItem` (`source` "down" or "slow", `title` its name, nothing else); the counts and moments
// ride in `term` as `o1;b=2;w=1;k=5;t=8;s=..;r=..;c=..` (moments in minutes since 1970, so an id built from them never moves).
// One marker item (`source` "ow") names what the face shows, so the kit spends a complication transfer only when that changes.
// Foundation only, so the unit tests run it. Never on the wrist: an account, a cookie, a token, a link, an error text, a person.

struct OrbitWristFacts: Equatable {
    var bad = 0
    var warn = 0
    var working = 0
    var total = 0
    /// When the iPhone first saw the open incident (not when the outage began, which nobody on the phone can know).
    var downSince: Date?
    /// When the iPhone saw every program back after an incident.
    var recoveredAt: Date?
    /// When the server last checked the programs (`lastCheckAt`).
    var checkedAt: Date?

    static let tag = "o1"

    init(bad: Int = 0, warn: Int = 0, working: Int = 0, total: Int = 0, downSince: Date? = nil, recoveredAt: Date? = nil, checkedAt: Date? = nil) {
        self.bad = Self.count(bad); self.warn = Self.count(warn); self.working = Self.count(working); self.total = Self.count(total)
        self.downSince = downSince.map(Self.minute); self.recoveredAt = recoveredAt.map(Self.minute); self.checkedAt = checkedAt.map(Self.minute)
    }

    static func count(_ n: Int) -> Int { min(max(n, 0), 999) }
    /// Moments cross as whole minutes: the same incident always gives the same id.
    static func minute(_ d: Date) -> Date { Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 60).rounded(.down) * 60) }
    private static func minutes(_ d: Date) -> Int { max(Int((d.timeIntervalSince1970 / 60).rounded(.down)), 0) }

    var term: String {
        var parts = [Self.tag, "b=\(bad)", "w=\(warn)", "k=\(working)", "t=\(total)"]
        if let d = downSince { parts.append("s=\(Self.minutes(d))") }
        if let d = recoveredAt { parts.append("r=\(Self.minutes(d))") }
        if let d = checkedAt { parts.append("c=\(Self.minutes(d))") }
        return parts.joined(separator: ";")
    }

    /// Anything that is not this version's term reads as «no facts» (the plain «open on iPhone» state), never as a guess.
    init?(term: String) {
        let parts = term.split(separator: ";").map(String.init)
        guard parts.first == Self.tag else { return nil }
        var f = OrbitWristFacts()
        for p in parts.dropFirst() {
            let kv = p.split(separator: "=", maxSplits: 1).map(String.init)
            guard kv.count == 2, let n = Int(kv[1]) else { continue }
            let moment = n > 0 ? Date(timeIntervalSince1970: TimeInterval(n) * 60) : nil
            switch kv[0] {
            case "b": f.bad = Self.count(n)
            case "w": f.warn = Self.count(n)
            case "k": f.working = Self.count(n)
            case "t": f.total = Self.count(n)
            case "s": f.downSince = moment
            case "r": f.recoveredAt = moment
            case "c": f.checkedAt = moment
            default: break
            }
        }
        self = f
    }
}

/// One reading of the iPhone, reduced to what the wrist may carry.
struct OrbitWristInput: Equatable {
    var bad: Int
    var warn: Int
    var working: Int
    var total: Int
    /// Names of the programs down now, then of those that need a look, most urgent first (the page's own order).
    var down: [String]
    var slow: [String]
    var checkedAt: Date?
}

/// The open incident as the iPhone saw it, kept between readings (one per device, cleared with the account).
struct OrbitWristIncident: Codable, Equatable {
    var since: Date?
    var recoveredAt: Date?

    /// The next state after a trustworthy reading with `bad` programs down. A failed or cached reading must not call this.
    func next(bad: Int, at now: Date) -> OrbitWristIncident {
        if bad > 0 { return OrbitWristIncident(since: since ?? now, recoveredAt: nil) }
        if since != nil { return OrbitWristIncident(since: nil, recoveredAt: now) }
        return self
    }
}

// MARK: - The iPhone side

enum OrbitWristBuilder {
    static let downSource = "down"
    static let slowSource = "slow"
    static let markerSource = "ow"
    /// At most this many names cross (the kit's own cap is 60).
    static let nameLimit = 24

    /// A signed-in reading. `hideNames` (the iPhone's Focus filter) sends the counts only.
    static func snapshot(_ input: OrbitWristInput, incident: OrbitWristIncident, hideNames: Bool, readAt: Date, now: Date, zone: TimeZone) -> WatchSnapshot {
        let facts = OrbitWristFacts(bad: input.bad, warn: input.warn, working: input.working, total: input.total,
                                    downSince: input.bad > 0 ? incident.since : nil,
                                    recoveredAt: input.bad > 0 ? nil : incident.recoveredAt, checkedAt: input.checkedAt)
        // Every item spans the reading's whole day (in its zone): the same reading read again is the same content, so the kit
        // sends it at most every quarter hour, and its glance (the complication transfer) moves only when the face would.
        // The wrist itself goes by the reading's age, never by these times.
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let dayStart = cal.startOfDay(for: readAt)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(24 * 3600)
        var items: [WatchItem] = []
        if !hideNames {
            let named = input.down.map { (downSource, $0) } + input.slow.map { (slowSource, $0) }
            for (i, pair) in named.prefix(nameLimit).enumerated() {
                let name = pair.1.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                items.append(WatchItem(id: String(format: "p%02d", i + 1), source: pair.0, title: name, code: "", place: "",
                                       start: dayStart, end: dayEnd, count: i + 1))
            }
        }
        // First in the kit's order (same start, «ow-» sorts before «p01»), so the kit's glance follows what the face shows.
        let level = OrbitWrist.level(bad: facts.bad, warn: facts.warn, total: facts.total)
        items.append(WatchItem(id: "ow-\(level.rawValue)-\(facts.bad)-\(facts.warn)", source: markerSource, title: "", code: "", place: "",
                               start: dayStart, end: dayEnd, count: 0))
        return .make(readAt: readAt, sentAt: now, zone: zone, term: facts.term, weekend: false, all: items, badge: nil)
    }
}

// MARK: - The wrist side

enum OrbitLevel: String, Equatable {
    /// Nothing to watch yet (no program that can be checked).
    case none
    case ok, warn, bad
}

/// What the wrist knows at a moment, from a trusted reading.
struct OrbitWristNow: Equatable {
    let level: OrbitLevel
    let facts: OrbitWristFacts
    let down: [String]
    let slow: [String]
    let readAt: Date
    /// Older than the Lock Screen card's own limit (30 minutes): the numbers stay, marked «قراءة قديمة».
    let old: Bool
    /// Every program came back a short while ago (shown for `OrbitWrist.recoveredFor`).
    let recovered: Bool
}

enum OrbitFace: Equatable {
    case reading(OrbitWristNow)
    /// Nothing yet, signed out, or a reading too old to show as today's: the kit's states.
    case state(WatchDay)
}

enum OrbitWrist {
    /// The Lock Screen card turns «قراءة قديمة» after this (OrbitLive.staleAfter).
    static let oldAfter: TimeInterval = 30 * 60
    /// A reading older than this is not shown at all (the kit's `counterTrustFor`, twelve hours).
    static let trustFor: TimeInterval = 12 * 3600
    /// «عادت كل البرامج للعمل» stays this long after the recovery.
    static let recoveredFor: TimeInterval = 30 * 60
    /// «آخر تحديث» appears after this (the kit's `WatchKitFreshness.freshFor`; repeated here because the iPhone builds this file without it).
    static let freshFor: TimeInterval = 15 * 60

    static func level(bad: Int, warn: Int, total: Int) -> OrbitLevel {
        if bad > 0 { return .bad }
        if warn > 0 { return .warn }
        return total > 0 ? .ok : .none
    }

    static func facts(of s: WatchSnapshot?) -> OrbitWristFacts? { s.flatMap { OrbitWristFacts(term: $0.term) } }

    static func names(_ s: WatchSnapshot, source: String) -> [String] {
        s.items.filter { $0.source == source }.sorted { ($0.count, $0.id) < ($1.count, $1.id) }.map(\.title)
    }

    static func age(_ s: WatchSnapshot, at now: Date) -> TimeInterval { max(now.timeIntervalSince(s.readAt), 0) }

    static func face(_ s: WatchSnapshot?, at now: Date) -> OrbitFace {
        guard let s else { return .state(.waiting) }
        if s.status == .signedOut { return .state(.signedOut) }
        guard let f = facts(of: s) else { return .state(.waiting) }
        guard age(s, at: now) <= trustFor else { return .state(.stale(s.readAt)) }
        let recovered = f.bad == 0 && (f.recoveredAt.map { now.timeIntervalSince($0) <= recoveredFor && now >= $0 } ?? false)
        return .reading(OrbitWristNow(level: level(bad: f.bad, warn: f.warn, total: f.total), facts: f,
                                      down: names(s, source: OrbitWristBuilder.downSource), slow: names(s, source: OrbitWristBuilder.slowSource),
                                      readAt: s.readAt, old: age(s, at: now) > oldAfter, recovered: recovered))
    }

    /// When what the faces say changes: the reading turning «old», the recovery note leaving, the reading turning untrusted,
    /// and every quarter of an hour in between (the «منذ» line). `now` comes first.
    static func timelineDates(_ s: WatchSnapshot?, from now: Date, limit: Int = 60) -> [Date] {
        guard let s, s.status == .signedIn else { return [now] }
        var dates: Set<Date> = [s.readAt.addingTimeInterval(freshFor), s.readAt.addingTimeInterval(oldAfter),
                                s.readAt.addingTimeInterval(trustFor).addingTimeInterval(1)]
        if let r = facts(of: s)?.recoveredAt { dates.insert(r.addingTimeInterval(recoveredFor).addingTimeInterval(1)) }
        var t = now.addingTimeInterval(15 * 60)
        while t < s.readAt.addingTimeInterval(trustFor) && dates.count < limit { dates.insert(t); t.addTimeInterval(15 * 60) }
        return [now] + dates.filter { $0 > now }.sorted().prefix(max(limit - 1, 0))
    }

    /// How much the Smart Stack wants the card: an open incident most, then a short while after the recovery, then a look.
    static func relevance(_ s: WatchSnapshot?, at now: Date) -> Float {
        guard case .reading(let r) = face(s, at: now) else { return 0 }
        if r.recovered { return 0.5 }
        switch r.level {
        case .bad: return r.old ? 0.6 : 1
        case .warn: return 0.3
        case .ok, .none: return 0
        }
    }

    /// The spans the Smart Stack should consider: while an incident is open (up to the reading's trust), and the half hour after a recovery.
    static func relevantSpans(_ s: WatchSnapshot?, from now: Date) -> [DateInterval] {
        guard let s, s.status == .signedIn, let f = facts(of: s) else { return [] }
        let trustEnd = s.readAt.addingTimeInterval(trustFor)
        if f.bad > 0, trustEnd > now { return [DateInterval(start: now, end: trustEnd)] }
        if let r = f.recoveredAt, r.addingTimeInterval(recoveredFor) > now {
            return [DateInterval(start: max(r, now), end: r.addingTimeInterval(recoveredFor))]
        }
        return []
    }
}
