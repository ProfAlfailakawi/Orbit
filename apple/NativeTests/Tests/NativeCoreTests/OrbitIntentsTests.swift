import XCTest
@testable import NativeKit
@testable import OrbitLogic

/// App Intents (programs as Shortcuts lists them, screens they open), Spotlight status words, the widget's «التالي» and
/// «افحص», and the Focus filter (what the widget and the Lock Screen may show off duty).
final class OrbitIntentsTests: XCTestCase {
    private func data(_ rows: [ORow], loaded: Bool = true, locale: String = "ar") -> OData {
        OData(account: "operator", locale: locale, loaded: loaded, rows: rows, summary: OSummary(tone: "ok", headline: "h"))
    }
    private let rows = [ORow(id: "a", name: "Zeta", tone: .ok, text: "يعمل"), ORow(id: "b", name: "مِرَاس", tone: .bad, text: "لا يستجيب"),
                        ORow(id: "c", name: "Alpha", tone: .warn, text: "بطيء"), ORow(id: "d", name: "Beta", tone: .ok, text: "يعمل"),
                        ORow(id: "e", name: "Local", tone: .local, text: "محلي")]

    // MARK: Entities

    func testProgramsListWorstFirstThenByName() {
        XCTAssertEqual(OrbitIntentLogic.programs(from: data(rows)).map(\.id), ["b", "c", "d", "a", "e"])
    }

    func testNoProgramsWithoutAReading() {
        XCTAssertTrue(OrbitIntentLogic.programs(from: nil).isEmpty)
        XCTAssertTrue(OrbitIntentLogic.programs(from: data(rows, loaded: false)).isEmpty)
    }

    func testEntityKeepsTheServerIdAndThePageWords() {
        let p = OrbitIntentLogic.programs(from: data(rows)).first!
        XCTAssertEqual(p, OrbitIntentLogic.Program(id: "b", name: "مِرَاس", detail: "لا يستجيب", tone: .bad))
    }

    func testMatchingIgnoresCaseDiacriticsAndAlefForms() {
        let all = OrbitIntentLogic.programs(from: data(rows))
        XCTAssertEqual(OrbitIntentLogic.matching("alp", in: all).map(\.id), ["c"])
        XCTAssertEqual(OrbitIntentLogic.matching("مراس", in: all).map(\.id), ["b"])
        XCTAssertEqual(OrbitIntentLogic.matching("  ", in: all).count, all.count)
        XCTAssertTrue(OrbitIntentLogic.matching("nothing", in: all).isEmpty)
        XCTAssertEqual(OrbitIntentLogic.fold("أحمد"), OrbitIntentLogic.fold("احمد"))
        XCTAssertEqual(OrbitIntentLogic.fold("مدرسة"), OrbitIntentLogic.fold("مدرسه"))
    }

    func testLookupKeepsTheAskedOrderAndDropsUnknownIds() {
        let all = OrbitIntentLogic.programs(from: data(rows))
        XCTAssertEqual(OrbitIntentLogic.lookup(["a", "zz", "b"], in: all).map(\.id), ["a", "b"])
    }

    func testEverySymbolIsSet() {
        for t in [OTone.bad, .warn, .ok, .local] { XCTAssertFalse(OrbitIntentLogic.symbol(t).isEmpty) }
    }

    func testScreensAreTheShellsOwnDestinations() {
        XCTAssertEqual(OrbitIntentLogic.Screen.allCases.map(\.rawValue), OrbitLink.known)
        for s in OrbitIntentLogic.Screen.allCases {
            XCTAssertEqual(OrbitLink.destination(from: OrbitLink.url(s.rawValue)), s.rawValue)
        }
    }

    // MARK: Spotlight

    func testSpotlightFindsProgramsByStatusInBothLanguages() {
        let e = OrbitSpotlight.entries(from: data(rows))
        let down = e.first { $0.id == "b" }!
        XCTAssertTrue(down.keywords.contains("متوقف")); XCTAssertTrue(down.keywords.contains("down"))
        XCTAssertTrue(down.keywords.contains("مِرَاس"))
        XCTAssertTrue(e.first { $0.id == "c" }!.keywords.contains("slow"))
        XCTAssertFalse(e.first { $0.id == "a" }!.keywords.contains("متوقف"))
    }

    // MARK: Widget

    func testCheckLinkIsRecognisedAndIsNotADestination() {
        XCTAssertTrue(OrbitLink.isCheck(OrbitLink.checkURL))
        XCTAssertNil(OrbitLink.destination(from: OrbitLink.checkURL))
        XCTAssertFalse(OrbitLink.isCheck(URL(string: "orbit://open/roster")!))
        XCTAssertFalse(OrbitLink.isCheck(URL(string: "other://check")!))
        XCTAssertFalse(OrbitLink.isCheck(URL(string: "orbit://check/more")!))
    }

    func testNextProblemWrapsAndStaysInRange() {
        XCTAssertEqual(OrbitShared.nextSpot(0, count: 3), 1)
        XCTAssertEqual(OrbitShared.nextSpot(2, count: 3), 0)
        XCTAssertEqual(OrbitShared.nextSpot(5, count: 0), 0)
        XCTAssertEqual(OrbitShared.spot(4, count: 3), 1)
        XCTAssertEqual(OrbitShared.spot(-2, count: 3), 0)
        XCTAssertEqual(OrbitShared.spot(2, count: 0), 0)
    }

    // MARK: Focus filter

    private func briefing(english: Bool = false, bad: Int = 2, warn: Int = 1) -> OrbitBriefing {
        OrbitBriefing(account: "operator", updatedAt: Date(), tone: bad > 0 ? "bad" : warn > 0 ? "warn" : "ok",
                      headline: "مراس لا يستجيب", detail: "Secret School down", bad: bad, warn: warn, working: 3, total: 6,
                      problems: [.init(name: "مراس", tone: "bad")], english: english, destination: "roster")
    }

    func testNormalFocusChangesNothing() {
        XCTAssertTrue(OrbitFocus.normal.isNormal)
        let b = briefing()
        XCTAssertEqual(OrbitFocus.normal.apply(to: b), b)
    }

    func testHidingNamesKeepsCountsAndDropsEveryServerSentence() {
        let b = briefing()
        let m = OrbitFocus(hideNames: true, quietLockScreen: false).apply(to: b)
        XCTAssertTrue(m.problems.isEmpty)
        XCTAssertEqual(m.headline, "برنامجان متوقفان")
        XCTAssertEqual(m.detail, "3 من 6 تعمل")
        XCTAssertEqual(m.bad, 2); XCTAssertEqual(m.warn, 1); XCTAssertEqual(m.tone, "bad"); XCTAssertEqual(m.destination, "roster")
        XCTAssertFalse(m.headline.contains("مراس")); XCTAssertFalse(m.detail.contains("Secret"))
    }

    func testCountsHeadlineInBothLanguages() {
        XCTAssertEqual(OrbitFocus.countsHeadline(bad: 0, warn: 1, total: 4, english: false), "برنامج واحد يحتاج نظرة")
        XCTAssertEqual(OrbitFocus.countsHeadline(bad: 0, warn: 3, total: 4, english: true), "3 need a look")
        XCTAssertEqual(OrbitFocus.countsHeadline(bad: 0, warn: 0, total: 4, english: false), "كل البرامج تعمل")
        XCTAssertEqual(OrbitFocus.countsHeadline(bad: 1, warn: 0, total: 4, english: true), "1 program is down")
        XCTAssertEqual(OrbitFocus.countsHeadline(bad: 0, warn: 0, total: 0, english: false), "أوربت")
    }

    func testFocusRoundTrips() throws {
        let f = OrbitFocus(hideNames: true, quietLockScreen: true)
        XCTAssertEqual(try JSONDecoder().decode(OrbitFocus.self, from: JSONEncoder().encode(f)), f)
    }

    func testQuietLockScreenEndsARunningCardAndStartsNone() {
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 2, running: true, quiet: true), .end)
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 2, running: false, quiet: true), .none)
        XCTAssertEqual(OrbitLive.decide(usable: false, bad: 0, running: true, quiet: true), .end)
        // Without the Focus, nothing changes.
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 2, running: false), .start)
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 0, running: true), .recover)
    }

    func testHiddenCardStaysHiddenUntilTheIncidentIsOver() {
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 2, running: false, hidden: true), .none)
        // A card that is still running is kept up to date (the server may have pushed it back), and recovery still ends it.
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 2, running: true, hidden: true), .update)
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 0, running: true, hidden: true), .recover)
        XCTAssertTrue(OrbitLive.clearsHidden(usable: true, bad: 0))
        XCTAssertFalse(OrbitLive.clearsHidden(usable: true, bad: 1))
        XCTAssertFalse(OrbitLive.clearsHidden(usable: false, bad: 0), "a failed reading clears nothing")
    }

    func testActivityTokenIsLowercaseHex() {
        XCTAssertEqual(OrbitLive.hex(Data([0x00, 0xAB, 0x7F])), "00ab7f")
    }
}
