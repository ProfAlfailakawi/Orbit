import Foundation

// MARK: - What the page publishes (src/native/nativeData.ts), as Swift values
//
// The page is the only place that computes a program's status, the summary headline and the text to paste into Claude
// (the web's own buildRows / summarize / buildCopyText), and the only one that holds the session. The native screens read
// the same answer, tolerant of fields it adds later, and show nothing the page did not publish for this person.

enum OTone: String, Codable, Equatable {
    case bad, warn, ok, local
    /// 0 = most urgent first (the web's toneRank).
    var rank: Int { switch self { case .bad: return 0; case .warn: return 1; case .ok: return 2; case .local: return 3 } }
}

struct ORow: Codable, Equatable, Identifiable {
    var id: String
    var name: String
    var tone: OTone
    var text: String
    var needsCopy: Bool
    var early: Bool
    var incidents: Int
    /// The raw technical line the page shortened into `text`; shown only under «التفاصيل».
    var detail: String?

    init(id: String, name: String, tone: OTone, text: String, needsCopy: Bool = false, early: Bool = false, incidents: Int = 0, detail: String? = nil) {
        self.id = id; self.name = name; self.tone = tone; self.text = text; self.needsCopy = needsCopy; self.early = early; self.incidents = incidents; self.detail = detail
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        name = (try? c.decode(String.self, forKey: .name)) ?? id
        // An unknown tone is shown as «not verified» rather than as healthy.
        tone = OTone(rawValue: (try? c.decode(String.self, forKey: .tone)) ?? "") ?? .warn
        text = (try? c.decode(String.self, forKey: .text)) ?? ""
        needsCopy = (try? c.decode(Bool.self, forKey: .needsCopy)) ?? false
        early = (try? c.decode(Bool.self, forKey: .early)) ?? false
        incidents = (try? c.decode(Int.self, forKey: .incidents)) ?? 0
        detail = try? c.decode(String.self, forKey: .detail)
    }
    private enum K: String, CodingKey { case id, name, tone, text, needsCopy, early, incidents, detail }
}

struct OSummary: Codable, Equatable {
    var bad: Int
    var warn: Int
    var tone: String          // "bad" | "warn" | "ok"
    var headline: String
    var buttonLabel: String?
    var reason: String?

    init(bad: Int = 0, warn: Int = 0, tone: String = "ok", headline: String = "", buttonLabel: String? = nil, reason: String? = nil) {
        self.bad = bad; self.warn = warn; self.tone = tone; self.headline = headline; self.buttonLabel = buttonLabel; self.reason = reason
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        bad = (try? c.decode(Int.self, forKey: .bad)) ?? 0
        warn = (try? c.decode(Int.self, forKey: .warn)) ?? 0
        tone = (try? c.decode(String.self, forKey: .tone)) ?? "ok"
        headline = (try? c.decode(String.self, forKey: .headline)) ?? ""
        buttonLabel = try? c.decodeIfPresent(String.self, forKey: .buttonLabel)
        reason = try? c.decodeIfPresent(String.self, forKey: .reason)
    }
    private enum K: String, CodingKey { case bad, warn, tone, headline, buttonLabel, reason }

    var overall: OTone { tone == "bad" ? .bad : tone == "warn" ? .warn : .ok }
}

struct OAlert: Codable, Equatable {
    var tone: String          // "bad" | "warn"
    var text: String
    var isBad: Bool { tone == "bad" }
}

struct OWatch: Codable, Equatable { var stale: Bool; var minutes: Int }
struct OPush: Codable, Equatable { var state: String; var devices: Int }
struct OMine: Codable, Equatable, Identifiable { var id: String; var name: String }

enum OStateError: String, Codable, Equatable { case offline, server }

struct OData: Codable, Equatable {
    var account: String
    var demo: Bool
    var locale: String
    var loaded: Bool
    var stateError: OStateError?
    var stateErrorStatus: Int?
    var rows: [ORow]
    var summary: OSummary
    var lastCheckAt: Double?     // ms since 1970
    var watch: OWatch?
    var token: OAlert?
    var tokenMissing: Bool
    var online: Bool
    var syncing: Bool
    var banner: String?
    var mine: [OMine]
    var push: OPush?
    var themePref: String
    var canPasskeys: Bool
    var canWeekly: Bool

    var identity: String { account }

    init(account: String = "operator", demo: Bool = false, locale: String = "ar", loaded: Bool = true, stateError: OStateError? = nil,
         stateErrorStatus: Int? = nil, rows: [ORow] = [], summary: OSummary = OSummary(), lastCheckAt: Double? = nil, watch: OWatch? = nil,
         token: OAlert? = nil, tokenMissing: Bool = false, online: Bool = true, syncing: Bool = false, banner: String? = nil,
         mine: [OMine] = [], push: OPush? = nil, themePref: String = "auto", canPasskeys: Bool = true, canWeekly: Bool = true) {
        self.account = account; self.demo = demo; self.locale = locale; self.loaded = loaded; self.stateError = stateError
        self.stateErrorStatus = stateErrorStatus; self.rows = rows; self.summary = summary; self.lastCheckAt = lastCheckAt; self.watch = watch
        self.token = token; self.tokenMissing = tokenMissing; self.online = online; self.syncing = syncing; self.banner = banner
        self.mine = mine; self.push = push; self.themePref = themePref; self.canPasskeys = canPasskeys; self.canWeekly = canWeekly
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        account = try c.decode(String.self, forKey: .account)
        demo = (try? c.decode(Bool.self, forKey: .demo)) ?? false
        locale = (try? c.decode(String.self, forKey: .locale)) ?? "ar"
        loaded = (try? c.decode(Bool.self, forKey: .loaded)) ?? false
        stateError = (try? c.decodeIfPresent(String.self, forKey: .stateError)).flatMap { $0 }.flatMap(OStateError.init(rawValue:))
        stateErrorStatus = try? c.decodeIfPresent(Int.self, forKey: .stateErrorStatus)
        rows = (try? c.decode([ORow].self, forKey: .rows)) ?? []
        summary = (try? c.decode(OSummary.self, forKey: .summary)) ?? OSummary()
        lastCheckAt = try? c.decodeIfPresent(Double.self, forKey: .lastCheckAt)
        watch = try? c.decodeIfPresent(OWatch.self, forKey: .watch)
        token = try? c.decodeIfPresent(OAlert.self, forKey: .token)
        tokenMissing = (try? c.decode(Bool.self, forKey: .tokenMissing)) ?? false
        online = (try? c.decode(Bool.self, forKey: .online)) ?? true
        syncing = (try? c.decode(Bool.self, forKey: .syncing)) ?? false
        banner = try? c.decodeIfPresent(String.self, forKey: .banner)
        mine = (try? c.decode([OMine].self, forKey: .mine)) ?? []
        push = try? c.decodeIfPresent(OPush.self, forKey: .push)
        themePref = (try? c.decode(String.self, forKey: .themePref)) ?? "auto"
        canPasskeys = (try? c.decode(Bool.self, forKey: .canPasskeys)) ?? false
        canWeekly = (try? c.decode(Bool.self, forKey: .canWeekly)) ?? false
    }
    private enum K: String, CodingKey {
        case account, demo, locale, loaded, stateError, stateErrorStatus, rows, summary, lastCheckAt, watch, token, tokenMissing
        case online, syncing, banner, mine, push, themePref, canPasskeys, canWeekly
    }

    /// Decodes the page's JSON text; nil when it is not a reading (a gate, nothing, garbage).
    static func decode(_ json: String?) -> OData? {
        guard let json, let data = json.data(using: .utf8) else { return nil }
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], o["gate"] == nil, o["account"] != nil else { return nil }
        return try? JSONDecoder().decode(OData.self, from: data)
    }

    // MARK: Derived (not stored: the page is the source)

    /// Programs that can be verified at all (a local program has no site to check).
    var verifiable: [ORow] { rows.filter { $0.tone != .local } }
    var working: Int { verifiable.filter { $0.tone == .ok }.count }
    func count(_ tone: OTone) -> Int { rows.filter { $0.tone == tone }.count }
    var english: Bool { locale.lowercased().hasPrefix("en") }
}

/// What the page says when there is no reading to give: signed out (or its session ended).
enum OGate {
    static func isOut(_ json: String?) -> Bool {
        guard let json, let data = json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (o["gate"] as? String) == "out"
    }
    /// A gate means the person is no longer the one whose reading is on disk, unless the server never answered about the
    /// session (`checked: false`, still asking or offline).
    static func forgetsReading(_ json: String?) -> Bool {
        guard isOut(json), let data = json?.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (o["checked"] as? Bool) != false
    }
}

// MARK: - Actions and answers

enum OAction: String, CaseIterable {
    case refresh, add, remove, copy, push, pushTest, logout, theme, passkeys
    /// The closed list the page accepts (src/native/nativeData.ts NATIVE_ACTIONS).
    static let allowed: Set<String> = Set(allCases.map(\.rawValue))
}

struct OActionResult: Equatable {
    var ok: Bool
    var code: String?
    var message: String?
    var text: String?

    static func parse(_ raw: Any?) -> OActionResult {
        guard let d = raw as? [String: Any] else { return OActionResult(ok: false, code: "failed") }
        return OActionResult(ok: (d["ok"] as? Bool) ?? false, code: d["code"] as? String, message: d["message"] as? String, text: d["text"] as? String)
    }

    /// The words a person sees when an action did not go through: never a bare code such as `not-allowed` or `NATIVE_REQUEST_FAILED`.
    /// The page's own sentence wins when it is one in the screen's language; otherwise the code is mapped, and an unknown code
    /// falls back to the general line.
    func friendly(english: Bool) -> String {
        func say(_ ar: String, _ en: String) -> String { english ? en : ar }
        if let m = message?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty {
            let arabic = m.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) }
            // One word of ASCII with a separator, or in capitals, is a code, not a sentence (`not-allowed`, `NOT_FOUND`).
            let bare = !m.contains(where: \.isWhitespace) && m.allSatisfy(\.isASCII) && (m.contains(where: { "_-:".contains($0) }) || m == m.uppercased())
            if !bare, arabic != english { return m }
        }
        switch (code ?? "").lowercased() {
        case "busy": return say("الإجراء السابق ما زال يعمل. انتظر لحظة.", "The previous action is still running. Wait a moment.")
        case "not-allowed", "native_request_not_allowed":
            return say("هذا الإجراء غير متاح من هذه الشاشة. افتح الصفحة وأعد المحاولة.", "This action is not available from this screen. Open the page and try again.")
        case "unauthorized", "forbidden", "session":
            return say("انتهت الجلسة. ادخل مرة أخرى.", "Your session ended. Sign in again.")
        case "offline", "timeout", "native_request_failed":
            return say("تعذّر الوصول إلى الصفحة الآن. تحقق من الاتصال وأعد المحاولة.", "Could not reach the page right now. Check the connection and try again.")
        default: return say("تعذّر إكمال الإجراء.", "Could not complete the action.")
        }
    }
}

/// The routes the page lets a native screen read (src/native/nativeData.ts ALLOWED). Same shapes the web accepts:
/// the method in either case, a query string that never changes which route it is.
enum ORequest {
    static func isAllowed(method: String, path: String) -> Bool {
        guard path.hasPrefix("/api/") else { return false }
        let bare = String(path.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        if bare.contains("..") || bare.contains("//") || bare.contains("\\") { return false }
        switch method.uppercased() {
        case "GET": return bare == "/api/logos" || bare == "/api/weekly-report"
        case "POST": return bare == "/api/explain" || bare == "/api/push/live-device" || bare == "/api/widget/enroll"
        default: return false
        }
    }
}

/// «اشرح»: the server's reading of one program's problem.
struct OExplanation: Codable, Equatable {
    var mode: String
    var urgency: String
    var meaning: String
    var action: String
    var text: String?

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        mode = (try? c.decode(String.self, forKey: .mode)) ?? "rules"
        urgency = (try? c.decode(String.self, forKey: .urgency)) ?? ""
        meaning = (try? c.decode(String.self, forKey: .meaning)) ?? ""
        action = (try? c.decode(String.self, forKey: .action)) ?? ""
        text = try? c.decodeIfPresent(String.self, forKey: .text)
    }
    init(mode: String = "rules", urgency: String, meaning: String, action: String, text: String? = nil) {
        self.mode = mode; self.urgency = urgency; self.meaning = meaning; self.action = action; self.text = text
    }
    private enum K: String, CodingKey { case mode, urgency, meaning, action, text }

    enum Level { case hot, mid, low }
    var level: Level { urgency == "عاجلة" ? .hot : urgency == "مهمة" ? .mid : .low }
}

// MARK: - The web's phrases, ported and tested against its own outputs (src/core/fleetStatus.ts)

enum OPhrase {
    /// «آخر فحص» (lastCheckLabel). Latin digits in both languages.
    static func lastCheck(at ms: Double?, now: Double, english: Bool = false) -> String {
        guard let ms else { return english ? "Not checked yet" : "لم يُفحص بعد" }
        let minutes = max(0, Int(((now - ms) / 60_000).rounded()))
        if english {
            if minutes < 1 { return "Last check: now" }
            if minutes < 60 { return "Last check: \(minutes) min ago" }
            let h = Int((Double(minutes) / 60).rounded())
            if h < 24 { return "Last check: \(h) h ago" }
            let d = Int((Double(h) / 24).rounded())
            return "Last check: \(d) d ago"
        }
        if minutes < 1 { return "آخر فحص: الآن" }
        if minutes < 60 { return "آخر فحص: قبل " + (minutes == 1 ? "دقيقة" : minutes == 2 ? "دقيقتين" : minutes <= 10 ? "\(minutes) دقائق" : "\(minutes) دقيقة") }
        let hours = Int((Double(minutes) / 60).rounded())
        if hours < 24 { return "آخر فحص: قبل " + (hours == 1 ? "ساعة" : hours == 2 ? "ساعتين" : hours <= 10 ? "\(hours) ساعات" : "\(hours) ساعة") }
        let days = Int((Double(hours) / 24).rounded())
        return "آخر فحص: قبل " + (days == 1 ? "يوم" : days == 2 ? "يومين" : days <= 10 ? "\(days) أيام" : "\(days) يومًا")
    }

    /// minutesPhrase: «منذ 3 أيام» style spans.
    static func span(minutes: Int, english: Bool = false) -> String {
        if english {
            if minutes < 60 { return "\(minutes) min" }
            let h = Int((Double(minutes) / 60).rounded())
            if h < 24 { return "\(h) h" }
            return "\(Int((Double(h) / 24).rounded())) d"
        }
        if minutes < 60 { return "\(minutes) دقيقة" }
        let hours = Int((Double(minutes) / 60).rounded())
        if hours < 24 { return hours == 1 ? "ساعة" : hours == 2 ? "ساعتين" : hours <= 10 ? "\(hours) ساعات" : "\(hours) ساعة" }
        let days = Int((Double(hours) / 24).rounded())
        return days == 1 ? "يوم" : days == 2 ? "يومين" : days <= 10 ? "\(days) أيام" : "\(days) يومًا"
    }

    /// Device counts in natural Arabic (src/lib/devicesPhrase.ts).
    static func devices(_ n: Int, english: Bool = false) -> String {
        if english { return n == 1 ? "1 device" : "\(n) devices" }
        if n == 1 { return "جهاز واحد" }
        if n == 2 { return "جهازين" }
        return n <= 10 ? "\(n) أجهزة" : "\(n) جهازًا"
    }
}

// MARK: - «إضافة برنامج»: the page re-checks everything; this gives the same words while typing

enum OAddCheck: Equatable {
    case ok(name: String, link: String)
    case problem(String)

    static func validate(name rawName: String, link rawLink: String, english: Bool = false) -> OAddCheck {
        func say(_ ar: String, _ en: String) -> String { english ? en : ar }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count < 2 { return .problem(say("اكتب اسم البرنامج أولاً.", "Type the program's name first.")) }
        let link = rawLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: link), let comps = URLComponents(url: url, resolvingAgainstBaseURL: false), let scheme = comps.scheme, comps.host != nil else {
            return .problem(say("اكتب رابطاً صحيحاً يبدأ بـ https://", "Type a valid link that starts with https://"))
        }
        if scheme.lowercased() != "https" || (comps.host ?? "").isEmpty || comps.user != nil || comps.password != nil {
            return .problem(say("الرابط لازم يكون آمناً ويبدأ بـ https://", "The link must be secure and start with https://"))
        }
        if (comps.host ?? "").lowercased() == "github.com" {
            let parts = comps.path.split(separator: "/", omittingEmptySubsequences: true)
            if parts.count != 2 { return .problem(say("انسخ رابط المستودع مثل github.com/owner/project", "Copy the repository link, like github.com/owner/project")) }
        }
        return .ok(name: name, link: link)
    }
}

// MARK: - Program avatars: the web's own monogram (src/components/Dashboard.tsx Avatar), so colours match

enum OAvatar {
    /// `hash` of the web: h = h * 31 + code unit (UTF-16, as JS), starting at 7, kept to 32 bits.
    static func hash(_ text: String) -> UInt32 {
        var h: UInt32 = 7
        for u in text.utf16 { h = h &* 31 &+ UInt32(u) }
        return h
    }
    static func hue(codeName: String) -> Double { Double(hash(codeName) % 360) }

    /// First letter or digit of the displayed name (a demo prefix is skipped), upper-cased; «•» when there is none.
    static func letter(_ name: String) -> String {
        var n = name
        if let r = n.range(of: "^DEMO[-_ ]", options: [.regularExpression, .caseInsensitive]) { n.removeSubrange(r) }
        if let ch = n.first(where: { $0.isLetter || $0.isNumber }) { return String(ch).uppercased() }
        return "•"
    }

    /// `data:image/...;base64,...` → bytes (the server sends logos this way).
    static func imageData(fromDataURI uri: String) -> Data? {
        guard uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") else { return nil }
        let header = uri[uri.startIndex..<comma]
        guard header.contains("image/"), header.contains("base64") else { return nil }
        return Data(base64Encoded: String(uri[uri.index(after: comma)...]), options: .ignoreUnknownCharacters)
    }
}

// MARK: - Filtering the roster

enum OFilter: String, CaseIterable, Identifiable {
    case all, bad, warn, ok, local
    var id: String { rawValue }
    func matches(_ row: ORow) -> Bool {
        switch self { case .all: return true; case .bad: return row.tone == .bad; case .warn: return row.tone == .warn; case .ok: return row.tone == .ok; case .local: return row.tone == .local }
    }
    static func apply(_ f: OFilter, query: String, to rows: [ORow]) -> [ORow] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return rows.filter { f.matches($0) && (q.isEmpty || $0.name.lowercased().contains(q) || $0.text.lowercased().contains(q)) }
    }
}
