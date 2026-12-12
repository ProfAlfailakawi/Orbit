import XCTest
@testable import OrbitLogic

// «رجع يعمل» (Phase 10): the one celebration of the incident card. Only a clean, real recovery plays it, once per slot, never for old
// news, never from a card without the real recovery time, and the shipped code has no sound or speech. See Shared/OrbitCelebration.swift.
final class OrbitCelebrationTests: XCTestCase {
    private let since = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private var done: Date { since.addingTimeInterval(14 * 60) }

    private func state(bad: Int = 0, warn: Int = 0, recovered: Bool = true, at: Date? = nil) -> OrbitIncidentState {
        var s = OrbitIncidentState(bad: bad, warn: warn, working: 5, total: 5, since: since, english: false, recovered: recovered)
        s.minutes = 14; s.recoveredAt = at
        return s
    }
    private func store() -> LiveCalmStore {
        let suite = "orbit.celebrate.test.\(UUID().uuidString)"
        return LiveCalmStore(prefix: "t", defaults: UserDefaults(suiteName: suite)!)
    }

    func testOnlyACleanRealRecoveryRequestsTheMoment() {
        let ok = OrbitCelebration.request(state(at: done), isStale: false)
        XCTAssertEqual(ok?.ending, .recovered)
        XCTAssertEqual(ok?.finalAt, done)
        XCTAssertEqual(ok?.slot, "lock")
        XCTAssertEqual(OrbitCelebration.request(state(at: done), isStale: false, slot: "expanded")?.slot, "expanded")
        // Still down, still slow, not recovered, stale, no real time, rolled back: nothing.
        XCTAssertNil(OrbitCelebration.request(state(bad: 1, at: done), isStale: false))
        XCTAssertNil(OrbitCelebration.request(state(warn: 1, at: done), isStale: false))
        XCTAssertNil(OrbitCelebration.request(state(recovered: false, at: done), isStale: false))
        XCTAssertNil(OrbitCelebration.request(state(at: done), isStale: true))
        XCTAssertNil(OrbitCelebration.request(state(at: nil), isStale: false), "no real recovery time: no fallback to now")
        XCTAssertNil(OrbitCelebration.request(state(at: done), isStale: false, kill: true))
    }

    func testTheKeyIsTheIncidentSoEveryRenderAndDeviceAgrees() {
        let a = OrbitCelebration.request(state(at: done), isStale: false)
        let b = OrbitCelebration.request(state(at: done.addingTimeInterval(20)), isStale: false)
        XCTAssertEqual(a?.eventKey, b?.eventKey)
        var other = state(at: done); other.since = since.addingTimeInterval(3600)
        XCTAssertNotEqual(a?.eventKey, OrbitCelebration.request(other, isStale: false)?.eventKey)
    }

    func testOncePerSlotFreshOnlyAndNeverForOldNews() throws {
        let mem = store()
        let lock = try XCTUnwrap(OrbitCelebration.request(state(at: done), isStale: false))
        let island = try XCTUnwrap(OrbitCelebration.request(state(at: done), isStale: false, slot: "expanded"))
        let now = done.addingTimeInterval(5)
        XCTAssertTrue(LiveCelebrationGate.shouldPlay(lock, now: now, store: mem))
        XCTAssertFalse(LiveCelebrationGate.shouldPlay(lock, now: now, store: mem), "once")
        XCTAssertTrue(LiveCelebrationGate.shouldPlay(island, now: now, store: mem), "the other slot still plays")
        XCTAssertFalse(LiveCelebrationGate.shouldPlay(island, now: now, store: mem))
        // A relaunch or a late render long after the recovery is not the moment.
        var late = lock; late.eventKey = "orbit-recovered-other"
        XCTAssertFalse(LiveCelebrationGate.shouldPlay(late, now: done.addingTimeInterval(LiveCelebration.freshWindow + 5), store: mem))
    }

    func testReduceMotionAndTheDimmedScreenNeverAnimate() {
        XCTAssertFalse(LiveCelebration.animates(reduceMotion: true, luminanceReduced: false))
        XCTAssertFalse(LiveCelebration.animates(reduceMotion: false, luminanceReduced: true))
        XCTAssertTrue(LiveCelebration.animates(reduceMotion: false, luminanceReduced: false))
    }

    // MARK: guards that scan whole shipped directories, not named files

    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    private func swiftFiles(_ dir: String) -> [(String, String)] {
        let base = root.appendingPathComponent(dir)
        guard let e = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { return [] }
        return e.compactMap { ($0 as? URL) }.filter { $0.pathExtension == "swift" }
            .compactMap { u in (try? String(contentsOf: u, encoding: .utf8)).map { (u.path, $0) } }
    }

    func testNoSoundOrSpeechAnywhereInTheShippedApp() {
        let files = swiftFiles("ios/App") + swiftFiles("LiveActivityKit/Sources")
        XCTAssertGreaterThan(files.count, 20, "the scan must see the whole shipped tree")
        for word in ["AVSpeechSynthesizer", "AVSpeechUtterance", "AVAudioPlayer", "AudioServicesPlaySystemSound", "AVAudioEngine"] {
            for (path, text) in files { XCTAssertFalse(text.contains(word), "\(word) in \(path)") }
        }
    }

    func testTheRecoveryTimeIsOnlyEverSetFromTheEventsOwnClock() {
        var sets: [String] = []
        for (path, text) in swiftFiles("ios/App") + swiftFiles("LiveActivityKit/Sources") {
            for line in text.split(separator: "\n") where line.contains("recoveredAt =") && !line.contains("==") && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                sets.append("\(URL(fileURLWithPath: path).lastPathComponent): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        XCTAssertEqual(sets, ["OrbitBriefingBuild.swift: s.recoveredAt = now"], "the app writes it once, from the end event's own `now`: \(sets)")
    }

    func testTheContractCarriesTheRealRecoveryTime() throws {
        let data = try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("orbit-live-contract.json"))
        struct Push: Decodable { struct A: Decodable { var state: OrbitIncidentState; enum CodingKeys: String, CodingKey { case state = "content-state" } }; var end: A }
        let end = try JSONDecoder().decode(Push.self, from: data).end.state
        XCTAssertNotNil(end.recoveredAt)
        // The update and start cards (not recoveries) never carry it.
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        for k in ["start", "update"] {
            let cs = try XCTUnwrap((json[k] as? [String: Any])?["content-state"] as? [String: Any])
            XCTAssertNil(cs["recoveredAt"], k)
        }
    }

    func testAnOlderServersCardStillDecodesAndNeverCelebrates() throws {
        let old = #"{"bad":0,"warn":0,"working":5,"total":5,"since":800000000,"english":false,"recovered":true,"minutes":14}"#
        let s = try JSONDecoder().decode(OrbitIncidentState.self, from: Data(old.utf8))
        XCTAssertNil(s.recoveredAt)
        XCTAssertNil(OrbitCelebration.request(s, isStale: false))
    }
}
