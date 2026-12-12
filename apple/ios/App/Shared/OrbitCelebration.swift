import SwiftUI

// MARK: - «رجع يعمل»: the one celebration of the incident card (charter 4.4)
//
// The only happy ending Orbit has is the card that says everything is back. This file decides whether that ending may play its one
// short check bounce, from the card's own state. The rules (once per event key and slot, never for old news, never under Reduce
// Motion or on the dimmed Always-On display) are the kit's (LiveKitCelebration.swift); here is only what is Orbit's:
// - the ending is `recovered`, with nothing down AND nothing slow (a degraded reading is not «رجع يعمل»);
// - the final time is `recoveredAt`, written by the event that saw everything back (the server's run or the app's own end);
//   a card without it (an older server) never celebrates: there is no fallback to "now";
// - the event key is the incident (its first sighting), the same on every device and every render;
// - a card the system marks stale never celebrates.
// Visual only: no sound, no speech. There is no per-person switch: the widget extension has no App Group and no channel shared with
// the app, so the one switch is `killSwitch`, a compile-time rollback (set it to true and ship).

enum OrbitCelebration {
    /// Rollback: true turns the moment off everywhere with a one-line change.
    static let killSwitch = false

    /// The extension keeps its own memory of which endings already played (the kit's `LiveCelebrationGate`).
    static let store = LiveCalmStore(prefix: "orbit.celebrate")

    static func eventKey(since: Date) -> String { "orbit-recovered-\(Int64(since.timeIntervalSinceReferenceDate))" }

    /// The request for this card, or nil when it is not a clean, real recovery. `isStale` is the system's stale flag (ActivityKit).
    static func request(_ state: OrbitIncidentState, isStale: Bool, slot: String = "lock", kill: Bool = killSwitch) -> LiveCelebrationRequest? {
        guard !kill, state.recovered, state.bad == 0, state.warn == 0, !isStale, let at = state.recoveredAt else { return nil }
        return LiveCelebrationRequest(ending: .recovered, eventKey: eventKey(since: state.since), finalAt: at, isOld: isStale, slot: slot)
    }
}

extension View {
    /// The incident card's one moment, for the Lock Screen (`"lock"`) or the expanded island (`"expanded"`).
    func orbitCelebration(_ state: OrbitIncidentState, isStale: Bool, slot: String = "lock") -> some View {
        liveCelebration(OrbitCelebration.request(state, isStale: isStale, slot: slot), store: OrbitCelebration.store)
    }
}
