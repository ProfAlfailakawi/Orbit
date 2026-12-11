import XCTest
@testable import NativeKit
@testable import OrbitLogic

/// The Live Activity's decisions: it starts only on a real incident, never on a failed reading, and always ends.
final class OrbitLiveActivityTests: XCTestCase {
    private func data(_ tones: [OTone], demo: Bool = false, loaded: Bool = true, error: OStateError? = nil, locale: String = "ar") -> OData {
        OData(account: "operator", demo: demo, locale: locale, loaded: loaded, stateError: error,
              rows: tones.enumerated().map { ORow(id: "\($0.offset)", name: "P\($0.offset)", tone: $0.element, text: "") })
    }
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testIncidentOnlyWhenAProgramIsDown() {
        XCTAssertNil(OrbitLive.incident(from: data([.ok, .ok, .warn]), since: t0))
        XCTAssertNil(OrbitLive.incident(from: data([]), since: t0))
        let s = OrbitLive.incident(from: data([.bad, .warn, .ok, .ok, .local]), since: t0)
        XCTAssertEqual(s?.bad, 1); XCTAssertEqual(s?.warn, 1); XCTAssertEqual(s?.working, 2); XCTAssertEqual(s?.total, 4)
        XCTAssertEqual(s?.since, t0); XCTAssertEqual(s?.recovered, false)
    }

    func testNoFakeIncidentFromDemoOrFailedReadings() {
        XCTAssertNil(OrbitLive.incident(from: data([.bad], demo: true), since: t0))
        XCTAssertNil(OrbitLive.incident(from: data([.bad], loaded: false), since: t0))
        XCTAssertNil(OrbitLive.incident(from: data([.bad], error: .offline), since: t0))
        XCTAssertFalse(OrbitLive.usable(data([.bad], error: .server)))
    }

    func testDecisionTable() {
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 2, running: false), .start)
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 2, running: true), .update)
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 0, running: true), .recover)
        XCTAssertEqual(OrbitLive.decide(usable: true, bad: 0, running: false), .none)
        // A failed refresh neither starts nor ends anything.
        XCTAssertEqual(OrbitLive.decide(usable: false, bad: 0, running: true), .none)
        XCTAssertEqual(OrbitLive.decide(usable: false, bad: 3, running: false), .none)
    }

    func testStateSurvivesEncodingAndEnglishFlagFollowsThePage() throws {
        let s = OrbitLive.incident(from: data([.bad, .ok], locale: "en"), since: t0)!
        XCTAssertTrue(s.english)
        let back = try JSONDecoder().decode(OrbitIncidentState.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
    }

    func testArabicNumberAgreementAndLatinDigits() {
        XCTAssertEqual(OrbitLivePhrase.headline(bad: 1, recovered: false, english: false), "برنامج واحد متوقف")
        XCTAssertEqual(OrbitLivePhrase.headline(bad: 2, recovered: false, english: false), "برنامجان متوقفان")
        XCTAssertEqual(OrbitLivePhrase.headline(bad: 5, recovered: false, english: false), "5 برامج متوقفة")
        XCTAssertEqual(OrbitLivePhrase.headline(bad: 12, recovered: false, english: false), "12 برنامجاً متوقفاً")
        XCTAssertEqual(OrbitLivePhrase.headline(bad: 1, recovered: false, english: true), "1 program is down")
        XCTAssertEqual(OrbitLivePhrase.headline(bad: 4, recovered: false, english: true), "4 programs are down")
        XCTAssertEqual(OrbitLivePhrase.headline(bad: 0, recovered: true, english: false), "عادت كل البرامج للعمل")
        XCTAssertEqual(OrbitLivePhrase.detail(working: 3, total: 5, english: false), "3 من 5 تعمل")
    }

    func testTheNameTravelsOnlyForOneDownProgramAndNeverUnderAHidingFocus_andNeverTheAccount() throws {
        // The name is for the unlocked Dynamic Island only (the Lock Screen view never draws it); a Focus that hides names
        // keeps it out of the state altogether.
        let hidden = OrbitLive.incident(from: data([.bad]), since: t0, hideNames: true)!
        let json = String(decoding: try JSONEncoder().encode(hidden), as: UTF8.self)
        XCTAssertFalse(json.contains("P0")); XCTAssertFalse(json.contains("operator"))
        XCTAssertEqual(OrbitLive.incident(from: data([.bad]), since: t0)?.name, "P0")
        XCTAssertNil(OrbitLive.incident(from: data([.bad, .bad]), since: t0)?.name)
    }
}

/// `friendly(english:)`: an action that fails never shows a bare code.
final class OrbitFriendlyErrorTests: XCTestCase {
    func testKnownCodesBecomeSentencesInTheScreensLanguage() {
        XCTAssertEqual(OActionResult(ok: false, code: "busy").friendly(english: false), "الإجراء السابق ما زال يعمل. انتظر لحظة.")
        XCTAssertEqual(OActionResult(ok: false, code: "not-allowed").friendly(english: true), "This action is not available from this screen. Open the page and try again.")
        XCTAssertEqual(OActionResult(ok: false, code: "NATIVE_REQUEST_FAILED").friendly(english: false), "تعذّر الوصول إلى الصفحة الآن. تحقق من الاتصال وأعد المحاولة.")
        XCTAssertEqual(OActionResult(ok: false, code: "unauthorized").friendly(english: false), "انتهت الجلسة. ادخل مرة أخرى.")
    }
    func testUnknownOrMissingCodeFallsBackToTheGeneralLine() {
        XCTAssertEqual(OActionResult(ok: false, code: "weird").friendly(english: false), "تعذّر إكمال الإجراء.")
        XCTAssertEqual(OActionResult(ok: false).friendly(english: true), "Could not complete the action.")
    }
    func testThePagesOwnSentenceWinsOnlyInTheScreensLanguage() {
        XCTAssertEqual(OActionResult(ok: false, code: "failed", message: "الرابط مستخدم من قبل.").friendly(english: false), "الرابط مستخدم من قبل.")
        XCTAssertEqual(OActionResult(ok: false, code: "failed", message: "الرابط مستخدم من قبل.").friendly(english: true), "Could not complete the action.")
        XCTAssertEqual(OActionResult(ok: false, code: "failed", message: "NOT_FOUND").friendly(english: false), "تعذّر إكمال الإجراء.")
        XCTAssertEqual(OActionResult(ok: false, code: "failed", message: "Link already used.").friendly(english: true), "Link already used.")
        XCTAssertEqual(OActionResult(ok: false, code: "not-allowed", message: "not-allowed").friendly(english: true), "This action is not available from this screen. Open the page and try again.")
    }
}
