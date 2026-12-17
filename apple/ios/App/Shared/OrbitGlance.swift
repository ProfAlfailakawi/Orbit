import Foundation

// MARK: - What the Home Screen widgets show
//
// The server's answer (src/core/orbitWidget.ts) has this shape. Counts, program names and tones, check times, and the last
// day hour by hour. No address, no incident sentence. Foundation only, so the unit tests run it.

struct OrbitGlanceProgram: Codable, Equatable, Hashable, Sendable {
    var id: String
    var name: String
    /// "bad" | "warn" | "ok" | "local"
    var tone: String
    var checked: Int? = nil
}

/// One hour of the day track. An hour nobody looked at is never drawn as healthy.
enum OrbitHour: Equatable, Sendable { case unknown, clear, down }

struct OrbitGlance: Codable, Equatable, Sendable {
    var english: Bool
    var bad: Int
    var warn: Int
    var working: Int
    var total: Int
    var since: Int? = nil
    /// The newest real site check.
    var checked: Int? = nil
    var programs: [OrbitGlanceProgram]
    /// The hour (since 1970) of the last character of `hours`.
    var hour: Int = 0
    var hours: String = ""

    static let limits = GlanceLimits(oldMinutes: 30, expiredMinutes: 120)

    var tone: String { bad > 0 ? "bad" : warn > 0 ? "warn" : total > 0 ? "ok" : "none" }
    var headline: String { OrbitFocus.countsHeadline(bad: bad, warn: warn, total: total, english: english) }

    /// The 24 hours ending with the one `now` is in, oldest first. Hours after the last look are unknown.
    func day(now: Date) -> [OrbitHour] {
        let blank = [OrbitHour](repeating: .unknown, count: 24)
        guard hour > 0, hours.count == 24 else { return blank }
        let shift = max(0, Int(now.timeIntervalSince1970 / 3600) - hour)
        guard shift < 24 else { return blank }
        let seen = hours.map { $0 == "x" ? OrbitHour.down : $0 == "o" ? .clear : .unknown }
        return Array(seen.dropFirst(shift)) + Array(blank.prefix(shift))
    }

    /// A Focus that hides names: counts and dots stay, every name leaves.
    func masked(_ hide: Bool) -> OrbitGlance {
        guard hide else { return self }
        var out = self
        out.programs = programs.map { var p = $0; p.name = ""; return p }
        return out
    }

    /// The chosen program. No choice, or one that is gone, falls back to the one that needs a look most (`missing` says why).
    func program(_ chosen: String?) -> (program: OrbitGlanceProgram?, missing: Bool) {
        guard let chosen, chosen != Self.automatic else { return (programs.first, false) }
        if let found = programs.first(where: { $0.id == chosen }) { return (found, false) }
        return (programs.first, true)
    }
    static let automatic = "auto"

    /// The instant the track moves on by itself, so an unchecked hour appears without a reload.
    static func hourTurns(after now: Date, count: Int = 3) -> [Date] {
        let next = (now.timeIntervalSince1970 / 3600).rounded(.down) * 3600 + 3600
        return (0..<count).map { Date(timeIntervalSince1970: next + Double($0) * 3600) }
    }

    /// Only the app's own briefing is known (not enrolled yet, or the server's reading is switched off): no day, problems only.
    init(briefing b: OrbitBriefing, history: OrbitGlance? = nil) {
        self.init(english: b.english, bad: b.bad, warn: b.warn, working: b.working, total: b.total,
                  programs: b.problems.map { OrbitGlanceProgram(id: $0.name, name: $0.name, tone: $0.tone) },
                  hour: history?.hour ?? 0, hours: history?.hours ?? "")
    }
    init(english: Bool, bad: Int, warn: Int, working: Int, total: Int, since: Int? = nil, checked: Int? = nil,
         programs: [OrbitGlanceProgram], hour: Int = 0, hours: String = "") {
        self.english = english; self.bad = bad; self.warn = warn; self.working = working; self.total = total
        self.since = since; self.checked = checked; self.programs = programs; self.hour = hour; self.hours = hours
    }

    /// The server's reading, unless the app has written something newer since it was fetched.
    static func current(saved: GlanceSaved<OrbitGlance>?, briefing: OrbitBriefing?) -> (reading: OrbitGlance, checkedAt: Date)? {
        if let saved, briefing == nil || saved.checkedAt.addingTimeInterval(5 * 60) >= briefing!.updatedAt { return (saved.reading, saved.checkedAt) }
        return briefing.map { (OrbitGlance(briefing: $0, history: saved?.reading), $0.updatedAt) }
    }
}

enum OrbitGlanceState: Equatable {
    case signedOut
    case reading(OrbitGlance, age: GlanceAge, checkedAt: Date)

    static func of(_ current: (reading: OrbitGlance, checkedAt: Date)?, now: Date) -> OrbitGlanceState {
        guard let current else { return .signedOut }
        return .reading(current.reading, age: OrbitGlance.limits.age(of: current.checkedAt, at: now), checkedAt: current.checkedAt)
    }
    /// The reading while its numbers may still be shown.
    var shown: OrbitGlance? { if case .reading(let g, let age, _) = self, age != .expired { return g }; return nil }
    var english: Bool { if case .reading(let g, _, _) = self { return g.english }; return false }
    var old: Bool { if case .reading(_, .old, _) = self { return true }; return false }
}

enum OrbitGlanceWords {
    static func say(_ ar: String, _ en: String, _ english: Bool) -> String { english ? en : ar }

    /// «14:05», «أمس 14:05» or «12/15»: a fixed moment, so a widget drawn once never goes wrong with time.
    static func stamp(_ at: Date, now: Date, english: Bool, zone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: at), to: calendar.startOfDay(for: now)).day ?? 0
        f.dateFormat = days <= 1 ? "H:mm" : "d/M"
        return days == 1 ? say("أمس ", "Yesterday ", english) + f.string(from: at) : f.string(from: at)
    }

    /// «آخر فحص 14:05», from the newest real site check; honest when there was none.
    static func checked(_ at: Int?, now: Date, english: Bool, zone: TimeZone = .current) -> String {
        guard let at else { return say("لا وقت فحص بعد", "No check time yet", english) }
        return say("آخر فحص ", "Checked ", english) + stamp(Date(timeIntervalSince1970: Double(at)), now: now, english: english, zone: zone)
    }

    /// While something is down: since when it was seen. Otherwise: when the sites were last looked at.
    static func moment(_ g: OrbitGlance, now: Date, zone: TimeZone = .current) -> String {
        if g.bad > 0, let since = g.since {
            return say("رُصد ", "Seen ", g.english) + stamp(Date(timeIntervalSince1970: Double(since)), now: now, english: g.english, zone: zone)
        }
        return checked(g.checked, now: now, english: g.english, zone: zone)
    }

    static func stale(_ checkedAt: Date, now: Date, english: Bool) -> String {
        say("قراءة قديمة · حُدّثت ", "Old reading · updated ", english) + stamp(checkedAt, now: now, english: english)
    }

    static func tone(_ t: String, english: Bool) -> String {
        switch t {
        case "bad": return say("متوقف", "Down", english)
        case "warn": return say("يحتاج نظرة", "Needs a look", english)
        case "ok": return say("يعمل", "Working", english)
        case "local": return say("برنامج محلي", "Local program", english)
        default: return say("لا برامج بعد", "No programs yet", english)
        }
    }

    static func symbol(_ tone: String) -> String {
        switch tone {
        case "bad": return "xmark.diamond.fill"
        case "warn": return "exclamationmark.circle"
        case "ok": return "checkmark.circle.fill"
        default: return "circle.dashed"
        }
    }

    /// The car: one big word or number and one line under it. Counts only.
    static func car(_ g: OrbitGlance) -> (big: String, line: String) {
        if g.bad > 0 { return ("\(g.bad)", say(g.bad == 1 ? "برنامج متوقف" : "متوقفة", "down", g.english)) }
        if g.warn > 0 { return ("\(g.warn)", say("تحتاج نظرة", "need a look", g.english)) }
        if g.total == 0 { return ("—", say("لا برامج بعد", "No programs", g.english)) }
        return ("✓", say("الكل يعمل", "All working", g.english))
    }

    static func downHours(_ n: Int, english: Bool) -> String {
        if english { return n == 0 ? "No outage seen" : n == 1 ? "1 hour with an outage" : "\(n) hours with an outage" }
        switch n {
        case 0: return "لم يُرصد توقف"
        case 1: return "ساعة فيها توقف"
        case 2: return "ساعتان فيهما توقف"
        case 3...10: return "\(n) ساعات فيها توقف"
        default: return "\(n) ساعة فيها توقف"
        }
    }
    /// VoiceOver for the track.
    static func day(_ day: [OrbitHour], english: Bool) -> String {
        let looked = day.filter { $0 != .unknown }.count, down = day.filter { $0 == .down }.count
        return say("آخر 24 ساعة: فُحص في \(looked) ساعة، ", "Last 24 hours: checked in \(looked), ", english) + downHours(down, english: english)
    }
}
