import Foundation

// MARK: - Orbit on the calm charter (Live Activity phase 9, plan section 6.8)
//
// Pure rules, shared by the app and the unit tests (Foundation and the kit's calm rules only: no UIKit, no ActivityKit).
//
// Orbit has one operator and one kind of card: «برنامج متوقف» (an open incident). Its place in the charter:
//  - one card per person: the kit's `LivePriorityEngine` picks it (a single kind, so no «و N غيرها» chip is ever drawn);
//  - hide is remembered per incident (the incident's first-seen time is the event key), and the third hide asks once;
//  - the one sound belongs to the decisive moments (an incident starts or grows, everything recovers) and quiet hours or the
//    alert switch take only the sound away: the person's choices travel to the server as `quiet`, `tz`, `alerts`;
//  - counters (shown, hidden, tapped) stay on the phone, under one static label.
// See apple/LIVE_ACTIVITY.md.

enum OrbitCardKinds {
    /// The one kind this app registers with the calm kit (hide memory, the person's switches, the counters). A static label.
    static let incident = "incident"
    /// A deployment or build the person chose to follow. A switch only: it makes no sound and is not counted.
    static let run = "run"
    static let all: Set<String> = [incident]
    /// The kinds that may make a sound at their decisive moment.
    static let withAlert: Set<String> = [incident]
}

enum OrbitLiveRules {
    /// The incident's identity: the moment this phone first saw it, to the second. A new incident has a new key, so a hide never
    /// outlives its incident; the same incident keeps its key across updates, relaunches and a server start.
    static func eventKey(since: Date) -> String { "i" + String(Int(since.timeIntervalSince1970)) }

    /// The written order for this role (plan 6.8): the open incident comes first, before anything else Orbit could ever say.
    static func candidate(since: Date) -> LiveCandidate {
        LiveCandidate(key: OrbitCardKinds.incident, kind: OrbitCardKinds.incident, priority: .endsSoonest, endsAt: nil, rank: 0,
                      tiebreak: eventKey(since: since), eventKey: eventKey(since: since))
    }

    /// Whether the card may be on the Lock Screen: not switched off in the control centre, not stopped by the person's answer,
    /// and (once it exists) not hidden for this incident.
    static func pick(since: Date, hide: LiveHideMemory, settings: LiveCalmSettings) -> LivePick {
        LivePriorityEngine.pick([candidate(since: since)], hide: hide, settings: settings)
    }

    /// The kind itself is on: the person neither switched it off nor said «stop». (A hide of one incident is not this.)
    static func kindOn(hide: LiveHideMemory, settings: LiveCalmSettings) -> Bool {
        settings.cardAllowed(kind: OrbitCardKinds.incident) && !hide.stopped.contains(OrbitCardKinds.incident)
    }

    // MARK: What the phone tells the server about sound

    /// The same keys the server's `parseLiveCalm` reads (checked by orbit-live-contract.json). Always both, so a choice the
    /// person took back clears the server's copy: `quiet` is «start-end» in minutes since local midnight or «off».
    static func wire(_ settings: LiveCalmSettings, timeZone: TimeZone = .current, now: Date = Date()) -> [String: String] {
        let q = settings.quiet
        let window = q.enabled && q.startMinute != q.endMinute ? "\(normal(q.startMinute))-\(normal(q.endMinute))" : "off"
        return ["quiet": window, "tz": String(timeZone.secondsFromGMT(for: now) / 60),
                "alerts": settings.alertsAllowed(kind: OrbitCardKinds.incident) ? "1" : "0"]
    }

    private static func normal(_ minute: Int) -> Int { ((minute % 1440) + 1440) % 1440 }

    /// What the app says to the server at the decisive moment, by the same verdict the kit gives (used by the app's own updates).
    static func alertVerdict(settings: LiveCalmSettings, now: Date, calendar: Calendar = .current) -> LiveAlertVerdict {
        LiveAlertPolicy.verdict(decisive: true, kindAlertsOn: settings.alertsAllowed(kind: OrbitCardKinds.incident),
                                quiet: settings.quiet, now: now, calendar: calendar)
    }
}

enum OrbitCardWords {
    static func pick(_ english: Bool, _ ar: String, _ en: String) -> String { english ? en : ar }

    /// The one question after the third hide (the kit allows exactly one per kind, ever).
    static func stopQuestion(english: Bool) -> (text: String, stop: String, keep: String) {
        (pick(english, "أخفيت بطاقة «برنامج متوقف» أكثر من مرة. هل نوقفها؟", "You have hidden the stopped-program card a few times. Turn it off?"),
         pick(english, "أوقفها", "Turn off"), pick(english, "أبقِها", "Keep it"))
    }

    /// The control centre's row for the one kind.
    static func kindTitle(english: Bool) -> String { pick(english, "برنامج متوقف", "A program is down") }
    static func kindDetail(english: Bool) -> String {
        pick(english, "تظهر حين يتوقف برنامج، وتختفي حين يعود للعمل.", "Appears when a program stops, and goes when it is back.")
    }
    static func settingsRowTitle(english: Bool) -> String { pick(english, "شاشة القفل", "Lock Screen") }
    static func runTitle(english: Bool) -> String { pick(english, "متابعة نشر أو بناء", "A deployment or build you follow") }
    static func runDetail(english: Bool) -> String {
        pick(english, "بعد أن تختار «متابعة»، حتى تنتهي العملية.", "After you choose to track it, until it finishes.")
    }
    static func pageSummary(english: Bool) -> String {
        pick(english, "تظهر البطاقة حين يتوقف برنامج، أو حين تتابع عملية نشر أو بناء.", "A card appears when a program is down, or while you track a deployment or build.")
    }
    static func pagePrivacy(english: Bool) -> String {
        pick(english, "أعداد وأوقات، بلا روابط ولا بيانات دخول. صوت التنبيه وساعات الهدوء يشملان الإشعار العادي أيضًا.",
             "Counts and times, no links or sign-in details. The alert sound and quiet hours cover the ordinary notification too.")
    }
    static func runsOff(english: Bool) -> String {
        pick(english, "المتابعة على شاشة القفل متوقفة. فعّلها من «شاشة القفل».", "Tracking on the Lock Screen is off. Turn it on in \"Lock Screen\".")
    }
}

// MARK: - What the phone remembers (pure, so it is tested: relaunch, hide, the one question, the counters)

/// The calm charter's memory for Orbit's one kind: the person's switches, the hidden incidents, the counters, the incident
/// last seen, and one question waiting to be asked. Small JSON in UserDefaults through the kit's `LiveCalmStore`; a new
/// `OrbitCalmBook` over the same defaults is a relaunch. One writer, on the main actor (the app's `OrbitCalm`).
struct OrbitCalmBook {
    let store: LiveCalmStore

    init(store: LiveCalmStore) { self.store = store }

    var settings: LiveCalmSettings {
        get { store.load("settings", default: LiveCalmSettings()) }
        nonmutating set { store.save(newValue, "settings") }
    }
    var hideMemory: LiveHideMemory {
        get { store.load("hide", default: LiveHideMemory()) }
        nonmutating set { store.save(newValue, "hide") }
    }
    var metrics: LiveMetrics {
        get { store.load("metrics", default: LiveMetrics()) }
        nonmutating set { store.save(newValue, "metrics") }
    }

    private func number(_ name: String) -> TimeInterval? { store.defaults.object(forKey: "\(store.prefix).calm.\(name)") as? TimeInterval }
    private func set(_ name: String, _ value: TimeInterval?) {
        let key = "\(store.prefix).calm.\(name)"
        if let value { store.defaults.set(value, forKey: key) } else { store.defaults.removeObject(forKey: key) }
    }

    /// The first-seen time of the incident the card is about (seconds since 1970), for a hide that arrives without a card.
    var incidentSince: TimeInterval? { number("since") }
    /// The incident already counted as «shown» (once per incident, whoever started the card).
    private var countedSince: TimeInterval? { number("counted") }

    /// One question waits to be asked (the third hide came while the app was not in front).
    var askPending: Bool {
        get { store.defaults.bool(forKey: "\(store.prefix).calm.askPending") }
        nonmutating set { store.defaults.set(newValue, forKey: "\(store.prefix).calm.askPending") }
    }

    /// The person's own choice for one kind, whatever the page's main switch says (which keeps the choices).
    func chosen(_ kind: String) -> Bool { !settings.disabledCards.contains(kind) }

    func record(_ event: LiveMetrics.Event) {
        var m = metrics
        m.record(event, kind: OrbitCardKinds.incident, allowed: OrbitCardKinds.all)
        metrics = m
    }

    /// The card is on the Lock Screen for this incident (the app started it, or the server did): counted once, remembered.
    func seen(since: Date) {
        let at = since.timeIntervalSince1970.rounded(.down)
        set("since", at)
        guard countedSince != at else { return }
        set("counted", at)
        record(.shown)
    }

    /// «أخفِ» or a swipe. `since` nil: the incident last seen. The third hide of the kind arms the one question.
    @discardableResult
    func hide(since: Date?, now: Date = Date()) -> LiveHideOutcome {
        guard let at = since?.timeIntervalSince1970.rounded(.down) ?? incidentSince else { return .ignored }
        var memory = hideMemory
        let outcome = memory.hide(eventKey: OrbitLiveRules.eventKey(since: Date(timeIntervalSince1970: at)), kind: OrbitCardKinds.incident, now: now)
        hideMemory = memory
        guard outcome != .alreadyHidden, outcome != .ignored else { return outcome }
        record(.hidden)
        if case .askToStop = outcome { askPending = true }
        return outcome
    }

    /// The answer to the one question. «Stop» also switches the card off on the settings page (it reads OFF there, and stays off
    /// until the person turns it on), so the page never shows a card as on that is not coming back.
    func answer(stop: Bool) {
        askPending = false
        var memory = hideMemory
        memory.answerStop(kind: OrbitCardKinds.incident, stop: stop)
        hideMemory = memory
        if stop {
            var s = settings
            s.setCard(OrbitCardKinds.incident, on: false)
            settings = s
        }
    }

    /// The settings page saved an edit. `cardSwitchSeen`: the card switch as the page last showed it. An edit that did not touch the
    /// card switch (quiet hours, the sound switch) leaves the stored switch alone, so a «stop» answered meanwhile stands; only the
    /// switch itself going from off to on takes a «stop» back. Returns the card switch as now stored.
    @discardableResult
    func saveEdit(_ edited: LiveCalmSettings, cardSwitchSeen: Bool) -> Bool {
        var next = edited
        let before = chosen(OrbitCardKinds.incident)
        if !edited.disabledCards.contains(OrbitCardKinds.incident) == cardSwitchSeen {
            next.setCard(OrbitCardKinds.incident, on: before)
        }
        let after = !next.disabledCards.contains(OrbitCardKinds.incident)
        settings = next
        if !before && after { turnedOn() }
        return after
    }

    /// The control centre turned the card back on: a «stop» once answered is taken back too.
    func turnedOn() {
        var s = settings
        if s.disabledCards.contains(OrbitCardKinds.incident) { s.setCard(OrbitCardKinds.incident, on: true); settings = s }
        var memory = hideMemory
        guard memory.stopped.contains(OrbitCardKinds.incident) else { return }
        memory.resume(kind: OrbitCardKinds.incident)
        hideMemory = memory
    }
}
