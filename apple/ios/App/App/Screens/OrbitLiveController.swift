import Foundation
import Security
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
    static let englishKey = "orbit.live.english"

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
        guard let key = OrbitLiveKey.read() else { return nil }
        let s = activity.content.state
        return ["key": key, "activityId": activity.id, "token": token, "since": String(Int(s.since.timeIntervalSince1970)),
                "english": String(s.english), "names": String(!OrbitShared.readFocus().hideNames)]
    }

    func startRegistration(token: String) -> [String: String]? {
        let focus = OrbitShared.readFocus()
        guard let key = OrbitLiveKey.read(), !focus.quietLockScreen else { return nil }
        return ["key": key, "token": token, "english": String(UserDefaults.standard.bool(forKey: Self.englishKey)), "names": String(!focus.hideNames)]
    }

    func dismissedByPerson(key: String) { OrbitShared.writeLiveHidden(true) }
}
#endif

@MainActor
enum OrbitLiveActivity {
    /// Once, at launch.
    static func start() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        OrbitLiveHost.coordinator.start()
        #endif
    }

    /// One reading in, at most one change out. Needs a trustworthy reading: a failed refresh neither starts nor ends anything.
    static func sync(with d: OData, now: Date = Date()) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        let kit = OrbitLiveHost.coordinator
        // Switched off in Settings: whatever is up leaves and the server stops.
        guard kit.enabled else { kit.endAll(); kit.removeStartRegistration(); return }
        let usable = OrbitLive.usable(d)
        if usable { UserDefaults.standard.set(d.english, forKey: OrbitLiveHost.englishKey) }
        let focus = OrbitShared.readFocus()
        if focus.quietLockScreen { kit.removeStartRegistration() } else if usable { kit.refreshStartRegistration() }

        let plan = LiveReconcile.plan(kit.cards(), desired: "incident")
        for id in plan.end { kit.end(kit.activity(id)) }
        for id in plan.forget { kit.unregister(id) }
        let current = kit.activity(plan.keep)
        if OrbitLive.clearsHidden(usable: usable, bad: d.count(.bad)) { OrbitShared.writeLiveHidden(false) }
        switch OrbitLive.decide(usable: usable, bad: d.count(.bad), running: current != nil,
                                quiet: focus.quietLockScreen, hidden: OrbitShared.readLiveHidden()) {
        case .none: break
        case .end:
            // A Focus asked for a quiet Lock Screen: the card leaves now; the next reading after the Focus ends brings it back.
            kit.end(current)
        case .start:
            guard let state = OrbitLive.incident(from: d, since: now, now: now, hideNames: focus.hideNames) else { return }
            kit.request(OrbitIncidentAttributes(), content: content(state, now: now))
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
        for a in kit.activities { await kit.end(a)?.value }
        #endif
    }

    /// «افحص الآن»: the server visits the sites and pushes what it finds to the card. A second tap within a minute does nothing.
    static func checkNow() async {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *), let key = OrbitLiveKey.read() else { return }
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
        if let key = OrbitLiveKey.read() {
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
