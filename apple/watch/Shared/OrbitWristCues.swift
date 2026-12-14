import Foundation

// MARK: - When the wrist taps (pure rules; the tap itself is the kit's `WatchKitHaptic.play`)
//
// Two moments only (spec §6.8): «نداء» (call) when a program stops, «تم» (done) when every program is back. One tap per
// incident: the id is the minute the iPhone first saw it (or saw the recovery), so the same fact arriving again, a second
// program going down during the same incident, or a refresh never taps again. A reading older than `freshFor` never taps:
// an old fact is not news. Quiet hours are the kit's family default until the owner decides (§9, decision 6).

struct OrbitWristCue: Equatable {
    let id: String
    let kind: WatchHapticKind
}

enum OrbitWristCues {
    /// The owner has not chosen Orbit's quiet hours (§9, decision 6): the kit's family default (22:00-07:00) stands.
    /// A night-time outage then taps nothing; the iPhone's own alert is unchanged. One line to change when he decides.
    static var quietHours: WatchQuietHours { .chosen() }
    /// A fact older than this is not news: the reading must be this fresh, and the moment this recent.
    static let freshFor: TimeInterval = 30 * 60

    /// The one cue this snapshot holds at `now`, or nil.
    static func cue(_ s: WatchSnapshot?, at now: Date) -> OrbitWristCue? {
        guard let s, s.status == .signedIn, let f = OrbitWrist.facts(of: s) else { return nil }
        guard OrbitWrist.age(s, at: now) <= freshFor else { return nil }
        func recent(_ d: Date) -> Bool { now >= d && now.timeIntervalSince(d) <= freshFor }
        if f.bad > 0, let since = f.downSince, recent(since) {
            return OrbitWristCue(id: "orbit.down.\(Int(since.timeIntervalSince1970 / 60))", kind: .call)
        }
        if f.bad == 0, let back = f.recoveredAt, recent(back) {
            return OrbitWristCue(id: "orbit.up.\(Int(back.timeIntervalSince1970 / 60))", kind: .done)
        }
        return nil
    }
}
