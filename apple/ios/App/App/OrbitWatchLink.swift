import Foundation

// MARK: - The Apple Watch: what the iPhone tells it
//
// What crosses (a `WatchSnapshot`, built by `OrbitWristBuilder`, apple/watch/Shared/OrbitWrist.swift):
//   • four counts of the reading the page published (`OData`, the same one the widgets and the Lock Screen card use);
//   • the names of the programs that are down or need a look (the operator's own programs), none under a Focus that hides names;
//   • when this iPhone first saw the open incident, when it saw everything back, and when the server last checked.
// Never: the account, a cookie, a token, a link, an error text, the explanation, a logo. The demo is never sent as a reading.
// How it crosses is the kit's `WatchKitPhoneLink` (application context, complication transfer, answer to the watch's request).
// The watch makes no network calls. See apple/watch/README.md.

@MainActor
final class OrbitWatchLink {
    static let shared = OrbitWatchLink()
    /// The watch's Handoff (`WatchHandoff.activityType(bundleID:)`), declared in Info.plist NSUserActivityTypes.
    static let handoffType = "com.dralfailakawi.orbit.watch.open"

    private static let forgottenKey = "orbit.watch.forgotten"
    private static let demoKey = "orbit.watch.demo"
    private static let incidentKey = "orbit.watch.incident"

    /// The last trustworthy reading of this launch (the stored briefing stands in after a relaunch).
    private var last: (input: OrbitWristInput, readAt: Date)?

    private init() {
        WatchKitPhoneLink.shared.source = { [unowned self] now in self.snapshot(at: now) }
    }

    /// At launch, before anything else: the app may have been started in the background only to answer the watch.
    func activate() { WatchKitPhoneLink.shared.activate() }

    // MARK: What the app tells it

    /// The page's fresh answer (never the offline cache: `publishSystem` runs only for a reading that is not stale).
    func readingChanged(_ d: OData, at now: Date = Date()) {
        UserDefaults.standard.removeObject(forKey: Self.forgottenKey)
        UserDefaults.standard.set(d.demo, forKey: Self.demoKey)
        guard d.loaded, d.stateError == nil, !d.demo else { WatchKitPhoneLink.shared.schedulePush(); return }
        let input = Self.input(from: d)
        incident = incident.next(bad: input.bad, at: now)
        last = (input, now)
        WatchKitPhoneLink.shared.schedulePush()
    }

    /// Signed out, or another account: nothing of the last reading stays on the watch either.
    func signedOut() {
        UserDefaults.standard.set(true, forKey: Self.forgottenKey)
        UserDefaults.standard.removeObject(forKey: Self.demoKey)
        UserDefaults.standard.removeObject(forKey: Self.incidentKey)
        last = nil
        WatchKitPhoneLink.shared.schedulePush()
    }

    // MARK: Building the snapshot

    private var incident: OrbitWristIncident {
        get { UserDefaults.standard.data(forKey: Self.incidentKey).flatMap { try? JSONDecoder().decode(OrbitWristIncident.self, from: $0) } ?? OrbitWristIncident() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: Self.incidentKey) }
    }

    /// Counts and names only, most urgent first (the page's own order, as the widgets' briefing).
    static func input(from d: OData) -> OrbitWristInput {
        let urgent = d.rows.filter { $0.tone == .bad || $0.tone == .warn }
        return OrbitWristInput(bad: d.count(.bad), warn: d.count(.warn), working: d.working, total: d.verifiable.count,
                               down: urgent.filter { $0.tone == .bad }.map(\.name), slow: urgent.filter { $0.tone == .warn }.map(\.name),
                               checkedAt: d.lastCheckAt.map { Date(timeIntervalSince1970: $0 / 1000) })
    }

    /// After a relaunch, before the page answers: the briefing the widgets keep (at most three names).
    static func input(from b: OrbitBriefing) -> OrbitWristInput {
        OrbitWristInput(bad: b.bad, warn: b.warn, working: b.working, total: b.total,
                        down: b.problems.filter { $0.tone == "bad" }.map(\.name), slow: b.problems.filter { $0.tone == "warn" }.map(\.name),
                        checkedAt: nil)
    }

    func snapshot(at now: Date) -> WatchSnapshot? {
        let zone = TimeZone.current
        let forgotten = UserDefaults.standard.bool(forKey: Self.forgottenKey) || UserDefaults.standard.bool(forKey: Self.demoKey)
        let reading = last ?? OrbitShared.readBriefing().map { (Self.input(from: $0), $0.updatedAt) }
        let snapshot = reading.map { r in
            OrbitWristBuilder.snapshot(r.input, incident: incident, hideNames: OrbitShared.readFocus().hideNames,
                                       readAt: min(r.readAt, now), now: now, zone: zone)
        }
        return WatchSnapshot.outgoing(reading: forgotten ? nil : snapshot, forgotten: forgotten, at: now, zone: zone)
    }

    // MARK: «افحص الآن» and «برامجك» from the wrist

    /// The watch's handoff: a screen name (`check`, `roster`, `orbit`), never a record. Anything else is ignored.
    static func open(activity: NSUserActivity) -> Bool {
        guard activity.activityType == handoffType else { return false }
        switch (activity.userInfo?["route"] as? String) ?? "" {
        case "check": ShellModel.shared.checkNow()
        case "roster": ShellModel.shared.open("roster")
        case "orbit": ShellModel.shared.open("orbit")
        default: break
        }
        return true
    }
}
