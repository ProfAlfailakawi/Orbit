import XCTest
@testable import NativeKit
@testable import OrbitLogic

/// The server writes orbit-live-contract.json (src/server/liveActivityServer.test.ts); the app must read every field of it.
final class OrbitLiveContractTests: XCTestCase {
    private struct Push: Decodable {
        var state: OrbitIncidentState
        enum CodingKeys: String, CodingKey { case state = "content-state" }
    }
    private func contract() throws -> [String: Data] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("orbit-live-contract.json")
        let o = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try o.mapValues { try JSONSerialization.data(withJSONObject: $0) }
    }

    func testEveryServerFieldIsDecodedByTheApp() throws {
        let files = try contract()
        XCTAssertEqual(Set(files.keys), ["start", "update", "end"])
        for (name, data) in files {
            // The default decoder, as ActivityKit uses it: dates are seconds since 2001.
            let state = try JSONDecoder().decode(Push.self, from: data).state
            let sent = try XCTUnwrap((JSONSerialization.jsonObject(with: data) as? [String: Any])?["content-state"] as? [String: Any])
            let read = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
            XCTAssertEqual(Set(sent.keys), Set(read.keys), "\(name): a field the app does not know, or one it writes and the server does not")
        }
        let start = try JSONDecoder().decode(Push.self, from: XCTUnwrap(files["start"])).state
        XCTAssertEqual(start.name, "مثال"); XCTAssertEqual(start.today, 2)
        XCTAssertEqual(start.since, Date(timeIntervalSince1970: 1_796_806_800 - 14 * 60))
        let end = try JSONDecoder().decode(Push.self, from: XCTUnwrap(files["end"])).state
        XCTAssertTrue(end.recovered); XCTAssertEqual(end.minutes, 14)
    }

    func testTheCardsWordsAndTheOneSpokenSentence() {
        var s = OrbitIncidentState(bad: 1, warn: 0, working: 4, total: 5, since: Date(), english: false, recovered: false, today: 2, name: "مثال")
        XCTAssertEqual(OrbitLivePhrase.second(s), "4 من 5 تعمل · أعطال اليوم: 2")
        XCTAssertEqual(OrbitLivePhrase.spoken(s, stale: true, withName: false), "أوربت، برنامج واحد متوقف، 4 من 5 تعمل · أعطال اليوم: 2، قراءة قديمة")
        XCTAssertTrue(OrbitLivePhrase.spoken(s, stale: false, withName: true).contains("مثال"))
        s.recovered = true; s.minutes = 14
        XCTAssertEqual(OrbitLivePhrase.second(s), "توقف 14 دقيقة · 4 من 5 تعمل")
        XCTAssertEqual(OrbitLivePhrase.downFor(minutes: 2, english: false), "توقف دقيقتين")
        XCTAssertEqual(OrbitLivePhrase.downFor(minutes: 75, english: true), "Down for 1 h 15 min")
        XCTAssertEqual(OrbitLivePhrase.checked(Date(timeIntervalSince1970: 0), english: true, zone: TimeZone(identifier: "UTC")!), "Checked 0:00")
    }

    func testNameOnlyWhenOneIsDownAndAllowed_andRecoverySaysHowLong() {
        func data(_ tones: [OTone]) -> OData {
            OData(rows: tones.enumerated().map { ORow(id: "\($0.offset)", name: "P\($0.offset)", tone: $0.element, text: "") })
        }
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(OrbitLive.incident(from: data([.bad, .ok]), since: t0)?.name, "P0")
        XCTAssertNil(OrbitLive.incident(from: data([.bad, .bad]), since: t0)?.name)
        XCTAssertNil(OrbitLive.incident(from: data([.bad]), since: t0, hideNames: true)?.name)
        let last = OrbitLive.incident(from: data([.bad, .ok]), since: t0)!
        let back = OrbitLive.recovered(from: data([.ok, .ok]), after: last, now: t0.addingTimeInterval(14 * 60))
        XCTAssertEqual(back.minutes, 14); XCTAssertNil(back.name); XCTAssertEqual(back.bad, 0); XCTAssertTrue(back.recovered)
    }

    func testAStaleCardIsKeptAndAFinishedOneIsNeverEndedAgain() {
        let plan = LiveReconcile.plan([LiveCard(id: "old", key: "incident", phase: .ended), LiveCard(id: "s", key: "incident", phase: .stale)], desired: "incident")
        XCTAssertEqual(plan.keep, "s"); XCTAssertEqual(plan.end, []); XCTAssertEqual(plan.forget, ["old"])
    }
}
