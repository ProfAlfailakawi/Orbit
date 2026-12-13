import Foundation

// MARK: - Sample readings for the gallery and for review on a simulator (never real data, never sent anywhere)

enum OrbitWristSample {
    static func snapshot(_ name: String, at now: Date, arabic: Bool = true) -> WatchSnapshot? {
        let zone = TimeZone.current
        let a = arabic ? ["البرنامج أ", "البرنامج ب", "البرنامج ج"] : ["Program A", "Program B", "Program C"]
        func build(_ input: OrbitWristInput, _ incident: OrbitWristIncident = OrbitWristIncident(), readAt: Date = now) -> WatchSnapshot {
            OrbitWristBuilder.snapshot(input, incident: incident, hideNames: false, readAt: readAt, now: now, zone: zone)
        }
        switch name {
        case "waiting": return nil
        case "signedout": return .signedOut(at: now, zone: zone)
        case "stale":
            let y = now.addingTimeInterval(-26 * 3600)
            return build(OrbitWristInput(bad: 0, warn: 0, working: 7, total: 7, down: [], slow: [], checkedAt: y), readAt: y)
        case "down":
            return build(OrbitWristInput(bad: 2, warn: 1, working: 6, total: 9, down: [a[0], a[1]], slow: [a[2]], checkedAt: now.addingTimeInterval(-240)),
                         OrbitWristIncident(since: now.addingTimeInterval(-14 * 60)))
        case "warn":
            return build(OrbitWristInput(bad: 0, warn: 1, working: 8, total: 9, down: [], slow: [a[2]], checkedAt: now.addingTimeInterval(-600)))
        case "back":
            return build(OrbitWristInput(bad: 0, warn: 0, working: 9, total: 9, down: [], slow: [], checkedAt: now),
                         OrbitWristIncident(since: nil, recoveredAt: now.addingTimeInterval(-60)))
        default:
            return build(OrbitWristInput(bad: 0, warn: 0, working: 9, total: 9, down: [], slow: [], checkedAt: now.addingTimeInterval(-300)))
        }
    }
}
