import SwiftUI
import Combine
import UIKit
import WebKit
import TipKit
import CoreSpotlight
import UniformTypeIdentifiers

// MARK: - Native shell (SwiftUI) around أوربت's web screens (generated from shellkit)
//
// The app keeps ONE Capacitor web view (MainViewController): passkeys, print,
// downloads, links and the Duo geometry bridge all live on it and keep working
// unchanged. The SwiftUI shell only adds native chrome for a signed-in teacher:
//   · compact width (iPhone, Duo closed): TabView with the system tab bar;
//   · regular width (iPad, Mac, Duo open):  NavigationSplitView with a sidebar.
// The single web view moves into whichever container is on screen.
//
// The shell never decides what a person may open. It reads the destinations the
// web app itself renders for the signed-in teacher (its dock) and, when one is
// chosen, presses that same web control. Roles, routes and rules stay in the web
// app and the server. A student (and anyone signed out) sees the page bare, as
// before: no native chrome around an exam.

struct ShellNavItem: Identifiable, Hashable {
    let id: String
    let label: String
    let badge: Int
    /// SF Symbol chosen by the web app for this destination.
    var symbol: String = "square.grid.2x2"
    /// The web app asks for this destination in the iPhone tab bar (at most four).
    var tab: Bool = false
    /// Section title in «المزيد» and the sidebar.
    var group: String = ""
}

struct ShellRequest: Equatable {
    let id: String
    let at = Date()
}

/// Where the web view currently sits; the page's stylesheet hides the web
/// controls the native chrome replaces in that position.
enum ShellPlacement: String {
    case bare = ""        // signed out, student, loading: the page as it is today
    case tabs             // root of an iPhone tab
    case stack            // pushed from «المزيد», under a native navigation bar
    case split            // detail column of the split view
}

enum ShellBrand {
    static let name = "أوربت"
    static let mark = "أ"
    static let primary = Color(red: 0.247, green: 0.275, blue: 0.878)
    static let deep = Color(red: 0.031, green: 0.051, blue: 0.110)
    static let menuID = "com.dralfailakawi.orbit.go"
}

@MainActor
final class ShellModel: ObservableObject {
    static let shared = ShellModel()

    let bridge = MainViewController()

    /// Every destination of the teacher's dock, in the web's order, «الرئيسية» first.
    @Published private(set) var destinations: [ShellNavItem] = []
    /// The page's own labels (always Arabic): `destinations` shows them in the page's language.
    private var rawDestinations: [ShellNavItem] = []
    /// The page's language is English: every word the shell itself shows follows it.
    @Published private(set) var english = false
    @Published private(set) var active: String?
    /// The web dock offers quick search (admin teachers).
    @Published private(set) var canSearch = false
    @Published var pageReady = false
    /// iPhone Duo closed: the system sets the tabs down the side (set by the web slot from the real tab bar).
    /// Web-first tab roots read it to keep the rail's top capsule there, and only there (as in الجدول).
    @Published var tabsOnSide = false
    /// iPhone Duo open: the app draws its own rail (`DuoRailShell`), so no system tab bar is expected and the
    /// system-bar logic (`tabsOnSide`, the rail's top capsule in a navigation bar) stays out of the way.
    @Published var customRail = false
    @Published var request: ShellRequest?

    /// Signed in as a teacher = the web app renders its dock. Before that the page is shown bare.
    var signedIn: Bool { !destinations.isEmpty }

    /// The iPhone tab bar: the destinations the web app marks as tabs (at most four); the rest live under «المزيد».
    var tabs: [ShellNavItem] { Array(destinations.filter(\.tab).prefix(4)) }
    var moreItems: [ShellNavItem] { let t = Set(tabs.map(\.id)); return destinations.filter { !t.contains($0.id) } }
    /// Destinations grouped as the web app groups them, in order.
    func grouped(_ list: [ShellNavItem]) -> [(title: String, items: [ShellNavItem])] {
        var out: [(title: String, items: [ShellNavItem])] = []
        for item in list {
            if let i = out.firstIndex(where: { $0.title == item.group }) { out[i].items.append(item) }
            else { out.append((item.group, [item])) }
        }
        return out
    }

    func say(_ ar: String, _ en: String) -> String { english ? en : ar }
    var brandName: String { say(ShellBrand.name, "Orbit") }

    func label(for id: String) -> String {
        if id == ShellScript.accountID { return say("الحساب والإعدادات", "Account & settings") }
        if id == ShellScript.searchID { return say("بحث سريع", "Quick search") }
        return destinations.first { $0.id == id }?.label ?? brandName
    }

    /// The sidebar's «شاشة القفل» row is chosen: the detail column shows that page over the web view.
    @Published var lockScreenShown = false
    var placement: ShellPlacement = .bare {
        didSet { if placement != oldValue { pushPlacement() } }
    }

    private var pending: [() -> Void] = []

    // MARK: Web → native

    /// The page publishes a destination called «account» (the native «الحساب» screen); the web's own account sheet is the fallback.
    var hasAccountDestination: Bool { destinations.contains { $0.id == "account" } }

    func receive(_ body: Any) {
        guard let dict = body as? [String: Any] else { return }
        if (dict["kind"] as? String) == "orbit-ack" {
            ackAsks((dict["n"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue })
            return
        }
        if (dict["kind"] as? String) == "data" {
            OrbitNative.shared.pull()
            if !asks.isEmpty { deliverAsks() }
            return
        }
        if (dict["kind"] as? String) == "ready" {
            if !pageReady { pageReady = true }
            if duoRail { run(Self.duoRailJS(true)) }
            #if DEBUG
            ShellDebug.readyHook(signedIn: signedIn)
            #endif
            return
        }
        let wasSignedIn = signedIn
        let list: [ShellNavItem] = (dict["dock"] as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["id"] as? String, !id.isEmpty else { return nil }
            return ShellNavItem(id: id, label: (d["label"] as? String) ?? id, badge: (d["badge"] as? Int) ?? 0,
                                symbol: (d["symbol"] as? String) ?? "square.grid.2x2",
                                tab: (d["tab"] as? Bool) ?? false, group: (d["group"] as? String) ?? "")
        }
        applyTheme(dict["themePref"] as? String)
        // The page's language (older pages do not send it: Arabic, as before).
        setEnglish(((dict["lang"] as? String) ?? "ar").lowercased().hasPrefix("en"))
        let search = (dict["search"] as? Bool) ?? false
        if search != canSearch { canSearch = search }
        if list.map(\.id) != destinations.map(\.id) || search != canSearch {
            DispatchQueue.main.async { UIMenuSystem.main.setNeedsRebuild() }
        }
        if list != rawDestinations { rawDestinations = list; relabel() }
        let a = dict["active"] as? String
        // A page that moved on its own comes back into view.
        if a != active { active = a; lockScreenShown = false }
        if !wasSignedIn && signedIn {
            pageReady = true
            installNotificationActions()
            OrbitNative.shared.noteSignedIn()
            let queue = pending
            pending = []
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { queue.forEach { $0() } }
        }
    }

    /// Shows the page's destinations in the page's language, and republishes what the system lists (quick actions, Spotlight).
    func relabel() {
        let localized = rawDestinations.map {
            ShellNavItem(id: $0.id, label: OrbitShellText.label(id: $0.id, fallback: $0.label, english: english), badge: $0.badge,
                         symbol: $0.symbol, tab: $0.tab, group: $0.group)
        }
        if localized != destinations { destinations = localized; publishSystemEntries(localized) }
    }

    func setEnglish(_ en: Bool) {
        guard en != english else { return }
        english = en
        relabel()
        if signedIn { installNotificationActions() }
        UIMenuSystem.main.setNeedsRebuild()
    }

    // MARK: System entry points — Home Screen quick actions and Spotlight
    //
    // Only the destinations the page already published for the signed-in account. Signing out
    // publishes none, which clears both, so nothing of one account is left for the next.
    private static let spotlightDomain = "shell.destinations"
    private func publishSystemEntries(_ list: [ShellNavItem]) {
        let available = list.filter(\.tab) + list.filter { !$0.tab }
        let titles = ["المدار", "البرامج", "إضافة برنامج", "آخر فحص"]
        let first = titles.compactMap { title in available.first { $0.label == title } }
        let ordered = first + available.filter { item in !first.contains { $0.id == item.id } }
        UIApplication.shared.shortcutItems = ordered.prefix(4).map {
            UIApplicationShortcutItem(type: "shell.open", localizedTitle: $0.label, localizedSubtitle: nil,
                                      icon: UIApplicationShortcutIcon(systemImageName: $0.symbol),
                                      userInfo: ["id": $0.id as NSString])
        }
        let items = ordered.map { d -> CSSearchableItem in
            let a = CSSearchableItemAttributeSet(contentType: .content)
            a.title = d.label
            a.contentDescription = brandName
            a.keywords = [d.label, ShellBrand.name, "Orbit"]
            return CSSearchableItem(uniqueIdentifier: "shell:" + d.id, domainIdentifier: Self.spotlightDomain, attributeSet: a)
        }
        let index = CSSearchableIndex.default()
        index.deleteSearchableItems(withDomainIdentifiers: [Self.spotlightDomain]) { _ in
            if !items.isEmpty { index.indexSearchableItems(items, completionHandler: nil) }
        }
    }

    /// A Home Screen quick action: opens its destination once the page is signed in.
    static func handle(shortcut: UIApplicationShortcutItem) -> Bool {
        guard shortcut.type == "shell.open", let id = shortcut.userInfo?["id"] as? String else { return false }
        shared.open(id)
        return true
    }

    /// A Spotlight result (a destination, or one program) or a Handoff from another device.
    static func handle(activity: NSUserActivity) -> Bool {
        if let id = KitHandoff.destination(from: activity, known: Set(OrbitLink.known)) {
            shared.open(id)
            return true
        }
        guard activity.activityType == CSSearchableItemActionType,
              let uid = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return false }
        if uid.hasPrefix("shell:") { shared.open(String(uid.dropFirst(6))); return true }
        if uid.hasPrefix(OrbitSpotlight.programPrefix) {
            shared.openProgram(String(uid.dropFirst(OrbitSpotlight.programPrefix.count)))
            return true
        }
        return false
    }

    /// `orbit://open/<id>` from the Home Screen or Lock Screen widget. Only the destinations the app publishes.
    static func handle(url: URL) -> Bool {
        if OrbitLink.isCheck(url) { shared.checkNow(); return true }
        guard let id = OrbitLink.destination(from: url) else { return false }
        shared.open(id)
        return true
    }

    // MARK: Notification buttons

    /// «افتح المدار» · «برامجك» · «افحص الآن». Every one only opens the app; nothing runs behind the person's back.
    private func installNotificationActions() {
        let en = english
        let buttons = [
            KitNotificationButton(id: "orbit.open.orbit", title: en ? "Open Orbit" : "افتح المدار", symbol: "circle.circle", route: "orbit"),
            KitNotificationButton(id: "orbit.open.roster", title: en ? "Programs" : "برامجك", symbol: "square.stack.3d.up", route: "roster"),
            KitNotificationButton(id: "orbit.check", title: en ? "Check now" : "افحص الآن", symbol: "arrow.clockwise", route: "check"),
        ]
        KitNotificationActions.shared.install(category: OrbitSpotlight.notificationCategory, buttons: buttons) { [weak self] route in
            guard let self else { return }
            if route == "check" { self.checkNow() } else { self.open(route) }
        }
    }

    /// «افحص الآن» (a notification button, Siri, Shortcuts, the Action button): opens the overview, then asks the page to check.
    /// A check only reads; it changes nothing on the server.
    func checkNow() {
        open("orbit")
        whenSignedIn { Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            await OrbitNative.shared.perform(.refresh, silent: true)
        } }
    }

    /// One program, from Siri, Shortcuts or Spotlight: the roster opens its page.
    func openProgram(_ id: String) {
        open("orbit")
        askPage("{program:\(Self.quote(id))}")
    }

    /// «إضافة برنامج»: the page opens its form. Nothing is added until the person fills it in and confirms.
    func openAddProgram() {
        open("orbit")
        askPage("{add:true}")
    }

    /// Web-first: the page itself opens a program or its add form (src/native/orbitAsk.ts). An ask is not fired once
    /// and forgotten: it waits here and is re-delivered into the page's mailbox (on sign-in, on every page ping and on
    /// a short retry) until the page acknowledges its number, so a cold launch, a slow sign-in or a reload loses nothing.
    private var asks: [(n: Int, detail: String)] = []
    private var askSeq = 0
    private var askRetry: Task<Void, Never>?

    private func askPage(_ detail: String) {
        askSeq += 1
        asks.append((askSeq, detail))
        whenSignedIn { self.deliverAsks() }
    }

    private func deliverAsks() {
        guard signedIn, !asks.isEmpty else { return }
        let push = asks.map { "{n:\($0.n),detail:\($0.detail)}" }.joined(separator: ",")
        run("(function(){var q=window.__orbitAsks=window.__orbitAsks||[];[\(push)].forEach(function(a){if(!q.some(function(b){return b.n===a.n}))q.push(a)});window.dispatchEvent(new Event('orbit:ask'))})()")
        // Until the page answers, try again every 700 ms (for at most ~20 s; a ping or sign-in re-arms it).
        if askRetry == nil {
            askRetry = Task { @MainActor [weak self] in
                for _ in 0..<30 {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    guard let self, !Task.isCancelled, !self.asks.isEmpty else { break }
                    self.deliverAsks()
                }
                self?.askRetry = nil
            }
        }
    }

    /// The page's acknowledgement: those asks were handled (or unreadable) and are dropped.
    private func ackAsks(_ numbers: [Int]) {
        asks.removeAll { numbers.contains($0.n) }
        if asks.isEmpty { askRetry?.cancel(); askRetry = nil }
    }

    /// The page's theme choice (account menu): «فاتح» is the default, «تلقائي» follows the
    /// device. The native bars follow it so they never disagree with the page. Under
    /// «تلقائي» the window stays unspecified, so the page's prefers-color-scheme keeps tracking.
    private var appliedThemePref = ""
    private func applyTheme(_ pref: String?) {
        let p = pref ?? "auto"
        let style: UIUserInterfaceStyle = p == "dark" ? .dark : p == "auto" ? .unspecified : .light
        let windows = bridge.viewIfLoaded?.window?.windowScene?.windows ?? []
        guard p != appliedThemePref || windows.contains(where: { $0.overrideUserInterfaceStyle != style }) else { return }
        appliedThemePref = p
        for w in windows { w.overrideUserInterfaceStyle = style }
    }

    // MARK: Native → web

    func openDestination(_ id: String) {
        if id == ShellScript.accountID { run("window.__nativeShell && window.__nativeShell.account()") }
        else if id == ShellScript.searchID { openSearch() }
        else { run("window.__nativeShell && window.__nativeShell.dock(\(Self.quote(id)))") }
        DuoTabLoading.shared.track(bridge.webView)
    }
    func openSearch() {
        lockScreenShown = false
        run("window.__nativeShell && window.__nativeShell.search()")
        DuoTabLoading.shared.track(bridge.webView)
    }

    /// A destination asked for from outside the page (menu bar, ⌘ shortcut). Selected as a tap would be.
    func open(_ id: String) { whenSignedIn { self.request = ShellRequest(id: id) } }

    func whenSignedIn(_ action: @escaping () -> Void) {
        if signedIn { action() } else { pending.append(action) }
    }

    func pushPlacement() {
        ShellScript.placement = placement
        run("window.__nativeShell && window.__nativeShell.place(\(Self.quote(placement.rawValue)))")
    }

    /// Whether the Duo-closed rail's bar is over the current web tab (set by the web slot).
    private(set) var duoRail = false
    func setDuoRail(_ on: Bool) {
        guard on != duoRail else { return }
        duoRail = on
        run(Self.duoRailJS(on))
    }
    static func duoRailJS(_ on: Bool) -> String {
        on ? "document.documentElement.setAttribute('data-duo-rail','1')" : "document.documentElement.removeAttribute('data-duo-rail')"
    }

    private func run(_ js: String) {
        bridge.webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private static func quote(_ s: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [s])) ?? Data("[\"\"]".utf8)
        let arr = String(decoding: data, as: UTF8.self)
        return String(arr.dropFirst().dropLast())
    }
}

// MARK: - The page script (read the web's own dock; press its own controls)

enum ShellScript {
    static let handlerName = "nativeShell"
    static let moreID = "__more"
    static let accountID = "__account"
    /// The native «شاشة القفل» page: not a page of the site, so the web view is never asked for it.
    static let lockID = "__lock"
    static let searchID = "__search"
    /// Read at document start so a reload keeps the right chrome hidden.
    static var placement: ShellPlacement = .bare
    private static var handler: Handler?

    static func install(on webView: WKWebView) {
        let controller = webView.configuration.userContentController
        controller.removeScriptMessageHandler(forName: handlerName)
        let h = Handler()
        handler = h
        controller.add(h, name: handlerName)
        let js = source.replacingOccurrences(of: "__PLACEMENT__", with: placement.rawValue)
        controller.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // The first document may already be loading: run once now as well (idempotent).
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    private final class Handler: NSObject, WKScriptMessageHandler {
        func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame else { return }
            let body = message.body
            Task { @MainActor in ShellModel.shared.receive(body) }
        }
    }

    // CSS: only hides the web dock the native chrome now provides, and only while
    // the page is inside the native shell (html[data-native-shell]).
    private static let source = #"""
    (function () {
      if (window.__nativeShell) return;
      var MH = window.webkit && window.webkit.messageHandlers;
      if (!MH || !MH.nativeShell) return;
      var root = document.documentElement;
      // The web app publishes its own destinations (src/native/nativeNav.ts):
      //   window.__nativeNav = { items:[{id,label,badge,symbol,tab,group}], active, themePref, search }
      //   window.__nativeNavActions = { open(id), account(), search() }
      // and fires 'native-nav' whenever they change. Signed out (or a role that gets no
      // native chrome) = no items: the page is shown bare.
      var STYLE = [];
      function ensureStyle() {
        if (document.getElementById('native-shell-style')) return;
        var s = document.createElement('style');
        s.id = 'native-shell-style';
        s.textContent = STYLE.map(function (sel) { return 'html[data-native-shell] ' + sel + '{display:none!important}'; }).join('\n');
        (document.head || root).appendChild(s);
      }
      function place(p) {
        if (p) root.setAttribute('data-native-shell', p); else root.removeAttribute('data-native-shell');
        try { window.dispatchEvent(new CustomEvent('native-shell-place', { detail: p || '' })); } catch (e) {}
        schedule();
      }
      function read() {
        var n = window.__nativeNav || {};
        var items = Array.isArray(n.items) ? n.items : [];
        return { dock: items.map(function (i) { return { id: String(i.id), label: String(i.label || i.id), badge: Number(i.badge) || 0,
                   symbol: String(i.symbol || 'square.grid.2x2'), tab: !!i.tab, group: String(i.group || '') }; }),
                 active: items.length ? (n.active || null) : null,
                 themePref: n.themePref || null, search: !!n.search, lang: n.lang || null };
      }
      var last = '', timer = 0;
      function send() {
        timer = 0;
        var json = JSON.stringify(read());
        if (json === last) return;
        last = json;
        post(JSON.parse(json));
      }
      function schedule() { if (!timer) timer = setTimeout(send, 80); }
      // The page's snapshot for the native screens (src/native/nativeData.ts): only a ping is posted; the shell reads
      // window.__nativeData itself, so a large reading never rides the message.
      var dataTimer = 0;
      function dataPing() {
        if (dataTimer) return;
        dataTimer = setTimeout(function () { dataTimer = 0; post({ kind: 'data' }); }, 150);
      }
      function post(msg) { try { MH.nativeShell.postMessage(msg); } catch (e) {} }
      function watchReady() {
        var tries = 0;
        (function look() {
          var r = document.getElementById('root') || document.body;
          if (r && r.firstElementChild && r.textContent.trim().length > 0) {
            requestAnimationFrame(function () { requestAnimationFrame(function () { post({ kind: 'ready' }); }); });
            return;
          }
          if (++tries < 300) setTimeout(look, 100); else post({ kind: 'ready' });
        })();
      }
      function act(name, arg) { var a = window.__nativeNavActions; if (a && typeof a[name] === 'function') { a[name](arg); schedule(); } }
      window.__nativeShell = {
        place: place,
        dock: function (id) { act('open', id); },
        search: function () { act('search'); },
        account: function () { act('account'); },
        refresh: function () { last = ''; schedule(); }
      };
      function start() {
        ensureStyle();
        // This shell offers «افحص الآن» and «إضافة برنامج» natively beside the page in the split view (sidebar toolbar or
        // title bar): on iPhone Duo the page may then drop its own top bar (src/app.css, duo rules v1).
        root.setAttribute('data-duo-tools', '1');
        place('__PLACEMENT__');
        window.addEventListener('native-nav', schedule);
        window.addEventListener('native-data', dataPing);
        if (window.__nativeData) dataPing();
        window.addEventListener('storage', schedule);
        schedule();
        watchReady();
      }
      if (document.body) start(); else document.addEventListener('DOMContentLoaded', start);
    })();
    """#
}

// MARK: - The slot that hosts the single web view

/// A container that takes the shared web view when it appears on screen.
final class WebSlotController: UIViewController {
    var placement: ShellPlacement = .bare
    /// iPhone tabs: the page ends above the glass tab bar, so no web control sits under it.
    var stopsAtBottomBar = false
    private var bottom: NSLayoutConstraint?
    private var top: NSLayoutConstraint?

    /// iPhone Duo closed, a web tab with the rail's bar showing: the page starts below the bar, never under it (the bar
    /// takes taps across its frame), and <html data-duo-rail="1"> tells the page to drop its own top reserve. Bar hidden:
    /// nothing changes (constant 0, no attribute).
    private func pinUnderRail() {
        let web = ShellModel.shared.bridge
        guard web.parent === self, let top else { return }
        var barFrame: CGRect?
        if placement == .tabs, let nav = navigationController, !nav.isNavigationBarHidden,
           !nav.navigationBar.isHidden, nav.navigationBar.window != nil {
            barFrame = nav.navigationBar.convert(nav.navigationBar.bounds, to: view)
        }
        let under = KitTabsSide.inset(underBar: barFrame, safeTop: view.safeAreaInsets.top)
        if top.constant != under { top.constant = under }
        if ShellModel.shared.customRail {
            // Duo open, own rail: the page runs under the top safe area (the rail column sits beside it); only the
            // top-level web tab does. A page pushed in «المزيد» keeps its navigation bar and starts below it.
            let tab = placement == .tabs
            let up = tab ? -view.safeAreaInsets.top : 0
            if top.constant != up { top.constant = up }
            ShellModel.shared.setDuoRail(tab)
            return
        }
        ShellModel.shared.setDuoRail(barFrame.map { $0.height > 0 } ?? false)
    }
    private var bottomIsOverBar = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(named: "ShellBackground") ?? .systemBackground
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        adopt()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        adopt()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Safety net: a slot that is on screen while the web view is nowhere takes it.
        let web = ShellModel.shared.bridge
        if view.window != nil, web.viewIfLoaded?.window == nil { adopt() }
        pinBottom()
        noteTabsSide()
        pinUnderRail()
        // A fold or a sidebar can change the page's width without a window transition reaching
        // this slot (half-open iPhone Duo kept a squeezed home page). Any real size change of
        // the web view tells the page to lay out again.
        if web.parent === self {
            let size = web.view.bounds.size
            if size.width > 0, size != lastWebSize {
                lastWebSize = size
                relayoutPage()
            }
        }
    }
    private var lastWebSize: CGSize = .zero

    /// The page stops above the tab bar only while that bar runs along the bottom. When the
    /// system sets the tabs down the side (iPhone Duo closed), the page reaches the bottom edge.
    /// Where the tabs are right now: along the bottom (iPhone) or down the side (iPhone Duo closed).
    private func noteTabsSide() {
        guard stopsAtBottomBar, view.window != nil, !ShellModel.shared.customRail, let bar = tabBarController?.tabBar else { return }
        let frame = bar.convert(bar.bounds, to: view)
        let side = KitTabsSide.onSide(visible: !bar.isHidden, inWindow: bar.window != nil, frame: frame)
        if ShellModel.shared.tabsOnSide != side { DispatchQueue.main.async { ShellModel.shared.tabsOnSide = side } }
    }

    private var bottomOverBar: Bool {
        guard stopsAtBottomBar, let bar = tabBarController?.tabBar, !bar.isHidden, bar.window != nil else { return false }
        let frame = bar.convert(bar.bounds, to: view)
        return frame.width > frame.height && frame.minY > view.bounds.midY
    }

    private func pinBottom() {
        let web = ShellModel.shared.bridge
        guard web.parent === self, let current = bottom else { return }
        let overBar = bottomOverBar
        if overBar == bottomIsOverBar { return }
        current.isActive = false
        let b = web.view.bottomAnchor.constraint(equalTo: overBar ? view.safeAreaLayoutGuide.bottomAnchor : view.bottomAnchor)
        b.isActive = true
        bottom = b
        bottomIsOverBar = overBar
    }

    func adopt() {
        let model = ShellModel.shared
        let web = model.bridge
        model.placement = placement
        #if DEBUG
        NSLog("[NativeShell] adopt placement=%@ already=%d", placement.rawValue, web.parent === self ? 1 : 0)
        #endif
        guard web.parent !== self else { return }
        if web.parent != nil {
            web.willMove(toParent: nil)
            web.view.removeFromSuperview()
            web.removeFromParent()
        }
        addChild(web)
        web.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web.view)
        let bottomAnchor = stopsAtBottomBar ? view.safeAreaLayoutGuide.bottomAnchor : view.bottomAnchor
        let b = web.view.bottomAnchor.constraint(equalTo: bottomAnchor)
        bottom = b
        bottomIsOverBar = stopsAtBottomBar
        let t = web.view.topAnchor.constraint(equalTo: placement == .bare ? view.topAnchor : view.safeAreaLayoutGuide.topAnchor)
        top = t
        NSLayoutConstraint.activate([
            // Inside the shell the page starts under the status bar, never behind it: the web
            // header has no safe-area padding of its own. Signed out, the page is shown as before.
            t,
            web.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            b
        ])
        web.didMove(toParent: self)
        relayoutPage()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in self?.relayoutPage() }
    }

    /// A page that measured itself while the web view was elsewhere (another slot, another
    /// screen of a foldable) can keep that layout: tell it, the way a window resize would.
    private func relayoutPage() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, ShellModel.shared.bridge.parent === self else { return }
            guard let webView = ShellModel.shared.bridge.webView else { return }
            webView.setNeedsLayout()
            webView.layoutIfNeeded()
            webView.evaluateJavaScript("window.dispatchEvent(new Event('resize'))", completionHandler: nil)
        }
    }
}

struct WebSlot: UIViewControllerRepresentable {
    var placement: ShellPlacement
    var stopsAtBottomBar = false

    func makeUIViewController(context: Context) -> WebSlotController {
        let c = WebSlotController()
        c.placement = placement
        c.stopsAtBottomBar = stopsAtBottomBar
        return c
    }

    func updateUIViewController(_ c: WebSlotController, context: Context) {
        if c.placement != placement || c.stopsAtBottomBar != stopsAtBottomBar {
            c.placement = placement
            c.stopsAtBottomBar = stopsAtBottomBar
            if c.view.window != nil {
                // Re-pin with the new placement.
                let web = ShellModel.shared.bridge
                if web.parent === c {
                    web.willMove(toParent: nil); web.view.removeFromSuperview(); web.removeFromParent()
                }
                c.adopt()
            }
        }
    }
}


// MARK: - Icons for the web's destinations (visual only; unknown ones get a neutral glyph)

@MainActor
enum ShellSymbols {
    static func symbol(for id: String) -> String {
        switch id {
        case ShellScript.searchID: return "magnifyingglass"
        case ShellScript.moreID: return "ellipsis.circle"
        case ShellScript.accountID: return "person.crop.circle"
        default: return ShellModel.shared.destinations.first { $0.id == id }?.symbol ?? "square.grid.2x2"
        }
    }
}

// MARK: - SwiftUI root

struct ShellRoot: View {
    @ObservedObject var model: ShellModel
    @ObservedObject private var native = OrbitNative.shared
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var curtain = true

    var body: some View {
        ZStack {
            Group {
                if !model.signedIn {
                    WebSlot(placement: .bare).ignoresSafeArea()
                } else if sizeClass == .regular && UIDevice.current.userInterfaceIdiom != .phone {
                    SplitShell(model: model)
                } else {
                    // iPhone Duo open (regular width on a phone) gets the same rail as Duo closed, drawn by the app (rules v1.1).
                    TabsShell(model: model, railMode: sizeClass == .regular)
                }
            }
            .duoTabLoading()
            if curtain {
                LaunchCurtain()
                    .transition(.asymmetric(insertion: .identity,
                                            removal: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.08))))
                    .zIndex(1)
            }
        }
        .onReceive(model.$pageReady) { ready in if ready { lift(after: 0.35) } }
        .onAppear { lift(after: 15) }   // never hold the page hostage
        .tint(Color("ShellAccent"))
        .orbitOverlays()
        // Handoff: the screen the signed-in person is on, to their other devices (only the destination id travels).
        .kitHandoff(destination: handoffDestination, title: model.label(for: model.active ?? "orbit"), webURL: OrbitConfig.baseURL)
        .environment(\.layoutDirection, native.english ? .leftToRight : .rightToLeft)
        .environment(\.locale, OrbitLocale.locale(english: native.english))
        .duoTypeCap()
    }

    private var handoffDestination: String? {
        guard model.signedIn, let a = model.active, OrbitLink.known.contains(a) else { return nil }
        return a
    }

    private func lift(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard curtain else { return }
            if reduceMotion { withAnimation(.easeOut(duration: 0.2)) { curtain = false } }   // Reduce Motion: a plain fade, no scale or spring
            else { withAnimation(.spring(response: 0.6, dampingFraction: 0.9)) { curtain = false } }
        }
    }
}

/// Holds the OS launch frame until the page has drawn, then lifts away (no second splash).
struct LaunchCurtain: View {
    // The same flat frame the OS already shows from LaunchScreen.storyboard, so the only
    // splash the person sees is the web one. No re-drawn letter, no second logo.
    var body: some View {
        // The picture is drawn INSIDE a layout-neutral frame. A bare `scaledToFill` image reports
        // its filled size (the splash is square, so a screen-high width), which made the ZStack of
        // ShellRoot wider than the window while the curtain was up: the page was laid out and
        // clipped at that wider width, then jumped into place when the curtain lifted.
        Color.clear
            .overlay { Image("Splash").resizable().scaledToFill() }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

private func selectionHaptic() {
    UISelectionFeedbackGenerator().selectionChanged()
}

/// Web-first tab roots (owner, Dec 9 2026): the page fills the tab. On iPhone Duo closed (tabs down the side) the rail's
/// top capsule stays, exactly where a native screen's toolbar used to put it; everywhere else the bar stays hidden, so
/// nothing native sits over the page and there is no second header. The same rule as الجدول (schedule-kw).
struct WebTabRail<Buttons: View>: ViewModifier {
    let active: Bool
    /// Whether at least one button is drawn right now: an empty capsule would leave a blank band over the page.
    let drawn: (ShellModel) -> Bool
    let buttons: () -> Buttons
    @ObservedObject private var shell = ShellModel.shared
    init(active: Bool = true, drawn: @escaping (ShellModel) -> Bool = { _ in true }, @ViewBuilder buttons: @escaping () -> Buttons) {
        self.active = active; self.drawn = drawn; self.buttons = buttons
    }

    private var shows: Bool { shell.tabsOnSide && drawn(shell) }

    func body(content: Content) -> some View {
        // Duo open: the app's own rail carries these buttons, so no navigation bar and no second copy here.
        if active && !shell.customRail {
            NavigationStack {
                content
                    .toolbar {
                        if shows { ToolbarItemGroup(placement: .primaryAction) { buttons() } }
                    }
                    .toolbar(shows ? .visible : .hidden, for: .navigationBar)
                    .toolbarBackground(.hidden, for: .navigationBar)
            }
        } else {
            content
        }
    }
}

/// iPhone (and Duo closed): the system tab bar.
struct TabsShell: View {
    @ObservedObject var model: ShellModel
    /// iPhone Duo open: the same rail as closed, drawn by the app (rules v1.1).
    var railMode = false
    @State private var selection = ""
    @State private var morePath: [String] = []

    private var hasMore: Bool { !model.moreItems.isEmpty || model.canSearch || !model.hasAccountDestination }

    var body: some View {
        Group { if railMode { railBody } else { tabView } }
        .onDisappear { if railMode { model.customRail = false; model.setDuoRail(false) } }
        .onChange(of: railMode) { on in model.customRail = on; model.setDuoRail(on) }
        .onAppear {
            model.customRail = railMode
            if railMode { model.setDuoRail(true) }
            if selection.isEmpty { selection = model.tabs.first?.id ?? "" }; follow(model.active)
        }
        .onReceive(model.$active) { follow($0) }
        .onReceive(model.$request) { r in
            guard let r else { return }
            if model.tabs.contains(where: { $0.id == r.id }) {
                if selection == r.id { model.openDestination(r.id) } else { choose(r.id) }
            } else {
                selection = ShellScript.moreID
                morePath = [r.id]
            }
        }
    }

    private var railTabs: [DuoRailTab] {
        var list = model.tabs.map { DuoRailTab(id: $0.id, symbol: ShellSymbols.symbol(for: $0.id), label: $0.label, badge: $0.badge) }
        if hasMore {
            list.append(DuoRailTab(id: ShellScript.moreID, symbol: ShellSymbols.symbol(for: ShellScript.moreID),
                                   label: model.say("المزيد", "More"), badge: model.moreItems.reduce(0) { $0 + $1.badge }))
        }
        return list
    }

    private var railBody: some View {
        DuoRailShell(tabs: railTabs, selection: selection, select: { choose($0) }) {
            // One page on screen: the app has a single web view that moves into the slot being shown.
            if selection == ShellScript.moreID {
                MoreView(model: model, path: $morePath)
            } else {
                OrbitContent(model: model, id: selection, placement: .tabs, stopsAtBottomBar: false).id(selection)
            }
        } commands: {
            OrbitWebRailButtons(inRail: true)
        }
    }

    private var tabView: some View {
        TabView(selection: Binding(get: { selection }, set: choose)) {
            ForEach(model.tabs) { item in
                OrbitContent(model: model, id: item.id, placement: .tabs, stopsAtBottomBar: true)
                    .tabItem { Label(item.label, systemImage: ShellSymbols.symbol(for: item.id)) }
                    .tag(item.id)
                    .badge(item.badge)
            }
            // «المزيد» only when there is something in it: the native account screen replaces the web account row.
            if hasMore {
                MoreView(model: model, path: $morePath)
                    .tabItem { Label(model.say("المزيد", "More"), systemImage: ShellSymbols.symbol(for: ShellScript.moreID)) }
                    .tag(ShellScript.moreID)
                    .badge(model.moreItems.reduce(0) { $0 + $1.badge })
            }
        }
    }

    private func choose(_ new: String) {
        if new == selection {
            if new == ShellScript.moreID { morePath = [] }   // re-tap: back to the list
            return
        }
        selection = new
        selectionHaptic()
        if new == ShellScript.moreID { morePath = [] } else { model.openDestination(new) }
    }

    /// The page moved on its own (a card, a link): the tab follows, without navigating again.
    private func follow(_ active: String?) {
        guard let active, selection != ShellScript.moreID, active != selection,
              model.tabs.contains(where: { $0.id == active }) else { return }
        selection = active
    }
}

/// «المزيد»: the rest of the teacher's destinations, search, and the account.
struct MoreView: View {
    @ObservedObject var model: ShellModel
    @Binding var path: [String]

    var body: some View {
        NavigationStack(path: $path) {
            List {
                // The one-time hint is the list's first row, inline: never over the page, the tab bar or the home tab.
                AppQuickAccessTipRow()
                ForEach(model.grouped(model.moreItems), id: \.title) { g in
                    Section(g.title) {
                        ForEach(g.items) { item in
                            NavigationLink(value: item.id) { ShellRow(item: item) }
                        }
                    }
                }
                if model.canSearch {
                    Section {
                        NavigationLink(value: ShellScript.searchID) {
                            ShellRow(item: ShellNavItem(id: ShellScript.searchID, label: model.say("بحث سريع", "Quick search"), badge: 0))
                        }
                    }
                }
                if !model.hasAccountDestination {
                Section {
                    NavigationLink(value: ShellScript.accountID) {
                        ShellRow(item: ShellNavItem(id: ShellScript.accountID, label: model.say("الحساب والإعدادات", "Account & settings"), badge: 0), neutral: true)
                    }
                } footer: {
                    Text(model.say("البصمة والخروج — كما في شريط أوربت العلوي.", "Passkeys and sign-out, as in Orbit's top bar."))
                }
                }
            }
            .navigationTitle(model.say("المزيد", "More"))
            .navigationDestination(for: String.self) { id in
                OrbitContent(model: model, id: id, placement: .stack, stopsAtBottomBar: true, embedded: true)
                    .navigationTitle(model.label(for: id))
                    .navigationBarTitleDisplayMode(.inline)
                    .onAppear {
                        selectionHaptic()
                        AppQuickAccessHint.markUsed()
                        // The account sheet and search open over the page the teacher was on.
                        model.openDestination(id)
                    }
                    // A new screen asked for while another is pushed is a new view, so it opens too.
                    .id(id)
            }
        }
    }
}

struct ShellRow: View {
    let item: ShellNavItem
    var neutral = false
    var body: some View {
        HStack(spacing: 12) {
            IconTile(symbol: ShellSymbols.symbol(for: item.id), neutral: neutral)
            Text(item.label)
            Spacer(minLength: 8)
            if item.badge > 0 {
                Text(item.badge > 99 ? "99+" : "\(item.badge)")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundStyle(.white)
                    .accessibilityLabel("\(item.badge) جديدة")
            }
        }
    }
}

/// iPad, Mac and Duo open: a sidebar with every destination.
struct SplitShell: View {
    @ObservedObject var model: ShellModel
    @ObservedObject private var native = OrbitNative.shared
    @State private var visibility: NavigationSplitViewVisibility = .all
    @State private var hingeSidebarWidth: CGFloat?
    @State private var size: CGSize = .zero

    /// Too narrow for the sidebar and the page side by side (an iPad in portrait, a narrow
    /// Stage Manager window): the sidebar slides over the page, so it gives the page back once
    /// a destination is chosen. A half-open hinge always keeps both columns. 900: an 11" iPad in
    /// portrait (834) slides the sidebar over. iPhone Duo opened flat in landscape also gives the
    /// page the whole screen: the page is its own two pages around the fold (list and detail).
    private var overlaysPage: Bool { Self.overlays(size: size, hinge: hingeSidebarWidth) }
    private static func overlays(size: CGSize, hinge: CGFloat?) -> Bool {
        size.width > 0 && hinge == nil && (size.width < 900 || isDuoWide(size))
    }
    /// A phone with a regular width that is also tall enough is the Duo's inner screen on its side.
    private static func isDuoWide(_ size: CGSize) -> Bool {
        UIDevice.current.userInterfaceIdiom == .phone && size.width > size.height && size.height >= 480
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(selection: Binding(get: { model.lockScreenShown ? ShellScript.lockID : model.active }, set: choose)) {
                ForEach(model.grouped(model.destinations), id: \.title) { g in
                    Section(g.title) {
                        ForEach(g.items) { item in ShellRow(item: item).tag(Optional(item.id)) }
                    }
                }
                if native.freshData?.demo != true {
                    Section {
                        OrbitLockScreenRow(english: model.english).tag(Optional(ShellScript.lockID))
                    }
                }
                if !model.hasAccountDestination {
                    Section {
                        ShellRow(item: ShellNavItem(id: ShellScript.accountID, label: model.say("الحساب والإعدادات", "Account & settings"), badge: 0), neutral: true)
                            .tag(Optional(ShellScript.accountID))
                    }
                }
            }
            .navigationTitle(model.brandName)
            .toolbar {
                // The page drops its own top bar on iPhone Duo: its two everyday actions (and search, when offered) live here.
                ToolbarItemGroup(placement: .primaryAction) { OrbitWebRailButtons() }
            }
            .navigationSplitViewColumnWidth(min: 240, ideal: hingeSidebarWidth ?? 280, max: max(340, hingeSidebarWidth ?? 0))
        } detail: {
            // Top and bottom only: the sidebar reports itself as a side safe area, so the page
            // stops at it rather than run underneath. Duo flat with the sidebar away: the page takes the
            // whole screen and keeps clear of the clock column itself, so its spine lands on the fold.
            OrbitContent(model: model, id: model.active ?? "", placement: .split,
                         ignoredEdges: Self.isDuoWide(size) && visibility == .detailOnly ? .all : .vertical)
                .environment(\.oInSplit, true)
                .accessibilityHidden(model.lockScreenShown)
                // Only over the web page: a native screen has its own navigation bar, with the system's sidebar button.
                .duoMenuBar(shown: visibility == .detailOnly && !native.showsNative(for: model.active),
                            title: model.label(for: model.active ?? "orbit"),
                            open: { selectionHaptic(); withAnimation(.easeInOut(duration: 0.25)) { visibility = .all } },
                            trailing: { OrbitWebRailButtons() })
                // Over the page, not instead of it: the one web view stays where it is underneath.
                .overlay {
                    if model.lockScreenShown {
                        NavigationStack {
                            OrbitCardsScreen()
                                .environment(\.oEnglish, model.english)
                                .toolbar {
                                    ToolbarItem(placement: .navigationBarLeading) {
                                        if visibility == .detailOnly {
                                            Button { withAnimation(.easeInOut(duration: 0.25)) { visibility = .all } } label: { Image(systemName: "sidebar.leading") }
                                                .accessibilityLabel(model.say("القائمة", "Menu"))
                                        }
                                    }
                                }
                        }
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .background(HingeReader(sidebarWidth: $hingeSidebarWidth))
        .background(GeometryReader { g in
            Color.clear
                .onAppear {
                    size = g.size
                    if overlaysPage { visibility = .detailOnly }
                    // A split view ignores a visibility set before its first layout: say it again once laid out.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        if overlaysPage { visibility = .detailOnly }
                    }
                }
                .onChange(of: g.size) { new in
                    // Only a real width change moves the sidebar (a keyboard changes the height alone).
                    let widthChanged = new.width != size.width
                    size = new
                    if widthChanged { visibility = Self.overlays(size: new, hinge: hingeSidebarWidth) ? .detailOnly : .all }
                }
                .onChange(of: hingeSidebarWidth) { h in
                    visibility = Self.overlays(size: g.size, hinge: h) ? .detailOnly : .all
                }
        })
        .onReceive(model.$request) { r in
            guard let r else { return }
            choose(r.id)
        }
    }

    private func choose(_ id: String?) {
        guard let id else { return }
        let wasOnLockPage = model.lockScreenShown
        model.lockScreenShown = id == ShellScript.lockID
        if id == ShellScript.lockID {
            selectionHaptic()
            if overlaysPage { withAnimation(.easeInOut(duration: 0.25)) { visibility = .detailOnly } }
            return
        }
        if id != ShellScript.accountID && id == model.active {
            // Back from «شاشة القفل» to the page that was under it.
            if wasOnLockPage { selectionHaptic(); if overlaysPage { visibility = .detailOnly } }
            return
        }
        selectionHaptic()
        model.openDestination(id)
        if overlaysPage { withAnimation(.easeInOut(duration: 0.25)) { visibility = .detailOnly } }
    }
}

/// iPhone Duo open: when the screen reports a vertical division (the hinge), the
/// sidebar ends exactly at it, so the hinge falls between the two columns and
/// never across a control. Verified against the iOS 27.2 SDK: UIView.reservedRegions(kind: .division).
struct HingeReader: UIViewRepresentable {
    @Binding var sidebarWidth: CGFloat?

    func makeUIView(context: Context) -> Probe { Probe { sidebarWidth = $0 } }
    func updateUIView(_ uiView: Probe, context: Context) {}

    final class Probe: UIView {
        let report: (CGFloat?) -> Void
        private var lastValue: CGFloat?? = .none
        /// The hinge splits the columns only while half open (book posture); flat, the page owns the screen.
        private var partiallyOpen = false
        init(report: @escaping (CGFloat?) -> Void) {
            self.report = report
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            if #available(iOS 27.1, *) {
                addInteraction(UIHingeInteraction { [weak self] _, update in
                    self?.partiallyOpen = update.hinge?.status == .partiallyOpen
                    self?.setNeedsLayout()
                })
            }
        }
        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            var width: CGFloat?
            if #available(iOS 27.1, *), partiallyOpen {
                let bounds: CGRect = self.bounds
                var best: CGRect?
                for region in reservedRegions(kind: .division) where region.isActive {
                    let r: CGRect = region.frame.intersection(bounds)
                    guard r.height > r.width, r.width > 0 else { continue }
                    if best == nil || r.height > best!.height { best = r }
                }
                if let d = best {
                    // RTL: the sidebar sits on the right of the hinge.
                    let rtl: Bool = effectiveUserInterfaceLayoutDirection == .rightToLeft
                    let w: CGFloat = rtl ? bounds.maxX - d.maxX : d.minX
                    if w >= 200 { width = w }
                }
            }
            if case .some(let previous) = lastValue, previous == width { return }
            lastValue = .some(width)
            DispatchQueue.main.async { [report] in report(width) }
        }
    }
}


/// One quiet tile per destination: the brand colour for every screen, neutral grey for the account row.
struct IconTile: View {
    let symbol: String
    var neutral = false
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 29
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(
                RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
                    .fill((neutral ? Color.gray : ShellBrand.primary).gradient)
            )
            .accessibilityHidden(true)
    }
}

/// Root view controller for the scene.
final class ShellHostingController: UIHostingController<ShellRoot> {
    init() {
        super.init(rootView: ShellRoot(model: ShellModel.shared))
        // The page handles the keyboard itself, as it did before the shell.
        if #available(iOS 16.4, *) { safeAreaRegions = .container }
    }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    private var english: AnyCancellable?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.semanticContentAttribute = .forceRightToLeft
        // English pages (and only those) lay the native chrome out left to right.
        english = OrbitNative.shared.$english.sink { [weak self] en in
            self?.view.semanticContentAttribute = en ? .forceLeftToRight : .forceRightToLeft
            ShellModel.shared.setEnglish(en)
        }
        view.backgroundColor = UIColor(named: "ShellBackground") ?? .systemBackground
    }
}

// MARK: - Menu bar (Mac) and keyboard shortcuts (iPad, Mac)

/// «انتقال» in the Mac menu bar, also listed when ⌘ is held on an iPad keyboard: ⌘1…⌘7 for the
/// teacher's destinations, ⌘K for quick search. Rebuilt whenever the destinations change.
@MainActor
enum ShellMenu {
    static let identifier = UIMenu.Identifier(ShellBrand.menuID)

    static func build(_ builder: UIMenuBuilder) {
        let model = ShellModel.shared
        guard builder.system == .main, model.signedIn else { return }
        let items: [UIMenuElement] = model.destinations.prefix(9).enumerated().map { i, item in
            UIKeyCommand(title: item.label, image: UIImage(systemName: ShellSymbols.symbol(for: item.id)),
                         action: #selector(AppDelegate.shellOpen(_:)), input: "\(i + 1)",
                         modifierFlags: .command, propertyList: item.id)
        }
        var tools: [UIMenuElement] = []
        if model.canSearch {
            tools.append(UIKeyCommand(title: model.say("بحث سريع", "Quick search"), image: UIImage(systemName: "magnifyingglass"),
                                      action: #selector(AppDelegate.shellOpen(_:)), input: "k",
                                      modifierFlags: .command, propertyList: ShellScript.searchID))
        }
        if !model.hasAccountDestination {
            tools.append(UICommand(title: model.say("الحساب والإعدادات", "Account & settings"), image: UIImage(systemName: "person.crop.circle"),
                                   action: #selector(AppDelegate.shellOpen(_:)), propertyList: ShellScript.accountID))
        }
        let menu = UIMenu(title: model.say("انتقال", "Go"), identifier: identifier, children: [
            UIMenu(options: .displayInline, children: items),
            UIMenu(options: .displayInline, children: tools)
        ])
        builder.remove(menu: identifier)
        builder.insertSibling(menu, afterMenu: .view)
    }
}

#if DEBUG
/// Debug-only hooks for simulator review; not compiled into release builds.
@MainActor
enum ShellDebug {
    static func readyHook(signedIn: Bool) {
        _ = signedIn
    }
}
#endif

// MARK: - First-use hint (TipKit)

/// Shown once, ever: `MaxDisplayCount(1)`. Closing it, or opening a section of «المزيد», invalidates it for good.
@available(iOS 17.0, *)
private struct AppQuickAccessTip: Tip {
    var title: Text { Text(KitConfig.say("أقسام إضافية", "More sections")) }
    var message: Text? { Text(KitConfig.say("تابع المشاريع والفحوص والتنبيهات من أقسام التطبيق.", "Follow projects, checks and alerts from the app's sections.")) }
    var image: Image? { Image(systemName: "ellipsis.circle") }
    var options: [TipOption] { [Tips.MaxDisplayCount(1)] }
}

@MainActor
enum AppQuickAccessHint {
    /// The person moved between sections on their own: the hint has nothing left to say.
    static func markUsed() {
        if #available(iOS 17.0, *) { AppQuickAccessTip().invalidate(reason: .actionPerformed) }
    }
}

/// The hint as the first inline row of «المزيد» (iOS 17+). Its close button invalidates it; so does opening any section.
private struct AppQuickAccessTipRow: View {
    var body: some View {
        if #available(iOS 17.0, *) {
            TipView(AppQuickAccessTip())
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                .listRowBackground(Color.clear)
        }
    }
}

// MARK: - The side bar's top capsule (iPhone Duo closed), as in الجدول

/// Search and notifications right after a screen's «⋯» menu, in the same group, the way الجدول lays
/// out its toolbar. On iPhone Duo closed the system sets the tab bar down the trailing side and
/// stacks this group in one glass capsule at the top, above the tabs. A button shows only when the
/// page offers it, and the bell never repeats a tab that is already in the tab bar.
struct ShellRailButtons: View {
    /// Off where the screen already has its own bell (مجال).
    var bell = true
    /// The Duo-open rail's own commands capsule: the only place search and the bell show there.
    var inRail = false
    @ObservedObject private var shell = ShellModel.shared

    private var alerts: ShellNavItem? { Self.alerts(in: shell) }

    static func alerts(in shell: ShellModel) -> ShellNavItem? {
        let keys = ["notification", "alert", "inbox", "bell", "إشعار", "تنبيه"]
        return shell.destinations.first { item in
            !shell.tabs.contains(where: { $0.id == item.id })
                && keys.contains { item.id.lowercased().contains($0) || item.label.contains($0) }
        }
    }

    /// Whether this group draws anything at all for the page as it is now.
    static func draws(in shell: ShellModel, bell: Bool = true) -> Bool {
        shell.canSearch || (bell && alerts(in: shell) != nil)
    }

    var body: some View {
        // Duo open: the rail owns search and the bell, so a screen's own toolbar never repeats them.
        if inRail || !shell.customRail { buttons }
    }

    @ViewBuilder private var buttons: some View {
        if shell.canSearch {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                shell.openSearch()
            } label: { Image(systemName: "magnifyingglass") }
            .accessibilityLabel("بحث")
        }
        if bell, let alerts {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                shell.open(alerts.id)
            } label: { Image(systemName: alerts.badge > 0 ? "bell.badge" : "bell") }
            .accessibilityLabel(alerts.badge > 0 ? "\(alerts.label)، \(alerts.badge) جديدة" : alerts.label)
        }
    }
}
