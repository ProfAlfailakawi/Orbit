import SwiftUI
import WebKit
import Combine
import UIKit
import CoreSpotlight
import WidgetKit
#if canImport(ActivityKit)
import ActivityKit
#endif

// MARK: - What a person is asked to confirm, and what the app tells them afterwards

enum OPending: Equatable, Identifiable {
    case logout
    var id: String { "logout" }
}

// MARK: - The page, as the native screens see it

/// The page (not a second network stack) holds the session and computes every status: the app never learns a token. The page
/// publishes a snapshot (`window.__nativeData`); this object reads it, keeps the last good reading on disk for the person it
/// belongs to (never for another), reads the few server answers the page lets it read, and offers the closed list of actions.
@MainActor
final class OrbitNative: ObservableObject {
    static let shared = OrbitNative()

    let store: KitStore
    let resource = KitResource<OData>()
    /// Who the page says is signed in (changes when another account signs in; the cache follows).
    @Published private(set) var identity: String?
    /// The page speaks the native protocol (it has published a reading at least once this run). Before that, and on an older page
    /// that never does, the web is what shows.
    @Published private(set) var protocolSeen = false
    /// The shell has waited long enough for the first reading: an older page gets its web screens back.
    @Published private(set) var waitedOut = false
    /// Destinations whose person chose «افتح في الويب» (or whose action lives on the web, like the passkey panel).
    @Published private(set) var webForced: Set<String> = []
    @Published var pending: OPending?
    @Published var toast: OToast?
    /// Actions in flight (a second tap on a writing control does nothing).
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var explanations: [String: OExplainState] = [:]
    /// Mirrored into `OLogoBook` (OrbitDesign.swift), which is what the shared avatar draws from.
    @Published private(set) var logos: [String: UIImage] = [:] { didSet { OLogoBook.shared.images = logos } }
    @Published private(set) var now = Date()
    /// Another screen asked the roster to open its «إضافة برنامج» form (it clears this once it has).
    @Published var addRequested = false
    /// The page's language is English (the native words follow it).
    @Published private(set) var english = false
    /// Spotlight (or a notification) asked for one program: the roster opens its page (it clears this once it has).
    @Published var programRequest: String?

    private var pulling: Task<Void, Never>?
    private var waiting: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var logoTask: Task<Void, Never>?
    private var logoStamp: (ids: Set<String>, at: Date)?
    private var clock: AnyCancellable?
    private var bag = Set<AnyCancellable>()

    var data: OData? { resource.value }

    init() {
        OrbitConfig.install()
        store = KitStore(namespace: KitConfig.current.cacheNamespace)
        // The resource is a nested observable: its changes must redraw whoever watches this object (explicit, not implicit).
        resource.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        if let last = UserDefaults.standard.string(forKey: Self.lastIdentityKey) { store.identity = last; identity = last }
        // «آخر فحص» is relative: it moves on by itself (once a minute), without any request.
        clock = Timer.publish(every: 60, on: .main, in: .common).autoconnect().sink { [weak self] t in self?.now = t }
    }

    private static let lastIdentityKey = "orbit.native.lastIdentity"

    /// The native layer replaces a destination only when the page speaks the native protocol (or is about to).
    var showsNative: Bool { protocolSeen || !waitedOut }

    /// The shell saw destinations appear: give the page a moment to publish its first reading.
    func noteSignedIn() {
        guard !protocolSeen else { pull(); return }
        waiting?.cancel()
        waitedOut = false
        waiting = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled else { return }
            self?.waitedOut = true
        }
        pull()
    }

    /// Which destinations have a native screen, and whether the native layer is up for this one.
    /// Web-first (owner, Dec 9 2026): every destination shows the page itself inside the native chrome (tab bar, Duo rail,
    /// widgets, Siri, Live Activities). The page is the more beautiful screen and carries the «إعادة المدار» signature.
    /// The native screens stay compiled as the fallback design; add an id back here to route it natively again.
    static let screens: Set<String> = []
    func showsNative(for id: String?) -> Bool {
        guard showsNative, let id, Self.screens.contains(id) else { return false }
        return !webForced.contains(id)
    }
    func offersReturn(to id: String?) -> Bool {
        guard protocolSeen, let id, Self.screens.contains(id) else { return false }
        return webForced.contains(id)
    }
    func forceWeb(_ id: String) { KitHaptics.select(); webForced.insert(id) }
    func returnToNative(_ id: String) { KitHaptics.select(); webForced.remove(id) }

    // MARK: Page -> native

    /// The page announced new data (or the person pulled to refresh): read it and settle.
    func pull(force: Bool = true) {
        pulling?.cancel()
        pulling = Task { [weak self] in
            guard let self else { return }
            let json = try? await Self.readPage()
            if let json, json != Self.absent, !self.protocolSeen { self.protocolSeen = true }
            if OGate.forgetsReading(json) { self.forget(); return }
            if let d = OData.decode(json) { self.adopt(identity: d.identity) }
            await self.resource.load(key: "data", store: self.store, force: force) {
                guard let json = try await Self.readPage(), json != Self.absent, let d = OData.decode(json) else {
                    // The page is there but gave nothing readable: that is a failed reading, not a lost connection.
                    throw KitError.server(0, KitConfig.say("تعذّرت قراءة الشاشة من الصفحة. أعد المحاولة.", "The screen could not be read from the page. Try again."))
                }
                return d
            }
            if let d = self.data {
                KitConfig.english = d.english; if self.english != d.english { self.english = d.english }; self.loadLogosIfNeeded(for: d)
                if case .loaded(_, let stale, _) = self.resource.state, !stale { self.publishSystem(d) }
            }
        }
    }

    // MARK: Widgets and Spotlight (on this device only, nothing secret, cleared with the account)

    private var lastBriefing: OrbitBriefing?
    private var lastSpotlight: [OrbitSpotlight.Entry] = []

    private func publishSystem(_ d: OData) {
        OrbitLiveActivity.sync(with: d)
        if let b = OrbitBriefingBuild.make(from: d), !OrbitSpotlight.sameReading(b, lastBriefing) {
            lastBriefing = b
            OrbitShared.writeBriefing(b)
            WidgetCenter.shared.reloadAllTimelines()
        }
        let entries = OrbitSpotlight.entries(from: d)
        guard entries != lastSpotlight else { return }
        lastSpotlight = entries
        // Siri and Shortcuts learn the new program names for the «افتح <برنامج>» phrase.
        OrbitShortcuts.updateAppShortcutParameters()
        let en = d.english
        let items = entries.map { e -> CSSearchableItem in
            let a = CSSearchableItemAttributeSet(contentType: .content)
            a.title = e.title
            a.contentDescription = e.detail.isEmpty ? (en ? "Orbit" : "أوربت") : e.detail
            a.keywords = e.keywords
            let item = CSSearchableItem(uniqueIdentifier: OrbitSpotlight.programPrefix + e.id, domainIdentifier: OrbitSpotlight.domain, attributeSet: a)
            item.expirationDate = Date().addingTimeInterval(14 * 24 * 3600)   // a stale entry never outlives its reading
            // iOS 18: the result is the same program Shortcuts and Siri know (`OrbitProgramEntity`), so «open it» works from Spotlight.
            if #available(iOS 18.0, *), let row = d.rows.first(where: { $0.id == e.id }) {
                item.associateAppEntity(OrbitProgramEntity(OrbitIntentLogic.Program(id: row.id, name: row.name, detail: row.text, tone: row.tone)), priority: row.tone.rank == 0 ? 2 : 1)
            }
            return item
        }
        let index = CSSearchableIndex.default()
        index.deleteSearchableItems(withDomainIdentifiers: [OrbitSpotlight.domain]) { _ in
            if !items.isEmpty { index.indexSearchableItems(items, completionHandler: nil) }
        }
    }

    private func clearSystem() {
        OrbitLiveActivity.endAll()
        lastBriefing = nil
        lastSpotlight = []
        OrbitShared.clear()
        WidgetCenter.shared.reloadAllTimelines()
        CSSearchableIndex.default().deleteSearchableItems(withDomainIdentifiers: [OrbitSpotlight.domain], completionHandler: nil)
    }

    private func adopt(identity next: String) {
        guard identity != next else { return }
        // Someone else is signed in (the demo, or the operator): nothing of the previous account stays on disk.
        if let old = identity, old != next { store.erase(); resource.reset(); explanations = [:]; logos = [:]; logoStamp = nil; clearSystem() }
        identity = next
        store.identity = next
        UserDefaults.standard.set(next, forKey: Self.lastIdentityKey)
    }

    /// Signed out or refused: no folder, no reading, no person, no logo in memory.
    func forget() {
        clearSystem()
        programRequest = nil
        store.erase()
        store.identity = nil
        identity = nil
        resource.reset()
        explanations = [:]
        logos = [:]
        logoStamp = nil
        logoTask?.cancel()
        webForced = []
        pending = nil
        toast = nil
        busy = []
        UserDefaults.standard.removeObject(forKey: Self.lastIdentityKey)
    }

    /// What reading the page gives when it has no `__nativeData` at all (an older page).
    private static let absent = "__absent__"

    @MainActor
    private static func readPage() async throws -> String? {
        guard let web = ShellModel.shared.bridge.webView else { throw KitError.server(0, KitConfig.say("الصفحة لم تُحمَّل بعد.", "The page has not loaded yet.")) }
        do {
            let any = try await web.callAsyncJavaScript("if (typeof window.__nativeData === 'undefined') return '\(absent)'; return window.__nativeData ? JSON.stringify(window.__nativeData) : null;",
                                                        arguments: [:], in: nil, contentWorld: .page)
            return any as? String
        } catch { throw KitError.server(0, KitConfig.say("الصفحة لا تردّ الآن.", "The page is not responding right now.")) }
    }

    // MARK: Server reads, through the page

    struct Answer { var status: Int; var text: String }

    /// One of the closed list of reads, made by the page itself with its own token (or the demo header).
    private func request(_ method: String, _ path: String, body: [String: Any]? = nil) async -> Answer? {
        guard ORequest.isAllowed(method: method, path: path), let web = ShellModel.shared.bridge.webView else { return nil }
        let json = body.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map { String(decoding: $0, as: UTF8.self) }
        do {
            let any = try await web.callAsyncJavaScript(
                "const run = window.__nativeRequest; if (typeof run !== 'function') return { status: -4 }; try { const r = await run({ method: method, path: path, body: body, timeoutMs: 20000 }); return { status: r.status, text: r.text }; } catch (e) { return { status: -3 }; }",
                arguments: ["method": method, "path": path, "body": json.map { $0 as Any } ?? NSNull()], in: nil, contentWorld: .page)
            guard let d = any as? [String: Any], let status = (d["status"] as? NSNumber)?.intValue else { return nil }
            return Answer(status: status, text: (d["text"] as? String) ?? "")
        } catch { return nil }
    }

    /// The Live Activity's own push token, so the server's watch runs can update or end the card while the app sleeps.
    /// Through the page (its session), like every other server call. Best effort: the app keeps the card true on its own too.
    func registerLiveActivity(token: String, since: Date, english: Bool) async {
        _ = await request("POST", "/api/push/live-activity", body: ["token": token, "since": since.timeIntervalSince1970, "english": english])
    }
    func forgetLiveActivity(token: String) async {
        _ = await request("POST", "/api/push/live-activity-end", body: ["token": token])
    }

    /// «تقرير الأسبوع»: the server builds it; nil when it could not be read.
    func weeklyReport() async -> String? {
        guard let a = await request("GET", "/api/weekly-report"), a.status == 200,
              let o = try? JSONSerialization.jsonObject(with: Data(a.text.utf8)) as? [String: Any],
              let text = o["text"] as? String, !text.isEmpty else { return nil }
        return text
    }

    /// «اشرح» for one program. A second tap while it is loading does nothing.
    func explain(_ id: String) async {
        if case .loading = explanations[id] { return }
        explanations[id] = .loading
        let a = await request("POST", "/api/explain", body: ["id": id])
        guard identity != nil else { return }
        if let a, a.status == 200, let e = try? JSONDecoder().decode(OExplanation.self, from: Data(a.text.utf8)) {
            explanations[id] = .done(e)
            KitHaptics.select()
        } else {
            let msg: String
            switch a?.status {
            case nil, .some(-4), .some(-3): msg = KitConfig.say("تعذّر الوصول إلى الصفحة الآن، حاول بعد قليل.", "Could not reach the page, try again shortly.")
            case .some(401), .some(403): msg = KitConfig.say("انتهت الجلسة. ادخل مرة أخرى.", "Your session ended. Sign in again.")
            default: msg = KitConfig.say("تعذر الشرح الآن، حاول بعد قليل.", "Could not explain it right now, try again shortly.")
            }
            explanations[id] = .failed(msg)
            KitHaptics.error()
        }
    }
    func clearExplanation(_ id: String) { explanations[id] = nil }

    // MARK: Logos (shown exactly as the server sends them; never changed)

    func loadLogosIfNeeded(for d: OData) {
        let ids = Set(d.rows.map(\.id))
        if ids.isEmpty { return }
        if let s = logoStamp, s.ids == ids, Date().timeIntervalSince(s.at) < 600 { return }
        logoStamp = (ids, Date())
        logoTask?.cancel()
        logoTask = Task { [weak self] in
            guard let self, let a = await self.request("GET", "/api/logos"), a.status == 200,
                  let o = try? JSONSerialization.jsonObject(with: Data(a.text.utf8)) as? [String: Any],
                  let map = o["logos"] as? [String: Any] else { return }
            var out: [String: UIImage] = [:]
            for (id, v) in map {
                guard let src = (v as? [String: Any])?["src"] as? String, let bytes = OAvatar.imageData(fromDataURI: src), let img = UIImage(data: bytes) else { continue }
                out[id] = img
            }
            guard !Task.isCancelled, self.identity != nil else { return }
            self.logos = out
        }
    }

    // MARK: Native -> page

    /// Runs one allowed action in the page. A second request for the same action while one is in flight is dropped.
    @discardableResult
    func perform(_ action: OAction, argument: Any? = nil, key: String? = nil, silent: Bool = false) async -> OActionResult {
        guard OAction.allowed.contains(action.rawValue), let web = ShellModel.shared.bridge.webView else { return OActionResult(ok: false, code: "failed") }
        let slot = key ?? action.rawValue
        guard !busy.contains(slot) else { return OActionResult(ok: false, code: "busy") }
        busy.insert(slot)
        defer { busy.remove(slot) }
        let result: OActionResult
        do {
            let raw = try await web.callAsyncJavaScript(
                "const run = window.__nativeDataActions; if (typeof run !== 'function') return { ok: false, code: 'not-allowed' }; return await run(name, arg);",
                arguments: ["name": action.rawValue, "arg": argument ?? NSNull()], in: nil, contentWorld: .page)
            result = OActionResult.parse(raw)
        } catch {
            result = OActionResult(ok: false, code: "failed")
        }
        if result.ok { KitHaptics.success() } else if result.code != "busy" { KitHaptics.error() }
        if !result.ok, result.code != "busy", !silent {
            show(OToast(message: result.friendly(english: KitConfig.english), tone: .problem))
        }
        // The page republishes on its own; ask once more so a quick answer is not missed.
        if result.ok { try? await Task.sleep(nanoseconds: 350_000_000); pull() }
        return result
    }

    func isBusy(_ key: String) -> Bool { busy.contains(key) }
    func isBusy(_ action: OAction) -> Bool { busy.contains(action.rawValue) }

    func show(_ t: OToast) {
        toast = t
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    /// Text for the clipboard: the page builds it (its own buildCopyText), the app only copies it.
    func copy(scope: String) async -> Bool {
        let r = await perform(.copy, argument: scope, key: "copy-" + scope)
        guard r.ok, let text = r.text, !text.isEmpty else { return false }
        UIPasteboard.general.string = text
        return true
    }

    /// The confirmed step the sheet asked for.
    func confirm(_ p: OPending) async {
        pending = nil
        switch p {
        case .logout:
            let r = await perform(.logout)
            if r.ok { forget() }
        }
    }

    /// «إزالة» a program the owner added. The caller has already asked for confirmation.
    func remove(_ id: String) async -> OActionResult {
        await perform(.remove, argument: id, key: "remove-" + id, silent: true)
    }

    /// «البصمة»: the passkey panel is a web dialog, so the page is lifted over the native screen for it.
    func openPasskeys() {
        forceWeb("account")
        ShellModel.shared.openDestination(ShellScript.accountID)
    }
}


// MARK: - Live Activity: an open incident, started by the app; kept true by the app and by the server's watch runs (push token)

@MainActor
enum OrbitLiveActivity {
    #if canImport(ActivityKit)
    /// Activity id -> its push token (hex), once iOS hands one over; the server is told to forget it when the app ends the card.
    private static var tokens: [String: String] = [:]
    private static var watched: Set<String> = []
    #endif

    /// One reading in, at most one change out. Needs a trustworthy reading: a failed refresh neither starts nor ends anything.
    static func sync(with d: OData, now: Date = Date()) {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *), ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let all = Activity<OrbitIncidentAttributes>.activities
        // A card past its stale date is still on the Lock Screen: it is the running one (updated or ended), not a stranger to replace.
        let running = all.filter { $0.activityState == .active || $0.activityState == .stale }
        for extra in running.dropFirst() { finish(extra, nil, .immediate) }
        let current = running.first
        if let current { watchToken(current) }
        let quiet = OrbitShared.readFocus().quietLockScreen
        let usable = OrbitLive.usable(d)
        if OrbitLive.clearsHidden(usable: usable, bad: d.count(.bad)) { OrbitShared.writeLiveHidden(false) }
        switch OrbitLive.decide(usable: usable, bad: d.count(.bad), running: current != nil, quiet: quiet, hidden: OrbitShared.readLiveHidden()) {
        case .none: break
        case .end:
            // A Focus asked for a quiet Lock Screen: the card leaves now; the next reading after the Focus ends brings it back.
            if let current { finish(current, nil, .immediate) }
        case .start:
            guard let state = OrbitLive.incident(from: d, since: now, now: now) else { return }
            // A «back to normal» card still on screen from the last incident makes way for the new one.
            for old in all where old.activityState != .active && old.activityState != .stale { finish(old, nil, .immediate) }
            do {
                let started = try Activity.request(attributes: OrbitIncidentAttributes(),
                                                   content: ActivityContent(state: state, staleDate: now.addingTimeInterval(OrbitLive.staleAfter)), pushType: .token)
                watchToken(started)
            } catch { NSLog("[Live] request failed: %@", String(describing: error)) }
        case .update:
            guard let current, var state = OrbitLive.incident(from: d, since: current.content.state.since, now: now) else { return }
            state.recovered = false
            let content = ActivityContent(state: state, staleDate: now.addingTimeInterval(OrbitLive.staleAfter))
            Task { await current.update(content) }
        case .recover:
            guard let current else { return }
            var state = current.content.state
            state.bad = 0; state.warn = d.count(.warn); state.working = d.working; state.total = d.verifiable.count; state.recovered = true
            finish(current, ActivityContent(state: state, staleDate: nil), .after(now.addingTimeInterval(OrbitLive.recoveredStays)))
        }
        #endif
    }

    /// Sign-out, another account, or a refused session: nothing of the person stays on the Lock Screen.
    static func endAll() {
        #if canImport(ActivityKit)
        guard #available(iOS 16.2, *) else { return }
        for a in Activity<OrbitIncidentAttributes>.activities { finish(a, nil, .immediate) }
        #endif
    }

    #if canImport(ActivityKit)
    /// Ends a card and tells the server to stop sending to it.
    @available(iOS 16.2, *)
    private static func finish(_ a: Activity<OrbitIncidentAttributes>, _ content: ActivityContent<OrbitIncidentState>?, _ policy: ActivityUIDismissalPolicy) {
        // After a launch in the background (the «أخفِ» button) the token was never watched here: the activity still knows it.
        if let token = tokens.removeValue(forKey: a.id) ?? a.pushToken.map(OrbitLive.hex) { Task { await OrbitNative.shared.forgetLiveActivity(token: token) } }
        Task { await a.end(content, dismissalPolicy: policy) }
    }

    /// Hands the card's push token (and each new one iOS rotates to) to the server. Once per activity per launch.
    @available(iOS 16.2, *)
    private static func watchToken(_ a: Activity<OrbitIncidentAttributes>) {
        guard watched.insert(a.id).inserted else { return }
        Task { @MainActor in
            for await data in a.pushTokenUpdates {
                let hex = OrbitLive.hex(data)
                tokens[a.id] = hex
                let s = a.content.state
                await OrbitNative.shared.registerLiveActivity(token: hex, since: s.since, english: s.english)
            }
            watched.remove(a.id)
        }
    }
    #endif
}
