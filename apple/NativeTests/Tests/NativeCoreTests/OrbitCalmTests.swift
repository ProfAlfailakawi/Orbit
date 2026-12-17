import XCTest
@testable import NativeKit
@testable import OrbitLogic

/// Phase 9 (Orbit): the calm charter on the incident card, and the mandatory scenarios of the plan (section 10).
final class OrbitCalmTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private func data(_ tones: [OTone]) -> OData {
        OData(account: "operator", demo: false, locale: "ar", loaded: true, stateError: nil,
              rows: tones.enumerated().map { ORow(id: "\($0.offset)", name: "P\($0.offset)", tone: $0.element, text: "") })
    }
    /// A phone's own memory: a fresh defaults domain per test; a second `OrbitCalmBook` over it is a relaunch.
    private func defaults() -> UserDefaults {
        let name = "orbit.calm.test.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        addTeardownBlock { d.removePersistentDomain(forName: name) }
        return d
    }
    private func book(_ d: UserDefaults) -> OrbitCalmBook { OrbitCalmBook(store: LiveCalmStore(prefix: "orbit.live", defaults: d)) }

    // MARK: Rules 1, 2: one card, a written order

    func testTheIncidentIsTheOneCardAndComesFirstWhateverElseWaits() {
        let mine = OrbitLiveRules.candidate(since: t0)
        XCTAssertEqual(mine.kind, "incident"); XCTAssertEqual(mine.priority, .endsSoonest); XCTAssertEqual(mine.rank, 0)
        // Two simultaneous moments for one person: the incident is on the Lock Screen, the other is the chip. (Orbit has one kind
        // today; the second candidate is a stand-in for any kind a later phase adds.)
        let later = LiveCandidate(key: "other", kind: "other", priority: .followOnly, rank: 3, tiebreak: "z", eventKey: "z")
        for order in [[mine, later], [later, mine]] {
            let pick = LivePriorityEngine.pick(order)
            XCTAssertEqual(pick.primary?.kind, "incident")
            XCTAssertEqual(pick.chip(english: false), "و1 غيرها")
            XCTAssertEqual(pick.chip(english: true), "+1 more")
        }
        // Two sightings of the one incident are one card, never two, and no chip.
        let again = OrbitLiveRules.candidate(since: t0)
        let pick = LivePriorityEngine.pick([mine, again])
        XCTAssertEqual(pick.othersCount, 0); XCTAssertNil(pick.chip(english: false))
    }

    // MARK: Rule 6: hide is remembered, per incident; the third asks once

    func testHideThenANewIncidentShowsAgain_andTheSameIncidentNeverReturns() {
        let b = book(defaults())
        let i1 = t0, i2 = t0.addingTimeInterval(3 * 3600)
        XCTAssertNotNil(OrbitLiveRules.pick(since: i1, hide: b.hideMemory, settings: b.settings).primary)
        XCTAssertEqual(b.hide(since: i1), .hidden)
        XCTAssertNil(OrbitLiveRules.pick(since: i1, hide: b.hideMemory, settings: b.settings).primary, "hidden for this incident")
        XCTAssertNotNil(OrbitLiveRules.pick(since: i2, hide: b.hideMemory, settings: b.settings).primary, "a new incident has a new key")
        XCTAssertEqual(b.hide(since: i1), .alreadyHidden, "hiding twice counts once")
    }

    func testTheThirdHideAsksOnce_stopTurnsTheKindOff_andTheControlCentreTurnsItBack() {
        let b = book(defaults())
        XCTAssertEqual(b.hide(since: t0), .hidden)
        XCTAssertEqual(b.hide(since: t0.addingTimeInterval(1000)), .hidden)
        XCTAssertEqual(b.hide(since: t0.addingTimeInterval(2000)), .askToStop(kind: "incident"))
        XCTAssertTrue(b.askPending)
        XCTAssertEqual(b.hide(since: t0.addingTimeInterval(3000)), .hidden, "the question is never asked a second time")
        b.answer(stop: true)
        XCTAssertFalse(b.askPending)
        XCTAssertFalse(OrbitLiveRules.kindOn(hide: b.hideMemory, settings: b.settings))
        XCTAssertNil(OrbitLiveRules.pick(since: t0.addingTimeInterval(9999), hide: b.hideMemory, settings: b.settings).primary)
        b.turnedOn()
        XCTAssertTrue(OrbitLiveRules.kindOn(hide: b.hideMemory, settings: b.settings))
        XCTAssertNotNil(OrbitLiveRules.pick(since: t0.addingTimeInterval(9999), hide: b.hideMemory, settings: b.settings).primary)
    }

    func testStopSwitchesTheCardOffOnThePage_andOnlyTheSwitchItselfTakesItBack() {
        let b = book(defaults())
        for i in 0..<3 { b.hide(since: t0.addingTimeInterval(Double(i) * 1000)) }
        b.answer(stop: true)
        XCTAssertFalse(b.settings.cardAllowed(kind: "incident"), "the page's switch reads OFF after a stop")
        XCTAssertFalse(OrbitLiveRules.kindOn(hide: b.hideMemory, settings: b.settings))
        // The page still shows the switch as ON (it was open before the stop). Editing quiet hours must not undo the stop.
        var edited = LiveCalmSettings()
        edited.quiet = LiveQuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        XCTAssertFalse(b.saveEdit(edited, cardSwitchSeen: true))
        XCTAssertFalse(OrbitLiveRules.kindOn(hide: b.hideMemory, settings: b.settings), "still stopped")
        XCTAssertTrue(b.settings.quiet.enabled, "the quiet hours edit was kept")
        // Turning the card switch on is what takes the stop back.
        var on = b.settings
        on.setCard("incident", on: true)
        XCTAssertTrue(b.saveEdit(on, cardSwitchSeen: false))
        XCTAssertTrue(OrbitLiveRules.kindOn(hide: b.hideMemory, settings: b.settings))
        XCTAssertTrue(b.settings.quiet.enabled)
        // Turning it off by hand also sticks, and an unrelated edit afterwards leaves it off.
        var off = b.settings
        off.setCard("incident", on: false)
        XCTAssertFalse(b.saveEdit(off, cardSwitchSeen: true))
        var alerts = b.settings
        alerts.setAlerts("incident", on: false)
        XCTAssertFalse(b.saveEdit(alerts, cardSwitchSeen: false))
        XCTAssertFalse(b.settings.alertsAllowed(kind: "incident"))
    }

    func testAHideWithoutACardUsesTheIncidentLastSeen() {
        let b = book(defaults())
        XCTAssertEqual(b.hide(since: nil), .ignored, "nothing seen yet: nothing to hide")
        b.seen(since: t0)
        XCTAssertEqual(b.hide(since: nil), .hidden)
        XCTAssertNil(OrbitLiveRules.pick(since: t0, hide: b.hideMemory, settings: b.settings).primary)
    }

    // MARK: Relaunch from memory

    func testRelaunchKeepsEverythingThePersonChose() {
        let d = defaults()
        let first = book(d)
        var calm = LiveCalmSettings()
        calm.quiet = LiveQuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        calm.setAlerts("incident", on: false)
        first.settings = calm
        first.seen(since: t0)
        XCTAssertEqual(first.hide(since: t0), .hidden)
        let relaunched = book(d)   // a new process over the same defaults
        XCTAssertEqual(relaunched.settings, calm)
        XCTAssertNil(OrbitLiveRules.pick(since: t0, hide: relaunched.hideMemory, settings: relaunched.settings).primary, "still hidden")
        XCTAssertEqual(relaunched.metrics.kinds["incident"], LiveKindCounters(shown: 1, hidden: 1, tapped: 0))
        XCTAssertEqual(relaunched.incidentSince, t0.timeIntervalSince1970)
    }

    // MARK: The page's one main switch

    func testTheMainSwitchOffKeepsTheChoicesAndSurvivesARelaunch() {
        let d = defaults()
        let b = book(d)
        var off = b.settings; off.allOff = true
        XCTAssertTrue(b.saveEdit(off, cardSwitchSeen: true), "the card's own switch is untouched")
        let relaunched = book(d)
        XCTAssertFalse(OrbitLiveRules.kindOn(hide: relaunched.hideMemory, settings: relaunched.settings))
        XCTAssertNil(OrbitLiveRules.pick(since: t0, hide: relaunched.hideMemory, settings: relaunched.settings).primary)
        XCTAssertFalse(relaunched.settings.cardAllowed(kind: OrbitCardKinds.run))
        var on = relaunched.settings; on.allOff = false
        XCTAssertTrue(relaunched.saveEdit(on, cardSwitchSeen: true))
        XCTAssertTrue(OrbitLiveRules.kindOn(hide: relaunched.hideMemory, settings: relaunched.settings))
        XCTAssertTrue(relaunched.settings.cardAllowed(kind: OrbitCardKinds.run))
    }

    func testTheMainSwitchDoesNotBringBackACardThePersonSwitchedOff() {
        let b = book(defaults())
        var card = b.settings; card.setCard(OrbitCardKinds.incident, on: false)
        XCTAssertFalse(b.saveEdit(card, cardSwitchSeen: true))
        var off = b.settings; off.allOff = true
        XCTAssertFalse(b.saveEdit(off, cardSwitchSeen: false))
        var on = b.settings; on.allOff = false
        XCTAssertFalse(b.saveEdit(on, cardSwitchSeen: false))
        XCTAssertFalse(OrbitLiveRules.kindOn(hide: b.hideMemory, settings: b.settings))
    }

    // MARK: Rule 12: counters, by one static label

    func testCountersCountEachIncidentOnce_whoeverStartedTheCard() {
        let b = book(defaults())
        b.seen(since: t0); b.seen(since: t0); b.seen(since: t0)            // updates of the same card
        b.seen(since: t0.addingTimeInterval(7200))                          // the next incident (started by the server while closed)
        b.record(.tapped)
        let n = b.metrics.kinds["incident"]
        XCTAssertEqual(n, LiveKindCounters(shown: 2, hidden: 0, tapped: 1))
        XCTAssertEqual(Set(b.metrics.kinds.keys), ["incident"])
        let json = String(decoding: b.metrics.exportJSON(), as: UTF8.self)
        XCTAssertFalse(json.contains("1800000000"), "no time or id leaves the phone")
    }

    // MARK: Rule 3, 9: sound only at a decisive moment; quiet hours and the switch take only the sound

    func testQuietHoursAndTheSwitchDecideTheSound() {
        var calm = LiveCalmSettings()
        let noon = Date(timeIntervalSince1970: 1_800_000_000 + 8 * 3600)
        XCTAssertEqual(OrbitLiveRules.alertVerdict(settings: calm, now: noon), .alert, "nothing chosen: as before")
        calm.setAlerts("incident", on: false)
        XCTAssertEqual(OrbitLiveRules.alertVerdict(settings: calm, now: noon), .silent(.kindMuted))
        calm.setAlerts("incident", on: true)
        calm.quiet = LiveQuietHours(enabled: true, startMinute: 0, endMinute: 24 * 60 - 1)
        XCTAssertEqual(OrbitLiveRules.alertVerdict(settings: calm, now: noon), .silent(.quietHours))
    }

    func testWhatTheServerIsToldIsOnlyTheWindowTheOffsetAndTheSwitch() {
        var calm = LiveCalmSettings()
        let kuwait = TimeZone(secondsFromGMT: 3 * 3600)!
        XCTAssertEqual(OrbitLiveRules.wire(calm, timeZone: kuwait, now: t0), ["quiet": "off", "tz": "180", "alerts": "1"])
        calm.quiet = LiveQuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        calm.setAlerts("incident", on: false)
        XCTAssertEqual(OrbitLiveRules.wire(calm, timeZone: kuwait, now: t0), ["quiet": "1320-420", "tz": "180", "alerts": "0"])
        calm.quiet.startMinute = 7 * 60
        XCTAssertEqual(OrbitLiveRules.wire(calm, timeZone: kuwait, now: t0)["quiet"], "off", "an empty window is no window")
        calm.quiet = LiveQuietHours(enabled: true, startMinute: -60, endMinute: 1500)
        XCTAssertEqual(OrbitLiveRules.wire(calm, timeZone: kuwait, now: t0)["quiet"], "1380-60", "minutes are normalised")
    }

    // MARK: Non-regression: a device that already has a card keeps it

    func testANewPhoneAndAnOldOneBehaveTheSame_nothingChosenMeansTheCardIsOn() {
        let b = book(defaults())
        XCTAssertTrue(OrbitLiveRules.kindOn(hide: b.hideMemory, settings: b.settings))
        XCTAssertNotNil(OrbitLiveRules.pick(since: t0, hide: b.hideMemory, settings: b.settings).primary)
        XCTAssertFalse(b.askPending)
        XCTAssertEqual(b.settings, LiveCalmSettings())
    }

    /// An app update over a running card: the state decoded from what an older build wrote is the same state (no new field).
    func testTheCardStateIsUnchanged_soAnUpdateOverARunningCardCannotBreakIt() throws {
        let old = #"{"bad":2,"warn":1,"working":3,"total":6,"since":800000000,"english":false,"recovered":false,"today":2}"#
        let s = try JSONDecoder().decode(OrbitIncidentState.self, from: Data(old.utf8))
        XCTAssertEqual(s.bad, 2); XCTAssertNil(s.name); XCTAssertNil(s.checked)
        let back = try JSONDecoder().decode(OrbitIncidentState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    // MARK: Scenarios: static for two hours, offline, never a frozen number as fresh

    func testAFrozenReadingIsAlwaysShownAsOld_notFreshNorHidden() {
        let s = OrbitLive.incident(from: data([.bad, .ok]), since: t0)!
        let staleAt = t0.addingTimeInterval(OrbitLive.staleAfter)
        let twoHours = t0.addingTimeInterval(2 * 3600)
        XCTAssertEqual(LiveFreshness.display(staleDate: staleAt, now: t0.addingTimeInterval(60)), .fresh)
        XCTAssertEqual(LiveFreshness.display(staleDate: staleAt, now: staleAt.addingTimeInterval(60)), .old)
        // Two hours without an update: the kit would hide the number; Orbit keeps the last counts but never as current:
        // every layout switches to the «قراءة قديمة» look (tone "none", clock symbol) and says so in words.
        XCTAssertEqual(LiveFreshness.display(staleDate: staleAt, now: twoHours), .hidden)
        let look = OrbitIncidentLook(state: s, stale: true)
        XCTAssertEqual(look.tone, "none"); XCTAssertEqual(look.symbol, "clock.badge.exclamationmark")
        XCTAssertTrue(OrbitLivePhrase.spoken(s, stale: true, withName: false).contains("قراءة قديمة"))
        var en = s; en.english = true
        XCTAssertTrue(OrbitLivePhrase.spoken(en, stale: true, withName: false).contains("Old reading"))
        XCTAssertFalse(OrbitLivePhrase.spoken(s, stale: false, withName: false).contains("قراءة قديمة"))
        // The time since first seen counts by the system's own timer: it cannot freeze at 0:00 (it counts up).
        XCTAssertEqual(OrbitLive.staleAfter, 30 * 60)
    }

    func testOfflineOrCachedReadingsNeverDriveTheCard() {
        let fresh = data([.bad])
        XCTAssertNil(OrbitLive.drivable(fresh, stale: true), "the cached reading while offline")
        XCTAssertNil(OrbitLive.drivable(nil, stale: false))
        XCTAssertEqual(OrbitLive.decide(usable: false, bad: 3, running: false), .none)
        XCTAssertEqual(OrbitLive.decide(usable: false, bad: 0, running: true), .none, "a failed read ends nothing")
    }

    // MARK: Privacy: every word on the Lock Screen

    func testNothingPrivateAndNoZeroClockInAnyWordTheCardCanSay() {
        let questions = [OrbitCardWords.stopQuestion(english: false), OrbitCardWords.stopQuestion(english: true)]
        var lines: [String] = questions.flatMap { [$0.text, $0.stop, $0.keep] }
        lines += [OrbitCardWords.kindTitle(english: false), OrbitCardWords.kindDetail(english: false), OrbitCardWords.kindTitle(english: true),
                  OrbitCardWords.kindDetail(english: true), OrbitCardWords.settingsRowTitle(english: false), OrbitCardWords.runTitle(english: false), OrbitCardWords.runDetail(english: true),
                  OrbitCardWords.pageSummary(english: false), OrbitCardWords.pagePrivacy(english: true), OrbitCardWords.runsOff(english: false)]
        for english in [false, true] {
            for bad in [0, 1, 2, 5, 12] {
                for recovered in [false, true] {
                    var s = OrbitIncidentState(bad: bad, warn: 1, working: 3, total: 9, since: t0, english: english, recovered: recovered, today: 2, name: nil)
                    if recovered { s.minutes = 14 }
                    lines += [OrbitLivePhrase.headline(bad: bad, recovered: recovered, english: english), OrbitLivePhrase.second(s),
                              OrbitLivePhrase.spoken(s, stale: true, withName: false), OrbitLivePhrase.checked(t0, english: english)]
                }
            }
        }
        for line in lines {
            XCTAssertNil(line.range(of: "(^|[^0-9])0:00", options: .regularExpression), line)
            XCTAssertNil(line.range(of: "[٠-٩]", options: .regularExpression), "Latin digits only: \(line)")
            for secret in ["@", "http", "KD", "د.ك", "operator", "P0"] { XCTAssertFalse(line.contains(secret), "\(secret) in \(line)") }
        }
    }
}
