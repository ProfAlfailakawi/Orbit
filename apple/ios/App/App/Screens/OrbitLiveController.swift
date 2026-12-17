import Foundation
import Security
import UIKit
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - Live Activity: an open incident, kept by the app (LiveActivityKit) and by the server's runs (push tokens)

/// The device's Live Activity key (see POST /api/push/live-device). App only; readable after first unlock, because a
/// push-to-start launches the app while the phone is locked; never carried to another device.
enum OrbitLiveKey {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.dralfailakawi.orbit.live",
         kSecAttrAccount as String: "device-key"]
    }
    static func read() -> String? {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ key: String) {
        delete()
        var add = query
        add[kSecValueData as String] = Data(key.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
    static func delete() { SecItemDelete(query as CFDictionary) }
}

#if canImport(ActivityKit)
/// What the kit does not know about Orbit: one card per device, and the bodies the server takes.
@available(iOS 16.2, *)
@MainActor
final class OrbitLiveHost: LiveHost {
    typealias Attributes = OrbitIncidentAttributes
    static let englishKey = OrbitLiveHostKeys.english

    static let shared = OrbitLiveHost()
    static let coordinator = LiveCoordinator(
        host: OrbitLiveHost.shared,
        paths: LivePaths(register: "/api/live/register", unregister: "/api/live/unregister",
                         registerStart: "/api/live/start-register", removeStart: "/api/live/start-remove", prefix: "orbit.live"),
        transport: LiveTransport(baseURL: OrbitConfig.baseURL, send: { request in
            guard let (_, response) = try? await URLSession.shared.data(for: request) else { return nil }
            let status = (response as? HTTPURLResponse)?.statusCode
            // A key the server no longer knows: forget it, so the next signed-in reading asks for a new one.
            if status == 401 { OrbitLiveKey.delete() }
            return status
        }))

    func liveKey(_ attributes: OrbitIncidentAttributes) -> String { attributes.kind }

    func registration(_ activity: Activity<OrbitIncidentAttributes>, token: String) -> [String: String]? {
        guard let key = OrbitLiveKey.read(), OrbitLiveRules.kindOn(hide: OrbitCalm.hideMemory, settings: OrbitCalm.settings) else { return nil }
        let s = activity.content.state
        return ["key": key, "activityId": activity.id, "token": token, "since": String(Int(s.since.timeIntervalSince1970)),
                "english": String(s.english), "names": String(!OrbitShared.readFocus().hideNames)]
            .merging(OrbitCalm.wireBody()) { a, _ in a }
    }

    func startRegistration(token: String) -> [String: String]? {
        let focus = OrbitShared.readFocus()
        // Switched off on the «شاشة القفل» page: the server is never given the means to start a card.
        guard let key = OrbitLiveKey.read(), !focus.quietLockScreen,
              OrbitLiveRules.kindOn(hide: OrbitCalm.hideMemory, settings: OrbitCalm.settings) else { return nil }
        return ["key": key, "token": token, "english": String(UserDefaults.standard.bool(forKey: Self.englishKey)), "names": String(!focus.hideNames)]
            .merging(OrbitCalm.wireBody()) { a, _ in a }
    }

    /// A swipe is a hide of this incident, the same as the button: remembered, counted, and the third one asks.
    func dismissedByPerson(key: String) {
        OrbitShared.writeLiveHidden(true)
        Task { await OrbitCalm.hidden(since: nil) }
    }
}
#endif

/// What the calm charter remembers on this phone: the person's switches, the hidden incidents, the counters, and one question
/// waiting to be asked. Small JSON in UserDefaults (the kit's `LiveCalmStore`); nothing leaves the phone except the sound choices
/// (quiet hours, the alert switch), which the server needs to keep a sound away from a quiet hour.
@MainActor
enum OrbitCalm {
    static let book = OrbitCalmBook(store: LiveCalmStore(prefix: "orbit.live"))
    static var settings: LiveCalmSettings {
        get { book.settings }
        set { book.settings = newValue }
    }
    static var hideMemory: LiveHideMemory { book.hideMemory }

    /// This phone's APNs token (the app delegate keeps it), so the server can give the ordinary notification the same sound choices.
    static var apnsToken: String? { UserDefaults.standard.string(forKey: "orbit.apnsToken") }
    /// What travels to the server about sound: the window, the offset, the switch, and (when known) this phone's APNs token.
    static func wireBody() -> [String: String] {
        var body = OrbitLiveRules.wire(settings)
        if let token = apnsToken { body["apns"] = token }
        return body
    }

    static func record(_ event: LiveMetrics.Event) { book.record(event) }
    static func seen(since: Date) { book.seen(since: since) }

    /// «أخفِ» or a swipe. `since` nil: the incident last seen. The third one asks, once.
    static func hidden(since: Date?) async {
        if case .askToStop = book.hide(since: since) { await askIfPending() }
    }

    /// The one question, once ever. Only with the app in front (a hide from the Lock Screen waits for the next time it opens).
    static func askIfPending() async {
        guard book.askPending, UIApplication.shared.applicationState == .active, let top = topController() else { return }
        book.askPending = false
        let q = OrbitCardWords.stopQuestion(english: UserDefaults.standard.bool(forKey: OrbitLiveHostKeys.english))
        let stop: Bool = await withCheckedContinuation { cont in
            let alert = UIAlertController(title: nil, message: q.text, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: q.keep, style: .cancel) { _ in cont.resume(returning: false) })
            alert.addAction(UIAlertAction(title: q.stop, style: .destructive) { _ in cont.resume(returning: true) })
            top.present(alert, animated: true)
        }
        book.answer(stop: stop)
        if stop { OrbitLiveActivity.settingsChanged() }
    }

    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}

enum OrbitLiveHostKeys { static let english = "orbit.live.english" }

@MainActor
enum OrbitLiveActivity {
    /// Once, at launch.
    static func start() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let kit = OrbitLiveHost.coordinator
        kit.start()
        enforceSwitches()
        // A card the server started just before it heard of the switch leaves as soon as it arrives.
        Task {
            for await activity in Activity<OrbitIncidentAttributes>.activityUpdates {
                if !OrbitLiveRules.kindOn(hide: OrbitCalm.hideMemory, settings: OrbitCalm.settings) { kit.end(activity) }
            }
        }
        // The sound choices reach the server again (a change made offline, a new time zone); the server writes nothing when they are the same.
        postSettings()
        #endif
    }

    /// Quiet hours or the alert switch changed (or the person answered «stop»): the server hears it, the card follows it.
    static func settingsChanged() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        postSettings()
        let kit = OrbitLiveHost.coordinator
        if !enforceSwitches() { return }
        kit.refreshStartRegistration()
        if let d = OrbitNative.shared.freshData { sync(with: d) }
        #endif
    }

    /// What is switched off leaves the Lock Screen now. False: the incident card is off (and the server is told to start none).
    @available(iOS 16.2, *)
    @discardableResult
    private static func enforceSwitches() -> Bool {
        if !OrbitCalm.settings.cardAllowed(kind: OrbitCardKinds.run) {
            let key = OrbitLiveKey.read()
            Task { for activity in Activity<OrbitRunAttributes>.activities { await OrbitRunTracking.stop(activity, key: key) } }
        }
        guard OrbitLiveRules.kindOn(hide: OrbitCalm.hideMemory, settings: OrbitCalm.settings) else {
            OrbitLiveHost.coordinator.endAll()
            OrbitLiveHost.coordinator.removeStartRegistration()
            return false
        }
        return true
    }

    /// The APNs token arrives a moment before the web layer tells the server about it: the choices follow a little later.
    static func resendSettingsSoon() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        Task { try? await Task.sleep(nanoseconds: 10_000_000_000); postSettings() }
        #endif
    }

    private static func postSettings() {
        #if canImport(ActivityKit)
        guard let key = OrbitLiveKey.read() else { return }
        var body = OrbitCalm.wireBody()
        body["key"] = key
        Task { _ = await LiveTransport(baseURL: OrbitConfig.baseURL).post("/api/live/settings", body) }
        #endif
    }

    /// One reading in, at most one change out. Needs a trustworthy reading: a failed refresh neither starts nor ends anything.
    static func sync(with d: OData, now: Date = Date()) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let kit = OrbitLiveHost.coordinator
        // Switched off in Settings: whatever is up leaves and the server stops.
        guard kit.enabled else { kit.endAll(); kit.removeStartRegistration(); return }
        // Switched off on the «شاشة القفل» page, or stopped by the person's answer: the same, until they turn it back on.
        let calm = OrbitCalm.settings, memory = OrbitCalm.hideMemory
        guard OrbitLiveRules.kindOn(hide: memory, settings: calm) else { kit.endAll(); kit.removeStartRegistration(); return }
        Task { await OrbitCalm.askIfPending() }
        let usable = OrbitLive.usable(d)
        if usable { UserDefaults.standard.set(d.english, forKey: OrbitLiveHost.englishKey) }
        let focus = OrbitShared.readFocus()
        if focus.quietLockScreen { kit.removeStartRegistration() } else if usable { kit.refreshStartRegistration() }

        // One card for the person: the kit's engine picks it (this incident, unless it was hidden), and every other card leaves.
        let incidentSince = kit.activities.first { $0.activityState == .active || $0.activityState == .stale }?.content.state.since ?? now
        let pick = OrbitLiveRules.pick(since: incidentSince, hide: memory, settings: calm)
        let plan = LiveReconcile.plan(kit.cards(), picking: pick)
        for id in plan.end { kit.end(kit.activity(id)) }
        for id in plan.forget { kit.unregister(id) }
        let current = kit.activity(plan.keep)
        if OrbitLive.clearsHidden(usable: usable, bad: d.count(.bad)) { OrbitShared.writeLiveHidden(false) }
        if let current { OrbitCalm.seen(since: current.content.state.since) }
        switch OrbitLive.decide(usable: usable, bad: d.count(.bad), running: current != nil,
                                quiet: focus.quietLockScreen, hidden: OrbitShared.readLiveHidden() || pick.primary == nil) {
        case .none: break
        case .end:
            // A Focus asked for a quiet Lock Screen: the card leaves now; the next reading after the Focus ends brings it back.
            kit.end(current)
        case .start:
            guard let state = OrbitLive.incident(from: d, since: now, now: now, hideNames: focus.hideNames) else { return }
            kit.request(OrbitIncidentAttributes(), content: content(state, now: now))
            OrbitCalm.seen(since: now)
        case .update:
            guard let current, var state = OrbitLive.incident(from: d, since: current.content.state.since, now: now, hideNames: focus.hideNames) else { return }
            state.today = current.content.state.today
            state.checked = current.content.state.checked
            kit.update(current, content: content(state, now: now))
        case .recover:
            guard let current else { return }
            kit.end(current, final: OrbitLive.recovered(from: d, after: current.content.state, now: now), linger: OrbitLive.recoveredStays)
        }
        #endif
    }

    /// The Focus filter changed what may show.
    static func focusChanged(_ d: OData?) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let kit = OrbitLiveHost.coordinator
        if OrbitShared.readFocus().quietLockScreen { kit.endAll(); kit.removeStartRegistration(); return }
        kit.refreshStartRegistration()
        if let d { sync(with: d) }
        #endif
    }

    /// «أخفِ»: the card goes and the server is told before the background run ends.
    static func hide() async {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let kit = OrbitLiveHost.coordinator
        let since = kit.activities.first?.content.state.since
        for a in kit.activities { await kit.end(a)?.value }
        await OrbitCalm.hidden(since: since)
        #endif
    }

    /// «افحص الآن»: the server visits the sites and pushes what it finds to the card. A second tap within a minute does nothing.
    static func checkNow() async {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *), let key = OrbitLiveKey.read() else { return }
        OrbitCalm.record(.tapped)
        _ = await LiveTransport(baseURL: OrbitConfig.baseURL).post("/api/live/check", ["key": key])
        #endif
    }

    /// Sign-out, another account, or a refused session: nothing of the person stays on the Lock Screen, and the server
    /// forgets this device (queued, so it also happens after an offline sign-out).
    static func signOut() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let kit = OrbitLiveHost.coordinator
        kit.endAll()
        kit.removeStartRegistration()
        let runKey = OrbitLiveKey.read()
        Task {
            for activity in Activity<OrbitRunAttributes>.activities { await OrbitRunTracking.stop(activity, key: runKey) }
        }
        if let key = runKey {
            OrbitLiveKey.delete()
            Task { await kit.outbox.enqueue("/api/live/revoke", ["key": key]); await kit.outbox.flush() }
        }
        #endif
    }

    #if canImport(ActivityKit)
    @available(iOS 16.2, *)
    private static func content(_ state: OrbitIncidentState, now: Date) -> ActivityContent<OrbitIncidentState> {
        ActivityContent(state: state, staleDate: now.addingTimeInterval(OrbitLive.staleAfter), relevanceScore: 100)
    }
    #endif
}

#if canImport(ActivityKit)
@available(iOS 16.2, *)
@MainActor
enum OrbitRunTracking {
    struct Run: Decodable, Identifiable {
        let id: String
        let workflow: String
        let phase: String
        let started: Double
    }
    struct List: Decodable { let project: String; let runs: [Run] }
    static func list(_ platform: String) async -> List? {
        guard let key = OrbitLiveKey.read() else { return nil }
        var request = URLRequest(url: OrbitConfig.baseURL.appendingPathComponent("api/live/runs/list"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["key": key, "platform": platform])
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(List.self, from: data)
    }
    static func start(_ run: Run, platform: String, project: String, english: Bool) -> Bool {
        guard let key = OrbitLiveKey.read(), ActivityAuthorizationInfo().areActivitiesEnabled,
              OrbitCalm.settings.cardAllowed(kind: OrbitCardKinds.run) else { return false }
        if Activity<OrbitRunAttributes>.activities.contains(where: { $0.attributes.runId == platform + ":" + run.id }) { return true }
        let state = OrbitIncidentState(bad: 0, warn: 0, working: 0, total: 0,
            since: Date(timeIntervalSince1970: run.started / 1000), english: english, recovered: false,
            runProject: project, runWorkflow: run.workflow, runPhase: run.phase)
        do {
            let activity = try Activity.request(attributes: OrbitRunAttributes(runId: platform + ":" + run.id),
                content: ActivityContent(state: state, staleDate: Date().addingTimeInterval(180)), pushType: .token)
            Task {
                var previous: String?
                for await bytes in activity.pushTokenUpdates {
                    let token = bytes.map { String(format: "%02x", $0) }.joined()
                    #if DEBUG
                    let env = "sandbox"
                    #else
                    let env = "production"
                    #endif
                    let status = await LiveTransport(baseURL: OrbitConfig.baseURL).post("/api/live/runs/register",
                        ["key": key, "token": token, "platform": platform, "run": run.id,
                         "english": String(english), "env": env])
                    if status != 200 {
                        await activity.end(nil, dismissalPolicy: .immediate)
                        return
                    }
                    if let previous, previous != token {
                        _ = await LiveTransport(baseURL: OrbitConfig.baseURL).post("/api/live/runs/stop", ["key": key, "token": previous])
                    }
                    previous = token
                }
            }
            Task {
                for await state in activity.activityStateUpdates {
                    if state == .dismissed || state == .ended {
                        await stop(activity, key: key)
                        break
                    }
                }
            }
            return true
        } catch { return false }
    }
    static func stop(_ activity: Activity<OrbitRunAttributes>, key: String?) async {
        if let key, let bytes = activity.pushToken {
            let token = bytes.map { String(format: "%02x", $0) }.joined()
            _ = await LiveTransport(baseURL: OrbitConfig.baseURL).post("/api/live/runs/stop", ["key": key, "token": token])
        }
        await activity.end(nil, dismissalPolicy: .immediate)
    }
}
#endif
