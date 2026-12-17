import XCTest
@testable import NativeKit
@testable import OrbitLogic

/// The page's snapshot, its closed lists, and the web's own phrases (golden values produced by the web code itself:
/// lastCheckLabel, minutesPhrase, devicesPhrase and Avatar's hash, with now = 1_800_000_000_000 ms).
final class OrbitModelTests: XCTestCase {
    let now = 1_800_000_000_000.0

    private func reading(_ extra: String = "") -> String {
        """
        {"v":1,"account":"operator","authenticated":true,"demo":false,"role":"operator","locale":"ar","loaded":true,"stateError":null,
         "stateErrorStatus":null,"rows":[
           {"id":"a","name":"MIRAS","tone":"bad","text":"الموقع لا يستجيب","needsCopy":true,"early":false,"incidents":1},
           {"id":"b","name":"NAHJ","tone":"ok","text":"يعمل","needsCopy":false,"early":false,"incidents":0},
           {"id":"c","name":"محلي","tone":"local","text":"برنامج محلي","needsCopy":false,"early":false,"incidents":0}],
         "summary":{"bad":1,"warn":0,"tone":"bad","headline":"يوجد برنامج فيه مشكلة","buttonLabel":"انسخ كل المشاكل","reason":null},
         "lastCheckAt":1799999400000,"watch":{"stale":true,"minutes":50000},"token":{"tone":"warn","text":"ينتهي قريباً"},"tokenMissing":false,
         "online":true,"syncing":false,"banner":null,"mine":[{"id":"x","name":"برنامجي"}],"push":{"state":"on","devices":2},
         "themePref":"dark","canPasskeys":true,"canWeekly":true\(extra)}
        """
    }

    func testDecodesWhatThePagePublishes() throws {
        let d = try XCTUnwrap(OData.decode(reading()))
        XCTAssertEqual(d.identity, "operator")
        XCTAssertEqual(d.rows.map(\.tone), [.bad, .ok, .local])
        XCTAssertEqual(d.summary.headline, "يوجد برنامج فيه مشكلة")
        XCTAssertEqual(d.working, 1)            // local programs are not verifiable
        XCTAssertEqual(d.verifiable.count, 2)
        XCTAssertEqual(d.watch, OWatch(stale: true, minutes: 50000))
        XCTAssertEqual(d.push, OPush(state: "on", devices: 2))
        XCTAssertEqual(d.mine.first?.name, "برنامجي")
        XCTAssertEqual(d.themePref, "dark")
        XCTAssertFalse(d.english)
    }

    func testToleratesNewAndMissingFields() throws {
        let d = try XCTUnwrap(OData.decode(reading(",\"somethingNew\":{\"a\":1}")))
        XCTAssertEqual(d.rows.count, 3)
        let minimal = try XCTUnwrap(OData.decode("{\"account\":\"demo\",\"rows\":[{\"id\":\"q\",\"tone\":\"mystery\"}]}"))
        XCTAssertEqual(minimal.rows.first?.tone, .warn, "an unknown tone is never shown as healthy")
        XCTAssertEqual(minimal.rows.first?.name, "q")
        XCTAssertFalse(minimal.canWeekly, "a missing permission is a refusal, not a grant")
        XCTAssertFalse(minimal.canPasskeys)
        XCTAssertNil(minimal.push)
    }

    func testGateAndGarbageAreNotReadings() {
        XCTAssertNil(OData.decode("{\"v\":1,\"gate\":\"out\"}"))
        XCTAssertNil(OData.decode("null"))
        XCTAssertNil(OData.decode("not json"))
        XCTAssertNil(OData.decode(nil))
        XCTAssertTrue(OGate.isOut("{\"v\":1,\"gate\":\"out\"}"))
        XCTAssertFalse(OGate.isOut(reading()))
        XCTAssertTrue(OGate.forgetsReading("{\"gate\":\"out\"}"))
        XCTAssertTrue(OGate.forgetsReading("{\"gate\":\"out\",\"checked\":true}"))
        XCTAssertFalse(OGate.forgetsReading("{\"gate\":\"out\",\"checked\":false}"))
    }

    /// Encode then decode gives the same reading back (the disk cache stores exactly this).
    func testCacheRoundTrip() throws {
        let d = try XCTUnwrap(OData.decode(reading()))
        let data = try JSONEncoder().encode(d)
        XCTAssertEqual(try JSONDecoder().decode(OData.self, from: data), d)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orbit-cache-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = KitStore(namespace: "orbit", directory: dir)
        store.identity = "operator"
        store.save(d, key: "data", at: Date(timeIntervalSince1970: 100))
        let loaded = try XCTUnwrap(store.load(OData.self, key: "data"))
        XCTAssertEqual(loaded.value, d)
        XCTAssertEqual(loaded.savedAt, Date(timeIntervalSince1970: 100))
        store.identity = "demo"
        XCTAssertNil(store.load(OData.self, key: "data"), "another identity never reads this one's folder")
        store.eraseAll()
        store.identity = "operator"
        XCTAssertNil(store.load(OData.self, key: "data"))
    }

    @MainActor
    func testResourceResetForgetsTheMemoryCache() async throws {
        let d = try XCTUnwrap(OData.decode(reading()))
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("orbit-res-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = KitStore(namespace: "orbit", directory: dir)
        store.identity = "operator"
        let resource = KitResource<OData>()
        await resource.load(key: "data", store: store, force: true) { d }
        XCTAssertEqual(resource.value, d)
        store.erase(); store.identity = nil
        resource.reset()
        XCTAssertNil(resource.value, "after a sign-out nothing of the last reading can be shown again")
        // and a refused/sign-out cannot fall back to the disk either
        store.identity = "operator"
        XCTAssertNil(store.load(OData.self, key: "data"))
    }

    func testClosedListOfReadsMatchesTheWebsAcceptedShapes() {
        XCTAssertTrue(ORequest.isAllowed(method: "GET", path: "/api/logos"))
        XCTAssertTrue(ORequest.isAllowed(method: "get", path: "/api/weekly-report?x=1"))
        XCTAssertTrue(ORequest.isAllowed(method: "POST", path: "/api/explain"))
        XCTAssertTrue(ORequest.isAllowed(method: "POST", path: "/api/push/live-device"))
        XCTAssertFalse(ORequest.isAllowed(method: "POST", path: "/api/push/live-activity"), "card tokens go natively, with the device key")
        XCTAssertTrue(ORequest.isAllowed(method: "POST", path: "/api/widget/enroll"))
        XCTAssertFalse(ORequest.isAllowed(method: "POST", path: "/api/widget/snapshot"), "the widget reads with its own key")
        XCTAssertFalse(ORequest.isAllowed(method: "GET", path: "/api/push/live-device"))
        XCTAssertTrue(ORequest.isAllowed(method: "post", path: "/api/explain"))
        XCTAssertTrue(ORequest.isAllowed(method: "GET", path: "/api/logos?next=../../x"), "the query never changes the route")
        XCTAssertFalse(ORequest.isAllowed(method: "GET", path: "/api/state"))
        XCTAssertFalse(ORequest.isAllowed(method: "POST", path: "/api/auth/logout"))
        XCTAssertFalse(ORequest.isAllowed(method: "POST", path: "/api/fleet/add"))
        XCTAssertFalse(ORequest.isAllowed(method: "DELETE", path: "/api/logos"))
        XCTAssertFalse(ORequest.isAllowed(method: "GET", path: "https://evil.example/api/logos"))
        XCTAssertFalse(ORequest.isAllowed(method: "GET", path: "/api/../api/logos"))
        XCTAssertFalse(ORequest.isAllowed(method: "GET", path: "/api//logos"))
        XCTAssertEqual(OAction.allowed, ["refresh", "add", "remove", "copy", "push", "pushTest", "logout", "theme", "passkeys"])
    }

    func testActionAnswers() {
        XCTAssertEqual(OActionResult.parse(["ok": true, "text": "t"]), OActionResult(ok: true, code: nil, message: nil, text: "t"))
        XCTAssertFalse(OActionResult.parse(["code": "busy"]).ok)
        XCTAssertFalse(OActionResult.parse(nil).ok)
        XCTAssertEqual(OActionResult.parse("x").code, "failed")
    }

    // MARK: Golden phrases from the web

    func testLastCheckMatchesTheWeb() {
        let golden: [(Int, String)] = [
            (0, "آخر فحص: الآن"), (1, "آخر فحص: قبل دقيقة"), (2, "آخر فحص: قبل دقيقتين"), (3, "آخر فحص: قبل 3 دقائق"),
            (10, "آخر فحص: قبل 10 دقائق"), (11, "آخر فحص: قبل 11 دقيقة"), (59, "آخر فحص: قبل 59 دقيقة"), (60, "آخر فحص: قبل ساعة"),
            (89, "آخر فحص: قبل ساعة"), (90, "آخر فحص: قبل ساعتين"), (119, "آخر فحص: قبل ساعتين"), (120, "آخر فحص: قبل ساعتين"),
            (600, "آخر فحص: قبل 10 ساعات"), (630, "آخر فحص: قبل 11 ساعة"), (1439, "آخر فحص: قبل يوم"), (1440, "آخر فحص: قبل يوم"),
            (1500, "آخر فحص: قبل يوم"), (2880, "آخر فحص: قبل يومين"), (4320, "آخر فحص: قبل 3 أيام"), (14400, "آخر فحص: قبل 10 أيام"),
            (15000, "آخر فحص: قبل 10 أيام")]
        for (m, text) in golden { XCTAssertEqual(OPhrase.lastCheck(at: now - Double(m) * 60_000, now: now), text, "\(m) min") }
        XCTAssertEqual(OPhrase.lastCheck(at: nil, now: now), "لم يُفحص بعد")
        XCTAssertEqual(OPhrase.lastCheck(at: now + 5_000_000, now: now), "آخر فحص: الآن", "a clock a little ahead never reads negative")
        XCTAssertEqual(OPhrase.lastCheck(at: now - 5 * 60_000, now: now, english: true), "Last check: 5 min ago")
    }

    func testSpansAndDevicesMatchTheWeb() {
        let spans: [(Int, String)] = [(0, "0 دقيقة"), (5, "5 دقيقة"), (59, "59 دقيقة"), (60, "ساعة"), (90, "ساعتين"), (120, "ساعتين"), (720, "12 ساعة"),
                                      (1500, "يوم"), (2880, "يومين"), (4400, "3 أيام"), (15000, "10 أيام"), (60000, "42 يومًا")]
        for (m, text) in spans { XCTAssertEqual(OPhrase.span(minutes: m), text, "\(m)") }
        let devices: [(Int, String)] = [(1, "جهاز واحد"), (2, "جهازين"), (3, "3 أجهزة"), (10, "10 أجهزة"), (11, "11 جهازًا"), (25, "25 جهازًا")]
        for (n, text) in devices { XCTAssertEqual(OPhrase.devices(n), text) }
    }

    func testMonogramHueMatchesTheWeb() {
        let hues: [(String, Double)] = [("MIRAS", 177), ("NAHJ", 356), ("ORBIT", 331), ("HARIS-ONE", 325), ("برنامج", 72), ("a", 314)]
        for (name, hue) in hues { XCTAssertEqual(OAvatar.hue(codeName: name), hue, name) }
        XCTAssertEqual(OAvatar.letter("DEMO-sales"), "S")
        XCTAssertEqual(OAvatar.letter("  برنامجي"), "ب")
        XCTAssertEqual(OAvatar.letter("--"), "•")
        XCTAssertEqual(OAvatar.letter("mirasedu"), "M")
    }

    func testLogoDataURIs() {
        let png = "data:image/png;base64,iVBORw0KGgo="
        XCTAssertNotNil(OAvatar.imageData(fromDataURI: png))
        XCTAssertNil(OAvatar.imageData(fromDataURI: "https://x.test/a.png"))
        XCTAssertNil(OAvatar.imageData(fromDataURI: "data:text/html;base64,PGI+"))
        XCTAssertNil(OAvatar.imageData(fromDataURI: "data:image/png,plain"))
    }

    // MARK: «إضافة برنامج»: the page's own messages

    func testAddFormChecksMatchTheWeb() {
        XCTAssertEqual(OAddCheck.validate(name: "ب", link: "https://a.com"), .problem("اكتب اسم البرنامج أولاً."))
        XCTAssertEqual(OAddCheck.validate(name: "  ", link: "https://a.com"), .problem("اكتب اسم البرنامج أولاً."))
        XCTAssertEqual(OAddCheck.validate(name: "برنامج", link: "abc"), .problem("اكتب رابطاً صحيحاً يبدأ بـ https://"))
        XCTAssertEqual(OAddCheck.validate(name: "برنامج", link: ""), .problem("اكتب رابطاً صحيحاً يبدأ بـ https://"))
        XCTAssertEqual(OAddCheck.validate(name: "برنامج", link: "http://a.com"), .problem("الرابط لازم يكون آمناً ويبدأ بـ https://"))
        XCTAssertEqual(OAddCheck.validate(name: "برنامج", link: "https://user:pw@a.com"), .problem("الرابط لازم يكون آمناً ويبدأ بـ https://"))
        XCTAssertEqual(OAddCheck.validate(name: "برنامج", link: "https://github.com/owner"), .problem("انسخ رابط المستودع مثل github.com/owner/project"))
        XCTAssertEqual(OAddCheck.validate(name: "برنامج", link: "https://github.com/a/b/c"), .problem("انسخ رابط المستودع مثل github.com/owner/project"))
        XCTAssertEqual(OAddCheck.validate(name: " برنامج ", link: " https://github.com/owner/project "), .ok(name: "برنامج", link: "https://github.com/owner/project"))
        XCTAssertEqual(OAddCheck.validate(name: "site", link: "https://example.com"), .ok(name: "site", link: "https://example.com"))
        XCTAssertEqual(OAddCheck.validate(name: "x", link: "https://a.com", english: true), .problem("Type the program's name first."))
    }

    func testRosterFilterAndSearch() {
        let rows = [ORow(id: "1", name: "MIRAS", tone: .bad, text: "الموقع لا يستجيب"), ORow(id: "2", name: "NAHJ", tone: .ok, text: "يعمل"),
                    ORow(id: "3", name: "local", tone: .local, text: "برنامج محلي")]
        XCTAssertEqual(OFilter.apply(.all, query: "", to: rows).count, 3)
        XCTAssertEqual(OFilter.apply(.bad, query: "", to: rows).map(\.id), ["1"])
        XCTAssertEqual(OFilter.apply(.all, query: " nahj ", to: rows).map(\.id), ["2"])
        XCTAssertEqual(OFilter.apply(.all, query: "يعمل", to: rows).map(\.id), ["2"])
        XCTAssertTrue(OFilter.apply(.ok, query: "miras", to: rows).isEmpty)
    }

    func testToneRankAndPhrases() {
        XCTAssertLessThan(OTone.bad.rank, OTone.warn.rank)
        XCTAssertLessThan(OTone.ok.rank, OTone.local.rank)
    }
}
