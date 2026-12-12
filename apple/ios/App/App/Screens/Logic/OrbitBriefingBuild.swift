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

    struct Entry: Equatable { var id: String; var title: String; var detail: String; var keywords: [String] = [] }

    static func entries(from d: OData) -> [Entry] {
        d.rows.prefix(limit).map { Entry(id: $0.id, title: $0.name, detail: $0.text, keywords: [$0.name, "Orbit", "أوربت"] + statusWords($0.tone)) }
    }

    /// Searching «متوقف» or «down» finds the programs that are down now (both languages, whatever the page's language).
    static func statusWords(_ tone: OTone) -> [String] {
        switch tone {
        case .bad: return ["متوقف", "معطل", "down", "outage"]
        case .warn: return ["بطيء", "تحذير", "slow", "warning"]
        case .ok: return ["يعمل", "سليم", "working", "up"]
        case .local: return ["محلي", "local"]
        }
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
    static func incident(from d: OData, since: Date, now: Date = Date(), hideNames: Bool = false) -> OrbitIncidentState? {
        guard d.loaded, d.stateError == nil, !d.demo, d.count(.bad) > 0 else { return nil }
        let down = d.rows.filter { $0.tone == .bad }
        return OrbitIncidentState(bad: d.count(.bad), warn: d.count(.warn), working: d.working, total: d.verifiable.count,
                                  since: since, english: d.english, recovered: false,
                                  name: !hideNames && down.count == 1 ? String(down[0].name.prefix(60)) : nil)
    }

    /// The card after everything came back: how long it was down, from the first sighting.
    static func recovered(from d: OData, after last: OrbitIncidentState, now: Date = Date()) -> OrbitIncidentState {
        var s = last
        s.bad = 0; s.warn = d.count(.warn); s.working = d.working; s.total = d.verifiable.count; s.recovered = true
        s.name = nil
        s.minutes = max(1, Int((now.timeIntervalSince(last.since) / 60).rounded()))
        s.recoveredAt = now
        return s
    }

    /// `usable` is whether the reading can be trusted at all (loaded, no error, not the demo): an unusable reading changes nothing,
    /// so a failed refresh never ends a real incident nor starts a false one.
    /// `quiet` is a Focus that asked for a quiet Lock Screen: a running card leaves at once and none starts, whatever the reading.
    /// `hidden` is the card's own «أخفِ»: this incident stays off the Lock Screen (no new card) until nothing is down.
    static func decide(usable: Bool, bad: Int, running: Bool, quiet: Bool = false, hidden: Bool = false) -> Decision {
        if quiet { return running ? .end : .none }
        guard usable else { return .none }
        if bad > 0 { return running ? .update : (hidden ? .none : .start) }
        return running ? .recover : .none
    }

    static func usable(_ d: OData) -> Bool { d.loaded && d.stateError == nil && !d.demo }

    /// Only the server's fresh answer may start, update or end the card. A reading from the offline cache is older than what the
    /// server may have pushed to the card since, so it never drives it; and a reading held across a request is replaced by the
    /// newest one (nil when that is cached too).
    static func drivable(_ latest: OData?, stale: Bool) -> OData? { stale ? nil : latest }

    /// «أخفِ» lasts for one incident: a trustworthy reading with nothing down clears it, so the next incident shows again.
    static func clearsHidden(usable: Bool, bad: Int) -> Bool { usable && bad == 0 }

    /// An ActivityKit push token as the server expects it (lowercase hex).
    static func hex(_ token: Data) -> String { token.map { String(format: "%02x", $0) }.joined() }
}

// MARK: - App Intents and Shortcuts (pure, tested): programs as Shortcuts sees them, and where each intent goes

enum OrbitIntentLogic {
    /// One program as the system lists it (Shortcuts, Siri suggestions, Spotlight). The page's own words; the id is the server's.
    struct Program: Equatable { var id: String; var name: String; var detail: String; var tone: OTone }

    /// Every program of the reading, the ones that need a look first (down, slow, working, local), then by name.
    static func programs(from d: OData?) -> [Program] {
        guard let d, d.loaded else { return [] }
        return d.rows
            .map { Program(id: $0.id, name: $0.name, detail: $0.text, tone: $0.tone) }
            .sorted { $0.tone.rank != $1.tone.rank ? $0.tone.rank < $1.tone.rank : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The programs whose name (or id) holds the text, ignoring case, diacritics and Arabic letter forms.
    static func matching(_ text: String, in list: [Program]) -> [Program] {
        let q = fold(text)
        guard !q.isEmpty else { return list }
        return list.filter { fold($0.name).contains(q) || fold($0.id).contains(q) }
    }

    static func lookup(_ ids: [String], in list: [Program]) -> [Program] {
        ids.compactMap { id in list.first { $0.id == id } }
    }

    /// Case, diacritics (harakat included) and the alef/ya/ta-marbuta forms people type interchangeably.
    static func fold(_ s: String) -> String {
        var out = s.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        for (a, b) in [("أ", "ا"), ("إ", "ا"), ("آ", "ا"), ("ى", "ي"), ("ة", "ه")] { out = out.replacingOccurrences(of: a, with: b) }
        // Harakat and tatweel are marks the folding above keeps: drop them.
        out = String(String.UnicodeScalarView(out.unicodeScalars.filter { $0.properties.generalCategory != .nonspacingMark && $0 != "\u{0640}" }))
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func symbol(_ tone: OTone) -> String {
        switch tone {
        case .bad: return "exclamationmark.octagon.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .ok: return "checkmark.circle.fill"
        case .local: return "circle.dashed"
        }
    }

    /// The three screens an intent can open. Raw values are the shell's destination ids (`OrbitLink.known`): never renumber.
    enum Screen: String, CaseIterable { case orbit, roster, account }
}
