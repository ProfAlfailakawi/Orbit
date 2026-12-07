import Foundation

// MARK: - The widget's reading, built from what the page published (nothing new is asked of the server)

enum OrbitBriefingBuild {
    /// Nil until the page has a real reading (a failed or empty first load must not blank a good one the widget already holds).
    static func make(from d: OData, now: Date = Date()) -> OrbitBriefing? {
        guard d.loaded, d.stateError == nil else { return nil }
        let urgent = d.rows.filter { $0.tone == .bad || $0.tone == .warn }.sorted { $0.tone.rank < $1.tone.rank }
        let bad = d.count(.bad), warn = d.count(.warn)
        let tone = d.rows.isEmpty ? "none" : bad > 0 ? "bad" : warn > 0 ? "warn" : "ok"
        let detail = (d.summary.reason?.isEmpty == false ? d.summary.reason : nil) ?? urgent.first?.text ?? ""
        return OrbitBriefing(
            account: d.identity, updatedAt: now, tone: tone,
            headline: d.summary.headline.isEmpty ? (d.english ? "Orbit" : "أوربت") : d.summary.headline,
            detail: detail, bad: bad, warn: warn, working: d.working, total: d.verifiable.count,
            problems: urgent.prefix(3).map { OrbitBriefing.Item(name: $0.name, tone: $0.tone.rawValue) },
            english: d.english, destination: urgent.isEmpty ? "orbit" : "roster")
    }
}

/// Words the shell itself shows (tabs, menus, shortcuts, Spotlight), in the page's language. The page only ever publishes Arabic
/// labels for its destinations, so the shell names the ones it knows and keeps whatever else the page sends.
enum OrbitShellText {
    static func label(id: String, fallback: String, english: Bool) -> String {
        guard english else { return fallback }
        switch id {
        case "orbit": return "Orbit"
        case "roster": return "Programs"
        case "account": return "Account"
        default: return fallback
        }
    }
    static func say(_ ar: String, _ en: String, english: Bool) -> String { english ? en : ar }
}

/// What goes into Spotlight and notification buttons: names the page itself published for the signed-in person, nothing else.
enum OrbitSpotlight {
    static let domain = "orbit.programs"
    static let programPrefix = "prog:"
    static let notificationCategory = "ORBIT_ALERT"
    static let limit = 100

    struct Entry: Equatable { var id: String; var title: String; var detail: String }

    static func entries(from d: OData) -> [Entry] {
        d.rows.prefix(limit).map { Entry(id: $0.id, title: $0.name, detail: $0.text) }
    }

    /// The widget reading without its time stamp: only a real change should wake the widgets.
    static func sameReading(_ a: OrbitBriefing?, _ b: OrbitBriefing?) -> Bool {
        guard var x = a, var y = b else { return a == nil && b == nil }
        x.updatedAt = .distantPast; y.updatedAt = .distantPast
        return x == y
    }
}

// MARK: - Live Activity decisions (pure, tested): when an incident starts, changes and ends

enum OrbitLive {
    /// A reading that is later than this is no longer news: the activity shows as stale on the Lock Screen.
    static let staleAfter: TimeInterval = 30 * 60
    /// How long «everything is back» stays on the Lock Screen before it leaves.
    static let recoveredStays: TimeInterval = 5 * 60

    enum Decision: Equatable { case none, start, update, recover, end }

    /// The incident this reading shows, or nil. Only a real, loaded reading of a real account that has a program down.
    static func incident(from d: OData, since: Date, now: Date = Date()) -> OrbitIncidentState? {
        guard d.loaded, d.stateError == nil, !d.demo, d.count(.bad) > 0 else { return nil }
        return OrbitIncidentState(bad: d.count(.bad), warn: d.count(.warn), working: d.working, total: d.verifiable.count,
                                  since: since, english: d.english, recovered: false)
    }

    /// `usable` is whether the reading can be trusted at all (loaded, no error, not the demo): an unusable reading changes nothing,
    /// so a failed refresh never ends a real incident nor starts a false one.
    static func decide(usable: Bool, bad: Int, running: Bool) -> Decision {
        guard usable else { return .none }
        if bad > 0 { return running ? .update : .start }
        return running ? .recover : .none
    }

    static func usable(_ d: OData) -> Bool { d.loaded && d.stateError == nil && !d.demo }
}
