import SwiftUI
import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import OrbitLogic

final class OrbitGlanceTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_797_505_800)   // half past an hour
    private var hourNow: Int { Int(now.timeIntervalSince1970 / 3600) }

    private func reading(english: Bool = false, bad: Int = 1, programs: Int = 6, hours: String = "..o..o....o..oxx..o..o.o") -> OrbitGlance {
        let t = Int(now.timeIntervalSince1970)
        let names = ["MIRAS", "NAHJ", "MIZAN", "ALTURATH", "SCHEDULE", "TEBYAN", "WIJAHA", "MAJAL", "ACADEMICOS", "HARIS", "LUMI", "DR-ALFAILAKAWI", "SKYGATE", "ALFA"]
        let list = (0..<programs).map { i -> OrbitGlanceProgram in
            let tone = i < bad ? "bad" : i == bad ? "warn" : "ok"
            return OrbitGlanceProgram(id: "p\(i)", name: names[i % names.count], tone: tone, checked: t - 600)
        }
        return OrbitGlance(english: english, bad: bad, warn: programs > bad ? 1 : 0, working: max(0, programs - bad - 1), total: programs,
                           since: bad > 0 ? t - 3000 : nil, checked: t - 600, programs: list, hour: hourNow, hours: hours)
    }

    func testAnswerDecodesTheServerShape() throws {
        let json = #"{"reading":{"english":false,"bad":1,"warn":0,"working":1,"total":2,"since":1797500000,"checked":1797505000,"programs":[{"id":"a","name":"A","tone":"bad","checked":1797505000},{"id":"b","name":"B","tone":"ok"}],"hour":499307,"hours":"......................ox"},"hash":"h"}"#
        guard case .reading(let g, let hash) = GlanceAnswer<OrbitGlance>.decode(status: 200, data: Data(json.utf8), decoder: JSONDecoder()) else { return XCTFail() }
        XCTAssertEqual(hash, "h")
        XCTAssertEqual(g.headline, "برنامج واحد متوقف")
        XCTAssertEqual(g.programs.count, 2)
    }

    func testTheDayMovesOnAndUncheckedHoursStayUnknown() {
        let g = reading()
        XCTAssertEqual(g.day(now: now).count, 24)
        XCTAssertEqual(g.day(now: now).filter { $0 == .down }.count, 2)
        let later = g.day(now: now.addingTimeInterval(3 * 3600))
        XCTAssertEqual(Array(later.suffix(3)), [.unknown, .unknown, .unknown])
        XCTAssertEqual(g.day(now: now.addingTimeInterval(48 * 3600)), Array(repeating: OrbitHour.unknown, count: 24))
        XCTAssertEqual(reading(hours: "").day(now: now), Array(repeating: OrbitHour.unknown, count: 24))
    }

    func testAgeThirtyMinutesThenTwoHours() {
        let current = (reading: reading(), checkedAt: now)
        func age(_ minutes: Double) -> GlanceAge? {
            if case .reading(_, let a, _) = OrbitGlanceState.of(current, now: now.addingTimeInterval(minutes * 60)) { return a }
            return nil
        }
        XCTAssertEqual(age(29), .fresh); XCTAssertEqual(age(31), .old); XCTAssertEqual(age(121), .expired)
        XCTAssertNil(OrbitGlanceState.of(current, now: now.addingTimeInterval(121 * 60)).shown, "no numbers once expired")
        XCTAssertEqual(OrbitGlanceState.of(nil, now: now), .signedOut)
    }

    func testFocusRemovesEveryName() {
        let masked = reading().masked(true)
        XCTAssertTrue(masked.programs.allSatisfy { $0.name.isEmpty })
        XCTAssertEqual(masked.bad, 1)
    }

    func testAChosenProgramThatIsGoneFallsBackAndSaysSo() {
        let g = reading()
        XCTAssertEqual(g.program(nil).program?.id, "p0")
        XCTAssertEqual(g.program(OrbitGlance.automatic).missing, false)
        XCTAssertEqual(g.program("p3").program?.id, "p3")
        let gone = g.program("removed")
        XCTAssertTrue(gone.missing); XCTAssertEqual(gone.program?.id, "p0")
    }

    func testTheNewerOfTheServerAndTheAppWins() {
        let briefing = OrbitBriefing(account: "operator", updatedAt: now, tone: "ok", headline: "", detail: "", bad: 0, warn: 0,
                                     working: 6, total: 6, problems: [], english: false, destination: "orbit")
        let saved = GlanceSaved(reading: reading(), hash: "h", checkedAt: now.addingTimeInterval(-3600))
        let app = OrbitGlance.current(saved: saved, briefing: briefing)!
        XCTAssertEqual(app.reading.bad, 0); XCTAssertEqual(app.reading.hours, saved.reading.hours, "the day is kept")
        let server = OrbitGlance.current(saved: GlanceSaved(reading: reading(), hash: "h", checkedAt: now), briefing: briefing)!
        XCTAssertEqual(server.reading.bad, 1)
        XCTAssertNil(OrbitGlance.current(saved: nil, briefing: nil))
    }

    func testTheCarSaysCountsOnly() {
        XCTAssertEqual(OrbitGlanceWords.car(reading(bad: 2)).big, "2")
        XCTAssertEqual(OrbitGlanceWords.car(reading(bad: 0, programs: 0)).big, "—")
        let words = OrbitGlanceWords.car(reading(bad: 1))
        XCTAssertFalse((words.big + words.line).contains("MIRAS"))
    }

    /// Draws every face in every state. Set ORBIT_GALLERY_DIR to keep the pictures (outside the repository).
    @MainActor func testGallery() throws {
        let out = ProcessInfo.processInfo.environment["ORBIT_GALLERY_DIR"]
        let fresh = OrbitGlanceState.reading(reading(), age: .fresh, checkedAt: now)
        let states: [(String, OrbitGlanceState)] = [
            ("normal", fresh),
            ("busy", .reading(reading(bad: 7, programs: 30), age: .fresh, checkedAt: now)),
            ("allgood", .reading(reading(bad: 0, programs: 9, hours: "..o..o....o..o....o..o.o"), age: .fresh, checkedAt: now)),
            ("nohistory", .reading(reading(hours: ""), age: .fresh, checkedAt: now)),
            ("focus", .reading(reading().masked(true), age: .fresh, checkedAt: now)),
            ("old", .reading(reading(), age: .old, checkedAt: now.addingTimeInterval(-3600))),
            ("expired", .reading(reading(), age: .expired, checkedAt: now.addingTimeInterval(-9000))),
            ("signedout", .signedOut),
            ("english", .reading(reading(english: true), age: .fresh, checkedAt: now)),
        ]
        let sizes: [(OrbitFaceSize, CGSize)] = [(.small, CGSize(width: 158, height: 158)), (.medium, CGSize(width: 338, height: 158)),
                                               (.large, CGSize(width: 338, height: 354)), (.extraLarge, CGSize(width: 715, height: 354))]
        var drawn = 0
        func draw<V: View>(_ name: String, _ size: CGSize, light: Bool, plain: Bool = false, _ view: (OrbitInk) -> V) throws {
            let ink = OrbitInk(light: light, plain: plain)
            let framed = view(ink).padding(14).frame(width: size.width, height: size.height)
                .background { if plain { Color.black } else { OrbitSky(ink: ink) } }
                .environment(\.colorScheme, light ? .light : .dark)
            let renderer = ImageRenderer(content: framed)
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage, name)
            drawn += 1
            guard let out else { return }
            try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            let url = URL(fileURLWithPath: out).appendingPathComponent(name + ".png")
            let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(dest, image, nil)
            CGImageDestinationFinalize(dest)
        }
        for (state, value) in states {
            for light in [false, true] {
                let mode = light ? "day" : "night"
                for (size, points) in sizes {
                    try draw("status-\(size)-\(state)-\(mode)", points, light: light) { OrbitStatusFace(state: value, now: now, size: size, ink: $0) }
                }
                for (size, points) in sizes.prefix(3) {
                    try draw("day-\(size)-\(state)-\(mode)", points, light: light) { OrbitDayFace(state: value, now: now, size: size, ink: $0) }
                }
                try draw("program-small-\(state)-\(mode)", sizes[0].1, light: light) { OrbitProgramFace(state: value, now: now, ink: $0) }
                try draw("program-medium-\(state)-\(mode)", sizes[1].1, light: light) { OrbitProgramFace(state: value, now: now, chosen: "gone", wide: true, ink: $0) }
                try draw("car-\(state)-\(mode)", sizes[0].1, light: light) { OrbitCarFace(state: value, ink: $0) }
            }
        }
        try draw("status-small-tinted", sizes[0].1, light: false, plain: true) { OrbitStatusFace(state: fresh, now: now, ink: $0) }
        try draw("day-medium-tinted", sizes[1].1, light: false, plain: true) { OrbitDayFace(state: fresh, now: now, ink: $0) }
        XCTAssertEqual(drawn, states.count * 20 + 2)
    }
}
