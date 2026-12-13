import XCTest
@testable import OrbitLogic
@testable import WatchLogic

/// What Orbit says on the wrist: the reading the iPhone sends, the face, the seven states, the two taps, and the words
/// (the Lock Screen card's own). The mandatory scenarios of spec §11.3 each have a test here.
private struct NotAReading: Error {}

final class OrbitWristTests: XCTestCase {
    private let zone = TimeZone(identifier: "Asia/Kuwait")!
    /// 2027-01-15 11:00 in Kuwait.
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func input(bad: Int = 0, warn: Int = 0, working: Int = 7, total: Int = 7, down: [String] = [], slow: [String] = [],
                       checkedAt: Date? = nil) -> OrbitWristInput {
        OrbitWristInput(bad: bad, warn: warn, working: working, total: total, down: down, slow: slow, checkedAt: checkedAt)
    }

    private func snapshot(_ i: OrbitWristInput, _ incident: OrbitWristIncident = OrbitWristIncident(), hideNames: Bool = false,
                          readAt: Date? = nil, now: Date? = nil) -> WatchSnapshot {
        OrbitWristBuilder.snapshot(i, incident: incident, hideNames: hideNames, readAt: readAt ?? t0, now: now ?? t0, zone: zone)
    }

    private func reading(_ s: WatchSnapshot?, at now: Date) throws -> OrbitWristNow {
        guard case .reading(let r) = OrbitWrist.face(s, at: now) else {
            XCTFail("not a reading: \(OrbitWrist.face(s, at: now))")
            throw NotAReading()
        }
        return r
    }

    // MARK: The facts on the wire

    func testFactsRoundTripAndStayWithinTheKitsSixtyCharacters() {
        let f = OrbitWristFacts(bad: 2, warn: 1, working: 6, total: 9, downSince: t0, recoveredAt: nil, checkedAt: t0.addingTimeInterval(-90))
        XCTAssertEqual(OrbitWristFacts(term: f.term), f)
        let worst = OrbitWristFacts(bad: 5000, warn: 5000, working: 5000, total: 5000, downSince: t0, recoveredAt: t0, checkedAt: t0)
        XCTAssertEqual(worst.bad, 999)
        XCTAssertLessThanOrEqual(worst.term.count, 60, "the kit clips the term at 60")
        XCTAssertEqual(OrbitWristFacts(term: worst.term), worst)
    }

    func testMomentsCrossAsWholeMinutesSoAnIdNeverMoves() {
        let a = OrbitWristFacts(downSince: t0.addingTimeInterval(5))
        let b = OrbitWristFacts(downSince: t0.addingTimeInterval(40))
        XCTAssertEqual(a.downSince, b.downSince)
    }

    func testAForeignTermReadsAsNothing() {
        XCTAssertNil(OrbitWristFacts(term: "w1;d=15"))
        XCTAssertNil(OrbitWristFacts(term: ""))
        let s = WatchSnapshot.make(readAt: t0, sentAt: t0, zone: zone, term: "2026-1", weekend: false, all: [], badge: nil)
        XCTAssertEqual(OrbitWrist.face(s, at: t0), .state(.waiting))
    }

    // MARK: What the iPhone sends

    func testNamesCrossAsItemsAndTheMarkerComesFirst() {
        let s = snapshot(input(bad: 2, warn: 1, working: 6, total: 9, down: ["A", "B"], slow: ["C"]), OrbitWristIncident(since: t0))
        XCTAssertEqual(OrbitWrist.names(s, source: "down"), ["A", "B"])
        XCTAssertEqual(OrbitWrist.names(s, source: "slow"), ["C"])
        XCTAssertEqual(s.items.first?.source, "ow")
        XCTAssertEqual(s.items.first?.id, "ow-bad-2-1")
        XCTAssertTrue(s.items.allSatisfy { $0.code.isEmpty && $0.place.isEmpty })
    }

    func testAFocusThatHidesNamesSendsCountsOnly() throws {
        let s = snapshot(input(bad: 1, working: 6, total: 7, down: ["Secret"]), OrbitWristIncident(since: t0), hideNames: true)
        XCTAssertEqual(s.items.map(\.source), ["ow"])
        let bytes = String(data: try XCTUnwrap(s.encoded()), encoding: .utf8) ?? ""
        XCTAssertFalse(bytes.contains("Secret"))
        let r = try reading(s, at: t0)
        XCTAssertEqual(r.facts.bad, 1)
        XCTAssertEqual(OrbitWristText(arabic: true).headline(r), "برنامج واحد متوقف")
    }

    func testTheSameReadingReadAgainIsTheSameContent() {
        let a = snapshot(input(bad: 1, working: 6, total: 7, down: ["A"]), OrbitWristIncident(since: t0))
        let b = snapshot(input(bad: 1, working: 6, total: 7, down: ["A"]), OrbitWristIncident(since: t0), readAt: t0.addingTimeInterval(300), now: t0.addingTimeInterval(300))
        XCTAssertTrue(b.sameContent(as: a))
        XCTAssertFalse(WatchKitPhoneLink_worthSending(b, after: a))
    }

    /// `WatchKitPhoneLink.worthSending` lives in an iOS-only block; its rule is repeated here to document what the kit does.
    private func WatchKitPhoneLink_worthSending(_ next: WatchSnapshot, after last: WatchSnapshot?) -> Bool {
        guard let last else { return true }
        return !(next.sameContent(as: last) && next.readAt.timeIntervalSince(last.readAt) < 15 * 60)
    }

    func testTheFaceMovesTheComplicationOnlyWhenItsMeaningChanges() {
        let down = snapshot(input(bad: 1, working: 6, total: 7, down: ["A"]), OrbitWristIncident(since: t0))
        let otherName = snapshot(input(bad: 1, working: 6, total: 7, down: ["B"]), OrbitWristIncident(since: t0))
        let twoDown = snapshot(input(bad: 2, working: 5, total: 7, down: ["A", "B"]), OrbitWristIncident(since: t0))
        let back = snapshot(input(), OrbitWristIncident(since: nil, recoveredAt: t0))
        XCTAssertFalse(WatchSnapshot.focusChanged(from: down, to: otherName, at: t0))
        XCTAssertTrue(WatchSnapshot.focusChanged(from: down, to: twoDown, at: t0))
        XCTAssertTrue(WatchSnapshot.focusChanged(from: twoDown, to: back, at: t0))
        XCTAssertTrue(WatchSnapshot.focusChanged(from: nil, to: down, at: t0))
    }

    // MARK: The face

    func testEverythingRunning() throws {
        let r = try reading(snapshot(input(checkedAt: t0.addingTimeInterval(-120))), at: t0)
        XCTAssertEqual(r.level, .ok)
        XCTAssertFalse(r.old)
        XCTAssertEqual(OrbitWristText(arabic: true).headline(r), "كل البرامج تعمل")
        XCTAssertEqual(OrbitWristText(arabic: true).working(r.facts.working, of: r.facts.total), "7 من 7 تعمل")
        XCTAssertEqual(OrbitWrist.relevance(snapshot(input()), at: t0), 0)
    }

    func testADownProgramIsTheHeroAndRisesInTheSmartStack() throws {
        let s = snapshot(input(bad: 2, warn: 1, working: 4, total: 7, down: ["A", "B"], slow: ["C"]), OrbitWristIncident(since: t0.addingTimeInterval(-14 * 60)))
        let r = try reading(s, at: t0)
        XCTAssertEqual(r.level, .bad)
        XCTAssertEqual(r.down, ["A", "B"])
        XCTAssertEqual(OrbitWristText(arabic: true).headline(r), "برنامجان متوقفان")
        XCTAssertEqual(OrbitWristText(arabic: false).headline(r), "2 programs are down")
        XCTAssertEqual(OrbitWristText(arabic: true).span(t0.timeIntervalSince(try XCTUnwrap(r.facts.downSince))), "14 د")
        XCTAssertEqual(OrbitWrist.relevance(s, at: t0), 1)
        XCTAssertEqual(OrbitWrist.relevantSpans(s, from: t0).first?.start, t0)
    }

    func testAWarningIsQuieterThanAnOutage() throws {
        let s = snapshot(input(warn: 3, working: 4, total: 7, slow: ["C", "D", "E"]))
        XCTAssertEqual(try reading(s, at: t0).level, .warn)
        XCTAssertEqual(OrbitWristText(arabic: true).headline(try reading(s, at: t0)), "3 تحتاج نظرة")
        XCTAssertEqual(OrbitWrist.relevance(s, at: t0), 0.3)
        XCTAssertEqual(OrbitWrist.relevantSpans(s, from: t0), [])
    }

    func testRecoveryIsShownForHalfAnHourThenItIsAPlainReading() throws {
        let s = snapshot(input(), OrbitWristIncident(since: nil, recoveredAt: t0))
        XCTAssertTrue(try reading(s, at: t0.addingTimeInterval(60)).recovered)
        XCTAssertEqual(OrbitWristText(arabic: true).headline(try reading(s, at: t0.addingTimeInterval(60))), "عادت كل البرامج للعمل")
        XCTAssertEqual(OrbitWrist.relevance(s, at: t0.addingTimeInterval(60)), 0.5)
        XCTAssertFalse(try reading(s, at: t0.addingTimeInterval(31 * 60)).recovered)
    }

    func testNothingToWatchYet() throws {
        let r = try reading(snapshot(input(working: 0, total: 0)), at: t0)
        XCTAssertEqual(r.level, .none)
        XCTAssertEqual(OrbitWristText(arabic: true).headline(r), "لا برامج للمراقبة بعد")
    }

    // MARK: Spec §11.3, the mandatory scenarios

    func testFirstLaunchWithNoReading() {
        XCTAssertEqual(OrbitWrist.face(nil, at: t0), .state(.waiting))
        let card = OrbitWristText(arabic: true).card(for: .waiting, now: t0, zone: zone)
        XCTAssertEqual(card?.title, "افتح أوربت على الآيفون")
        XCTAssertEqual(OrbitWrist.timelineDates(nil, from: t0), [t0])
        XCTAssertNil(OrbitWristCues.cue(nil, at: t0))
    }

    func testSignedOut() {
        let s = WatchSnapshot.signedOut(at: t0, zone: zone)
        XCTAssertEqual(OrbitWrist.face(s, at: t0), .state(.signedOut))
        XCTAssertEqual(OrbitWristText(arabic: true).card(for: .signedOut, now: t0, zone: zone)?.title, "سجّل الدخول من تطبيق الآيفون")
        XCTAssertNil(OrbitWristCues.cue(s, at: t0))
        XCTAssertEqual(WatchSnapshot.outgoing(reading: nil, forgotten: true, at: t0, zone: zone)?.status, .signedOut)
    }

    func testYesterdaysReadingIsNotShownAsNow() throws {
        let yesterday = t0.addingTimeInterval(-20 * 3600)
        let s = snapshot(input(bad: 1, working: 6, total: 7, down: ["A"]), OrbitWristIncident(since: yesterday), readAt: yesterday, now: yesterday)
        XCTAssertEqual(OrbitWrist.face(s, at: t0), .state(.stale(s.readAt)))
        let card = try XCTUnwrap(OrbitWristText(arabic: true).card(for: .stale(s.readAt), now: t0, zone: zone))
        XCTAssertEqual(card.title, "لا قراءة حديثة")
        XCTAssertEqual(card.footnote, "آخر تحديث أمس 15:00")
        XCTAssertNil(OrbitWristCues.cue(s, at: t0), "an old outage never taps")
        XCTAssertEqual(OrbitWrist.relevance(s, at: t0), 0)
    }

    func testThePhoneFarAwayMarksTheReadingOld() throws {
        let s = snapshot(input(bad: 1, working: 6, total: 7, down: ["A"]), OrbitWristIncident(since: t0))
        let later = t0.addingTimeInterval(45 * 60)
        let r = try reading(s, at: later)
        XCTAssertTrue(r.old)
        XCTAssertEqual(OrbitWristText(arabic: true).oldReading, "قراءة قديمة")
        XCTAssertEqual(OrbitWrist.relevance(s, at: later), 0.6)
        XCTAssertNil(OrbitWristCues.cue(s, at: later), "a reading older than half an hour is not news")
        let dates = OrbitWrist.timelineDates(s, from: t0)
        XCTAssertEqual(dates.first, t0)
        XCTAssertTrue(dates.contains(t0.addingTimeInterval(30 * 60)), "the face turns «old» on time")
        XCTAssertTrue(dates.contains(t0.addingTimeInterval(12 * 3600 + 1)), "and stops showing the reading on time")
        XCTAssertLessThanOrEqual(dates.count, 60)
        XCTAssertEqual(dates, dates.sorted())
    }

    func testAnotherAccountStartsFromNothing() {
        // The iPhone forgets the incident with the account (`signedOut`), so the next account's first outage is new.
        let first = OrbitWristIncident(since: t0).next(bad: 1, at: t0.addingTimeInterval(60))
        XCTAssertEqual(first.since, t0)
        let fresh = OrbitWristIncident().next(bad: 1, at: t0.addingTimeInterval(600))
        XCTAssertEqual(fresh.since, t0.addingTimeInterval(600))
        let a = OrbitWristCues.cue(snapshot(input(bad: 1, working: 6, total: 7), first), at: t0.addingTimeInterval(60))
        let b = OrbitWristCues.cue(snapshot(input(bad: 1, working: 6, total: 7), fresh, readAt: t0.addingTimeInterval(600), now: t0.addingTimeInterval(600)),
                                   at: t0.addingTimeInterval(600))
        XCTAssertNotEqual(a?.id, b?.id)
    }

    func testTwoProgramsDownAtOnceTapOnce() {
        let one = snapshot(input(bad: 1, working: 6, total: 7, down: ["A"]), OrbitWristIncident(since: t0))
        let two = snapshot(input(bad: 2, working: 5, total: 7, down: ["A", "B"]), OrbitWristIncident(since: t0), readAt: t0.addingTimeInterval(120), now: t0.addingTimeInterval(120))
        XCTAssertEqual(OrbitWristCues.cue(one, at: t0)?.id, OrbitWristCues.cue(two, at: t0.addingTimeInterval(120))?.id, "one incident, one call")
        var ledger = WatchHapticLedger()
        let noon = t0  // 11:00 in Kuwait, outside quiet hours
        let id = OrbitWristCues.cue(one, at: noon)!.id
        XCTAssertEqual(WatchHapticPolicy.take(eventID: id, at: noon, zone: zone, quiet: OrbitWristCues.quietHours, ledger: &ledger), .play)
        XCTAssertEqual(WatchHapticPolicy.take(eventID: id, at: noon.addingTimeInterval(120), zone: zone, quiet: OrbitWristCues.quietHours, ledger: &ledger), .alreadyPlayed)
    }

    func testMoreThanSixtyProgramsDownCrossAsTheFirstTwentyFourNamesAndTheWholeCount() throws {
        let names = (1...100).map { "P\($0)" }
        let s = snapshot(input(bad: 100, working: 0, total: 100, down: names), OrbitWristIncident(since: t0))
        XCTAssertEqual(s.items.count, OrbitWristBuilder.nameLimit + 1)
        XCTAssertLessThanOrEqual(s.items.count, WatchSnapshot.limit)
        let r = try reading(s, at: t0)
        XCTAssertEqual(r.facts.bad, 100)
        XCTAssertEqual(r.down.count, 24)
        XCTAssertEqual(r.down.first, "P1")
        XCTAssertEqual(OrbitWristText(arabic: true).headline(r), "100 برنامجاً متوقفاً")
        XCTAssertEqual(OrbitWristText(arabic: true).more(r.down.count - 6), "و18 غيرها على الآيفون")
    }

    // MARK: The incident and the two taps

    func testTheIncidentStartsOnceAndEndsWithARecovery() {
        var i = OrbitWristIncident()
        i = i.next(bad: 0, at: t0)
        XCTAssertEqual(i, OrbitWristIncident(), "nothing down, nothing to remember")
        i = i.next(bad: 1, at: t0)
        i = i.next(bad: 3, at: t0.addingTimeInterval(600))
        XCTAssertEqual(i.since, t0)
        i = i.next(bad: 0, at: t0.addingTimeInterval(900))
        XCTAssertNil(i.since)
        XCTAssertEqual(i.recoveredAt, t0.addingTimeInterval(900))
        i = i.next(bad: 1, at: t0.addingTimeInterval(1800))
        XCTAssertEqual(i, OrbitWristIncident(since: t0.addingTimeInterval(1800), recoveredAt: nil))
    }

    func testCallOnTheOutageDoneOnTheRecoveryNothingElse() {
        let down = snapshot(input(bad: 1, working: 6, total: 7), OrbitWristIncident(since: t0))
        XCTAssertEqual(OrbitWristCues.cue(down, at: t0)?.kind, .call)
        let back = snapshot(input(), OrbitWristIncident(since: nil, recoveredAt: t0), readAt: t0, now: t0)
        XCTAssertEqual(OrbitWristCues.cue(back, at: t0)?.kind, .done)
        XCTAssertNil(OrbitWristCues.cue(back, at: t0.addingTimeInterval(31 * 60)), "a recovery seen late is not news")
        XCTAssertNil(OrbitWristCues.cue(snapshot(input(warn: 2, working: 5, total: 7)), at: t0), "a warning never taps")
        XCTAssertNil(OrbitWristCues.cue(snapshot(input()), at: t0), "a plain refresh never taps")
        let oldOutage = snapshot(input(bad: 1, working: 6, total: 7), OrbitWristIncident(since: t0.addingTimeInterval(-3 * 3600)))
        XCTAssertNil(OrbitWristCues.cue(oldOutage, at: t0), "an outage first seen hours ago is not news either")
    }

    func testQuietHoursAreTheFamilyDefaultUntilTheOwnerDecides() {
        XCTAssertEqual(OrbitWristCues.quietHours, .standard)
        var ledger = WatchHapticLedger()
        let night = t0.addingTimeInterval(12 * 3600)  // 23:00 in Kuwait
        XCTAssertEqual(WatchHapticPolicy.take(eventID: "orbit.down.1", at: night, zone: zone, quiet: OrbitWristCues.quietHours, ledger: &ledger), .quiet)
    }

    // MARK: The words are the Lock Screen card's own

    func testTheWordsAreTheLockScreenCardsOwn() {
        for english in [false, true] {
            let text = OrbitWristText(arabic: !english)
            for n in 1...15 { XCTAssertEqual(text.down(n), OrbitLivePhrase.headline(bad: n, recovered: false, english: english)) }
            XCTAssertEqual(text.allBack, OrbitLivePhrase.headline(bad: 0, recovered: true, english: english))
            XCTAssertEqual(text.working(6, of: 9), OrbitLivePhrase.detail(working: 6, total: 9, english: english))
            XCTAssertEqual(text.allWorking, OrbitFocus.countsHeadline(bad: 0, warn: 0, total: 5, english: english))
            for n in 1...4 { XCTAssertEqual(text.needLook(n), OrbitFocus.countsHeadline(bad: 0, warn: n, total: 9, english: english)) }
            XCTAssertEqual(text.checked("9:05"), OrbitLivePhrase.checked(Date(timeIntervalSince1970: 0), english: english, zone: TimeZone(identifier: "UTC")!)
                .replacingOccurrences(of: "0:00", with: "9:05"))
            XCTAssertEqual(text.oldReading, english ? "Old reading" : "قراءة قديمة")
        }
    }

    func testDigitsAreLatin() {
        let text = OrbitWristText(arabic: true)
        let all = [text.down(12), text.working(3, of: 12), text.span(125 * 60), text.more(7), text.needLook(4)].joined()
        XCTAssertFalse(all.unicodeScalars.contains { (0x0660...0x0669).contains($0.value) || (0x06F0...0x06F9).contains($0.value) })
        XCTAssertEqual(text.span(125 * 60), "2 س 5 د")
        XCTAssertEqual(OrbitWristText(arabic: false).span(59 * 60), "59 min")
    }
}
