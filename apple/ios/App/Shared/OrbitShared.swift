import Foundation
import Security
import SwiftUI

// MARK: - Shared between the app and its widget extension
//
// No App Group (it cannot be registered through the App Store Connect API). The app and the widget extension share one keychain
// access group instead, in its `$(AppIdentifierPrefix)` form, which the team wildcard of an automatic profile already covers.
// What is shared holds no token, no cookie and no password: a reading of what the person's own screens already show.

struct OrbitBriefing: Codable, Equatable {
    struct Item: Codable, Equatable { var name: String; var tone: String }
    var account: String
    var updatedAt: Date
    /// "bad" | "warn" | "ok" | "none" (nothing to watch yet).
    var tone: String
    var headline: String
    var detail: String
    var bad: Int
    var warn: Int
    var working: Int
    var total: Int
    /// The worst programs first, at most three.
    var problems: [Item]
    var english: Bool
    /// Destination the widget opens (`orbit://open/<id>`).
    var destination: String
}

enum OrbitLink {
    static let scheme = "orbit"
    static let known = ["orbit", "roster", "account"]
    static func url(_ destination: String) -> URL { URL(string: "\(scheme)://open/\(destination)")! }
    /// `orbit://check`: the widget's «افحص الآن». It opens the overview and asks the page to read again (a read, never a write).
    static let checkURL = URL(string: "\(scheme)://check")!
    static func isCheck(_ url: URL) -> Bool { url.scheme == scheme && url.host == "check" && (url.path.isEmpty || url.path == "/") }
    /// `orbit://open/<id>` -> `<id>`; nothing for any other shape, and never an id the app does not publish.
    static func destination(from url: URL) -> String? {
        guard url.scheme == scheme, url.host == "open" else { return nil }
        let id = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return known.contains(id) ? id : nil
    }
}

enum OrbitShared {
    static let account = "briefing"
    static let service = "com.dralfailakawi.orbit.shared"

    /// Resolved from Info.plist (`$(AppIdentifierPrefix)` is expanded at build time). Nil in unsigned builds.
    static var accessGroup: String? {
        guard let g = Bundle.main.object(forInfoDictionaryKey: "OrbitSharedKeychainGroup") as? String,
              !g.isEmpty, !g.contains("$(") else { return nil }
        return g
    }

    private static func query() -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        if let g = accessGroup { q[kSecAttrAccessGroup as String] = g }
        return q
    }

    static func decode(_ data: Data) -> OrbitBriefing? {
        let d = JSONDecoder(); d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(OrbitBriefing.self, from: data)
    }
    static func encode(_ b: OrbitBriefing) -> Data? {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970
        return try? e.encode(b)
    }

    static func readBriefing() -> OrbitBriefing? {
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return decode(data)
    }

    static func writeBriefing(_ b: OrbitBriefing) {
        guard let data = encode(b) else { return }
        let update: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(query() as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = query()
            add[kSecValueData as String] = data
            // Not carried to another device with a backup.
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func clear() { SecItemDelete(query() as CFDictionary) }

    /// The small widget's «التالي»: which of the (at most three) problems it shows. Wraps; zero when there is none.
    static func nextSpot(_ current: Int, count: Int) -> Int { count > 0 ? (max(0, current) + 1) % count : 0 }
    static func spot(_ stored: Int, count: Int) -> Int { count > 0 ? max(0, stored) % count : 0 }

    // MARK: Focus (a device preference, not account data: it outlives a sign-out)

    private static let focusAccount = "focus"
    private static func focusQuery() -> [String: Any] {
        var q = query()
        q[kSecAttrAccount as String] = focusAccount
        return q
    }

    static func readFocus() -> OrbitFocus {
        var q = focusQuery()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let f = try? JSONDecoder().decode(OrbitFocus.self, from: data) else { return .normal }
        return f
    }

    // MARK: «أخفِ البطاقة» (the Live Activity's own button): this incident stays off the Lock Screen until it is over

    private static let liveHiddenAccount = "live-hidden"
    private static func liveHiddenQuery() -> [String: Any] {
        var q = query()
        q[kSecAttrAccount as String] = liveHiddenAccount
        return q
    }

    static func readLiveHidden() -> Bool {
        var q = liveHiddenQuery()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess
    }

    static func writeLiveHidden(_ hidden: Bool) {
        guard hidden != readLiveHidden() else { return }
        if !hidden { SecItemDelete(liveHiddenQuery() as CFDictionary); return }
        var add = liveHiddenQuery()
        add[kSecValueData as String] = Data("1".utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func writeFocus(_ f: OrbitFocus) {
        guard let data = try? JSONEncoder().encode(f) else { return }
        let update: [String: Any] = [kSecValueData as String: data]
        if SecItemUpdate(focusQuery() as CFDictionary, update as CFDictionary) == errSecItemNotFound {
            var add = focusQuery()
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

// MARK: - Focus filter: what Orbit shows while a Focus (Work, Personal, Sleep…) is on
//
// Set by the person in Settings > Focus > Orbit. Off duty, the Lock Screen and the widgets can stay quiet: counts only, no
// program name, and no incident card. The defaults are Orbit as it always was (the system applies them when the Focus ends).

struct OrbitFocus: Codable, Equatable {
    /// Widgets show counts only: no program name, no server sentence that might hold one.
    var hideNames: Bool
    /// No «برنامج متوقف» card on the Lock Screen and in the Dynamic Island while this Focus is on.
    var quietLockScreen: Bool

    static let normal = OrbitFocus(hideNames: false, quietLockScreen: false)
    var isNormal: Bool { self == .normal }

    /// The widget reading as this Focus lets it show. Names and the server's own sentences leave; counts stay.
    func apply(to b: OrbitBriefing) -> OrbitBriefing {
        guard hideNames else { return b }
        var out = b
        out.problems = []
        out.headline = Self.countsHeadline(bad: b.bad, warn: b.warn, total: b.total, english: b.english)
        out.detail = OrbitLivePhrase.detail(working: b.working, total: b.total, english: b.english)
        return out
    }

    /// «كل البرامج تعمل» / «برنامجان متوقفان» / «3 تحتاج نظرة»: from the counts alone.
    static func countsHeadline(bad: Int, warn: Int, total: Int, english: Bool) -> String {
        if total == 0 && bad == 0 && warn == 0 { return english ? "Orbit" : "أوربت" }
        if bad > 0 { return OrbitLivePhrase.headline(bad: bad, recovered: false, english: english) }
        if warn > 0 { return english ? (warn == 1 ? "1 needs a look" : "\(warn) need a look") : (warn == 1 ? "برنامج واحد يحتاج نظرة" : "\(warn) تحتاج نظرة") }
        return english ? "Everything is running" : "كل البرامج تعمل"
    }
}

/// The app's own tokens (src/app.css: --btn, --bg, --card, the bad/warn/ok inks), not new colours.
enum OrbitPalette {
    static let indigo = Color(red: 0x3F / 255, green: 0x46 / 255, blue: 0xE0 / 255)
    static let ground = Color(red: 0x08 / 255, green: 0x0D / 255, blue: 0x1C / 255)
    static let card = Color(red: 0x13 / 255, green: 0x1A / 255, blue: 0x33 / 255)
    static let ink = Color(red: 0xEE / 255, green: 0xF1 / 255, blue: 0xFF / 255)
    static let muted = Color(red: 0xB4 / 255, green: 0xBD / 255, blue: 0xD8 / 255)
    static let ok = Color(red: 0x8C / 255, green: 0xE6 / 255, blue: 0xB6 / 255)
    static let warn = Color(red: 0xFF / 255, green: 0xD8 / 255, blue: 0x8F / 255)
    static let bad = Color(red: 0xFF / 255, green: 0xB5 / 255, blue: 0xA8 / 255)

    static func tone(_ t: String) -> Color { t == "bad" ? bad : t == "warn" ? warn : t == "ok" ? ok : muted }

    static var field: LinearGradient {
        LinearGradient(colors: [card, ground], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// MARK: - Live Activity: «برنامج متوقف» (an open incident)
//
// Started by the app from the reading it already holds, or by the server (push-to-start, iOS 17.2+) when it first sees a
// program down. Counts and times; the one program's own name only when exactly one is down, only in the unlocked Dynamic
// Island, and never under a Focus that hides names. No link, no account. Updated and ended by the app and by the server's
// runs through the activity's own push token. Shared by the app and the widget extension. See apple/LIVE_ACTIVITY.md.

struct OrbitIncidentState: Codable, Hashable {
    /// Programs down now, programs that are slow to appear, programs working, programs that can be verified.
    var bad: Int
    var warn: Int
    var working: Int
    var total: Int
    /// When the app first saw this incident (not when the outage began, which the app cannot know).
    var since: Date
    var english: Bool
    /// The last reading shows nothing down: shown for a few minutes, then the activity ends.
    var recovered: Bool
    /// Times a program went down today (the server counts them).
    var today: Int? = nil
    /// Minutes from the first sighting to the recovery.
    var minutes: Int? = nil
    /// The real moment the reading showed everything back (the server's run or the app's own end), never a render time. Nil on
    /// any card that did not come from that event: the «رجع يعمل» moment never plays without it.
    var recoveredAt: Date? = nil
    /// The one program that is down.
    var name: String? = nil
    var runProject: String? = nil
    var runWorkflow: String? = nil
    var runPhase: String? = nil
    /// When the sites were last visited for this card («افحص الآن» or the server's wake-up).
    var checked: Date? = nil
}

enum OrbitLivePhrase {
    static func headline(_ state: OrbitIncidentState) -> String {
        if state.recovered && state.warn > 0 {
            return state.english ? "No programs down; \(state.warn) slow" : "لا برامج متوقفة؛ بطيئة: \(state.warn)"
        }
        return headline(bad: state.bad, recovered: state.recovered, english: state.english)
    }
    /// «N برامج متوقفة» with the right Arabic number agreement. Latin digits.
    static func headline(bad: Int, recovered: Bool, english: Bool) -> String {
        if recovered { return english ? "All programs are back" : "عادت كل البرامج للعمل" }
        if english { return bad == 1 ? "1 program is down" : "\(bad) programs are down" }
        switch bad {
        case 1: return "برنامج واحد متوقف"
        case 2: return "برنامجان متوقفان"
        case 3...10: return "\(bad) برامج متوقفة"
        default: return "\(bad) برنامجاً متوقفاً"
        }
    }
    static func detail(working: Int, total: Int, english: Bool) -> String {
        english ? "\(working) of \(total) working" : "\(working) من \(total) تعمل"
    }
    /// «توقف 14 دقيقة» on the recovered card.
    static func downFor(minutes: Int, english: Bool) -> String {
        if english { return minutes < 60 ? "Down for \(minutes) min" : "Down for \(minutes / 60) h \(minutes % 60) min" }
        if minutes >= 60 { return "توقف \(minutes / 60) س و\(minutes % 60) د" }
        switch minutes {
        case 1: return "توقف دقيقة"
        case 2: return "توقف دقيقتين"
        case 3...10: return "توقف \(minutes) دقائق"
        default: return "توقف \(minutes) دقيقة"
        }
    }
    static func today(_ n: Int, english: Bool) -> String { english ? "Outages today: \(n)" : "أعطال اليوم: \(n)" }
    static func checked(_ at: Date, english: Bool, zone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = "H:mm"
        return english ? "Checked \(f.string(from: at))" : "فُحص \(f.string(from: at))"
    }
    /// The second line: the counts, then today's outages, or how long it was down.
    static func second(_ s: OrbitIncidentState) -> String {
        var parts = [detail(working: s.working, total: s.total, english: s.english)]
        if s.recovered, let m = s.minutes { parts.insert(downFor(minutes: m, english: s.english), at: 0) }
        else if let n = s.today, n > 0 { parts.append(today(n, english: s.english)) }
        return parts.joined(separator: " · ")
    }
    /// The whole card as one VoiceOver sentence.
    static func spoken(_ s: OrbitIncidentState, stale: Bool, withName: Bool) -> String {
        LiveSentence.join([
            s.english ? "Orbit" : "أوربت",
            headline(s),
            withName ? (s.name ?? "") : "",
            second(s),
            stale && !s.recovered ? (s.english ? "Old reading" : "قراءة قديمة") : "",
        ], english: s.english)
    }
}

#if canImport(ActivityKit) && os(iOS)
import ActivityKit

@available(iOS 16.1, *)
struct OrbitRunAttributes: ActivityAttributes {
    typealias ContentState = OrbitIncidentState
    var runId: String
}

@available(iOS 16.2, *)
struct OrbitIncidentAttributes: ActivityAttributes {
    typealias ContentState = OrbitIncidentState
    /// Fixed for the life of the activity; the one open incident of this device.
    var kind: String = "incident"
}
#endif

#if canImport(ActivityKit) && os(iOS)
import AppIntents

/// «أخفِ»: the card's own button. Ends the card now and keeps this incident off the Lock Screen until nothing is down any more
/// (the next incident brings a card again). Runs without opening the app (iOS runs a LiveActivityIntent in the app's process),
/// and tells the server natively to forget the card's push token so nothing more is sent to it.
@available(iOS 17.0, *)
struct OrbitHideIncidentIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "أخفِ بطاقة الحادث · Hide the incident card"
    static let description = IntentDescription("يخفي بطاقة «برنامج متوقف» حتى ينتهي الحادث. · Hides the card until the incident is over.")
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        OrbitShared.writeLiveHidden(true)
        if let hide = await MainActor.run(body: { OrbitIntentRouter.hideLive }) { await hide() }
        else { for a in Activity<OrbitIncidentAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) } }
        return .result()
    }
}

/// «افحص الآن»: asks the server to visit the sites again, without opening the app; the card is then updated by push.
@available(iOS 17.0, *)
struct OrbitCheckNowIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "افحص الآن · Check now"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        if let check = await MainActor.run(body: { OrbitIntentRouter.checkNow }) { await check() }
        return .result()
    }
}
#endif

#if os(iOS)
import AppIntents

/// Where an intent that runs in the app (Control Center, the Live Activity) hands over a destination. The app sets this at
/// launch; the widget extension never does (its copy of the intent is only a description for the system).
enum OrbitIntentRouter {
    @MainActor static var open: ((String) -> Void)?
    /// «أخفِ» on the card: end it and have the server forget its token (set by the app).
    @MainActor static var hideLive: (() async -> Void)?
    /// «افحص الآن» on the card (set by the app).
    @MainActor static var checkNow: (() async -> Void)?
}

/// Control Center / Lock Screen / Action button: «المدار», the main live screen. Opens the app on it; changes nothing.
@available(iOS 18.0, *)
struct OpenOrbitLiveIntent: AppIntent {
    static let title: LocalizedStringResource = "افتح المدار · Open the overview"
    static let description = IntentDescription("يفتح شاشة المدار الحيّة في أوربت. · Opens Orbit's live overview.")
    @available(iOS, introduced: 18.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    func perform() async throws -> some IntentResult {
        await MainActor.run { OrbitIntentRouter.open?("orbit") }
        return .result()
    }
}
#endif
