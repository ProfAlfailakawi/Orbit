import Foundation

// MARK: - The wrist's words (أوربت)
//
// Arabic first, with English; short lines for a glance; Latin digits. Everything here is a fixed word or a number. The only
// free text on the wrist is a program's own name (the operator's own programs, as his iPhone lists them), clipped by the kit.
// The headline and the «X من Y تعمل» line are the Lock Screen card's own words (OrbitLivePhrase), checked by a test.

struct OrbitWristText {
    let arabic: Bool

    static var current: OrbitWristText {
        OrbitWristText(arabic: (Bundle.main.preferredLocalizations.first ?? "ar").hasPrefix("ar"))
    }

    var appName: String { arabic ? "أوربت" : "Orbit" }

    var kit: WatchKitWords {
        WatchKitWords(arabic: arabic, appName: appName, nothingToday: nothingToWatch, nothingShort: nothingShort,
                      dayDone: allWorking, holiday: nothingToWatch)
    }

    // The standard states, in Orbit's nouns (a reading, programs; never «a schedule»)
    var nothingToWatch: String { arabic ? "لا برامج للمراقبة بعد" : "No programs to watch yet" }
    var nothingShort: String { arabic ? "لا برامج" : "No programs" }
    var waiting: String { arabic ? "افتح أوربت على الآيفون" : "Open Orbit on your iPhone" }
    var waitingDetail: String { arabic ? "تصل حالة برامجك إلى الساعة بعد أول فتح." : "Your programs' status comes over after you open it once." }
    var stale: String { arabic ? "لا قراءة حديثة" : "No recent reading" }
    var staleDetail: String { arabic ? "افتح أوربت على الآيفون لتصل." : "Open Orbit on your iPhone to bring it over." }
    var signIn: String { kit.signIn }
    var openOnPhone: String { kit.openOnPhone }
    var openPhoneShort: String { kit.openPhoneShort }
    func lastUpdate(_ when: String) -> String { kit.lastUpdate(when) }

    func card(for day: WatchDay, now: Date, zone: TimeZone) -> WatchKitWords.Lines? {
        switch day {
        case .waiting: return .init(title: waiting, detail: waitingDetail, footnote: nil)
        case .stale(let read), .partial(let read):
            return .init(title: stale, detail: staleDetail, footnote: lastUpdate(kit.when(read, now: now, zone: zone)))
        default: return kit.card(for: day, now: now, zone: zone)
        }
    }

    func shortLine(for day: WatchDay) -> String {
        switch day {
        case .waiting, .stale, .partial: return openPhoneShort
        default: return kit.shortLine(for: day)
        }
    }

    // The reading
    var allWorking: String { arabic ? "كل البرامج تعمل" : "Everything is running" }
    var allBack: String { arabic ? "عادت كل البرامج للعمل" : "All programs are back" }

    /// «برنامج واحد متوقف» / «برنامجان متوقفان» / «3 برامج متوقفة» / «11 برنامجاً متوقفاً» (the Lock Screen card's words).
    func down(_ n: Int) -> String {
        if !arabic { return n == 1 ? "1 program is down" : "\(n) programs are down" }
        switch n {
        case 1: return "برنامج واحد متوقف"
        case 2: return "برنامجان متوقفان"
        case 3...10: return "\(n) برامج متوقفة"
        default: return "\(n) برنامجاً متوقفاً"
        }
    }

    /// «برنامج واحد يحتاج نظرة» / «3 تحتاج نظرة» (the iPhone widgets' words).
    func needLook(_ n: Int) -> String {
        if !arabic { return n == 1 ? "1 needs a look" : "\(n) need a look" }
        return n == 1 ? "برنامج واحد يحتاج نظرة" : "\(n) تحتاج نظرة"
    }

    func working(_ working: Int, of total: Int) -> String { arabic ? "\(working) من \(total) تعمل" : "\(working) of \(total) working" }

    func headline(_ r: OrbitWristNow) -> String {
        if r.recovered { return allBack }
        switch r.level {
        case .bad: return down(r.facts.bad)
        case .warn: return needLook(r.facts.warn)
        case .ok: return allWorking
        case .none: return nothingToWatch
        }
    }

    /// The face's one word: «متوقف» / «تحذير» / «يعمل».
    func levelWord(_ level: OrbitLevel) -> String {
        switch level {
        case .bad: return arabic ? "متوقف" : "Down"
        case .warn: return arabic ? "تحذير" : "Warning"
        case .ok: return arabic ? "يعمل" : "Running"
        case .none: return arabic ? "لا برامج" : "No programs"
        }
    }

    var downTitle: String { arabic ? "متوقفة" : "Down" }
    var slowTitle: String { arabic ? "تحتاج نظرة" : "Need a look" }
    var namesHidden: String { arabic ? "الأسماء مخفية في وضع التركيز" : "Names are hidden in this Focus" }
    var sinceSeen: String { arabic ? "منذ أول رصد" : "Since first seen" }
    var oldReading: String { arabic ? "قراءة قديمة" : "Old reading" }
    func checked(_ clock: String) -> String { arabic ? "فُحص \(clock)" : "Checked \(clock)" }
    var checkOnPhone: String { arabic ? "افحص الآن على الآيفون" : "Check now on iPhone" }
    var programsOnPhone: String { arabic ? "برامجك على الآيفون" : "Your programs on iPhone" }
    var handoffHint: String { arabic ? "ارفع الآيفون: يظهر أوربت جاهزاً." : "Pick up your iPhone: Orbit is waiting there." }
    func more(_ n: Int) -> String { arabic ? "و\(n) غيرها على الآيفون" : "and \(n) more on the iPhone" }

    // Widget gallery
    var faceName: String { arabic ? "أوربت" : "Orbit" }
    var faceDescription: String { arabic ? "هل كل برامجك تعمل؟ نقطة وعدد المتوقف." : "Is everything running? A dot and how many are down." }
    var stackName: String { arabic ? "حالة البرامج" : "Programs status" }
    var stackDescription: String { arabic ? "تصعد في المجموعة الذكية حين يتوقف برنامج." : "Rises in the Smart Stack when a program stops." }

    // Small helpers
    /// «14 د» / «2 س 5 د» for the time since the first sighting (no seconds: nothing on the wrist moves each second).
    func span(_ seconds: TimeInterval) -> String {
        let m = Int(max(seconds, 0) / 60)
        if m < 60 { return arabic ? "\(m) د" : "\(m) min" }
        let h = m / 60, r = m % 60
        if arabic { return r == 0 ? "\(h) س" : "\(h) س \(r) د" }
        return r == 0 ? "\(h) h" : "\(h) h \(r) min"
    }

    func clock(_ date: Date, zone: TimeZone) -> String { WatchKitFreshness.clock(date, zone: zone) }
}
