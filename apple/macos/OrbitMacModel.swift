import AppKit
import SwiftUI
import WebKit

/// A sheet the window can show.
enum OrbitMacSheet: String, Identifiable {
    case add, weekly
    var id: String { rawValue }
}

// MARK: - The page, as the Mac command center sees it

/// One web view holds the page, and the page holds the session: it signs in exactly as it does in a browser and on iOS
/// (the access code or a passkey, a persisted session) and publishes the same read-only reading the iOS screens use.
/// Swift never sees a token or a cookie, never opens the demo, and reads nothing unless the window is on one of the app's own pages.
@MainActor
final class OrbitMacModel: NSObject, ObservableObject {
    static let home = URL(string: "https://orbitq8.web.app")!
    private static let sectionKey = "orbit.mac.section"
    private static let filterKey = "orbit.mac.filter"
    private static let themeKey = "orbit.mac.theme"

    // Where the person is
    @Published var section: OrbitMacSection { didSet { if section != oldValue { UserDefaults.standard.set(section.rawValue, forKey: Self.sectionKey); sectionChanged(from: oldValue) } } }
    @Published var filter: OFilter { didSet { UserDefaults.standard.set(filter.rawValue, forKey: Self.filterKey) } }
    @Published var query = ""
    @Published var searchPresented = false
    @Published var selectedProgram: String?
    @Published var sheet: OrbitMacSheet?
    @Published var confirmingLogout = false
    @Published var toast: OToast?

    // What the page said
    @Published private(set) var reading: OrbitMacReading = .absent
    @Published private(set) var pageLoaded = false
    @Published private(set) var navigationFailed = false
    @Published private(set) var waitedOut = false
    @Published private(set) var pageLoading = true
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var explanations: [String: OExplainState] = [:]
    @Published private(set) var theme: KitThemeMode
    @Published private(set) var now = Date()

    let webView: WKWebView
    private var readSequence = 0
    private var waiting: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var logoTask: Task<Void, Never>?
    private var logoStamp: (ids: Set<String>, at: Date)?
    private var clock: Timer?
    /// The section to come back to once the person has signed in on the website.
    private var returnSection: OrbitMacSection?

    var phase: OrbitMacPhase { .resolve(pageLoaded: pageLoaded, navigationFailed: navigationFailed, reading: reading, waitedOut: waitedOut) }
    var data: OData? { phase.data }
    var english: Bool { data?.english ?? false }
    var attentionCount: Int { OrbitMacRows.attentionCount(data) }

    override init() {
        OrbitConfig.install()
        let defaults = UserDefaults.standard
        section = OrbitMacSection.restore(defaults.string(forKey: Self.sectionKey))
        filter = OFilter(rawValue: defaults.string(forKey: Self.filterKey) ?? "") ?? .all
        theme = KitThemeMode.from(defaults.string(forKey: Self.themeKey))

        let configuration = WKWebViewConfiguration()
        // The session lives where the page keeps it, and stays between launches (debug builds included).
        configuration.websiteDataStore = .default()
        configuration.applicationNameForUserAgent = "OrbitMac"
        // The marker only asks the page to publish its reading for the native screens. It changes nothing about sign-in.
        let bridge = "Object.defineProperty(window,'__orbitMacShell',{value:true});window.addEventListener('native-data',function(){try{window.webkit.messageHandlers.orbitData.postMessage(1)}catch(e){}})"
        configuration.userContentController.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(OrbitMacMessageRelay(self), name: "orbitData")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        // The page's own background behind an overscroll or a slow first paint (public API; no private drawsBackground).
        webView.underPageBackgroundColor = NSColor(KitTheme.background)
        #if DEBUG
        if #available(macOS 13.3, *) { webView.isInspectable = true }
        #endif
        applyTheme()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in Task { @MainActor in self?.now = Date() } }
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
        webView.load(URLRequest(url: Self.home))
    }

    // MARK: Sections

    func select(_ next: OrbitMacSection) { section = next }

    private func sectionChanged(from old: OrbitMacSection) {
        if section != .programs { selectedProgram = nil }
        if section.isNative { Task { await readPage() } }
    }

    /// «تسجيل الدخول»: the page's own sign-in form, in the page. The native side comes back by itself once the page says who is in.
    func beginSignIn() {
        returnSection = section.isNative ? section : .orbit
        section = .website
    }

    /// ⌘F: the search field, over the programs.
    func find() {
        if !section.isNative || section == .account { section = .programs }
        searchPresented = true
    }

    func show(_ row: ORow) {
        section = .programs
        selectedProgram = row.id
    }

    // MARK: The web view

    func goBack() { if webView.canGoBack { webView.goBack() } }
    func goForward() { if webView.canGoForward { webView.goForward() } }
    func reloadPage() {
        navigationFailed = false
        if webView.url == nil { webView.load(URLRequest(url: Self.home)) } else { webView.reload() }
    }

    /// ⌘R: on the website, the page; on a native screen, a new check of every program (the page's own «تحديث»).
    func refresh() {
        guard section.isNative, phase.isSignedIn else { reloadPage(); return }
        Task { await perform(.refresh) }
    }

    func continueActivity(_ activity: NSUserActivity) {
        guard activity.activityType == "com.dralfailakawi.orbit.browsing", let url = activity.webpageURL, OrbitMacHandoff.accepts(url) else { return }
        section = .website
        webView.load(URLRequest(url: url))
    }

    fileprivate func updateHistory() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    // MARK: Page -> native

    private static let absent = "__absent__"

    /// Only ever one of the app's own pages is read: whatever else the window might show has nothing to say here.
    private var onOwnPage: Bool { webView.url.map(OrbitMacNavigation.isOwn) ?? false }

    func readPage() async {
        readSequence += 1
        let sequence = readSequence
        guard onOwnPage else { apply(.absent); return }
        let value: Any?
        do {
            value = try await webView.callAsyncJavaScript(
                "if (typeof window.__nativeData === 'undefined') return '\(Self.absent)'; return window.__nativeData ? JSON.stringify(window.__nativeData) : null;",
                arguments: [:], in: nil, contentWorld: .page)
        } catch { return }   // the page did not answer this once: what is on screen stays, the next announcement reads again
        guard sequence == readSequence, onOwnPage else { return }
        apply(OrbitMacReading.parse(value as? String))
    }

    private func apply(_ next: OrbitMacReading) {
        let before = data?.account
        guard next != reading else { return }
        reading = next
        switch next {
        case .data(let d):
            waiting?.cancel()
            if let before, before != d.account { forgetPerson() }   // another account: nothing of the previous one stays
            KitConfig.english = d.english
            adopt(theme: KitThemeMode.from(d.themePref))
            loadLogosIfNeeded(for: d)
            if let selectedProgram, !d.rows.contains(where: { $0.id == selectedProgram }) { self.selectedProgram = nil }
            if let back = returnSection { returnSection = nil; if section == .website { section = back } }
        case .gate:
            waiting?.cancel()
            forgetPerson()
        case .absent:
            forgetPerson()
        }
    }

    /// Signed out, another account, or a page that left: no logo, no explanation, no open sheet of theirs.
    private func forgetPerson() {
        logoTask?.cancel()
        logoStamp = nil
        OLogoBook.shared.images = [:]
        explanations = [:]
        selectedProgram = nil
        sheet = nil
        confirmingLogout = false
        busy = []
    }

    fileprivate func pageStarted() {
        readSequence += 1
        waiting?.cancel()
        pageLoading = true; pageLoaded = false; navigationFailed = false; waitedOut = false
        apply(.absent)
        updateHistory()
    }

    fileprivate func pageFinished() {
        pageLoading = false; pageLoaded = true; navigationFailed = false
        updateHistory()
        waiting?.cancel()
        waiting = Task { [weak self] in
            // An older page never speaks the native protocol: after a moment, say so instead of waiting for ever.
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, let self, self.reading == .absent else { return }
            await self.readPage()
            if self.reading == .absent { self.waitedOut = true }
        }
        Task { await readPage() }
    }

    fileprivate func pageFailed(_ error: Error) {
        let code = (error as NSError).code
        // A cancelled load (a new one replaced it) and a load that became a download are not failures.
        if (error as NSError).domain == NSURLErrorDomain, code == NSURLErrorCancelled { return }
        if (error as NSError).domain == "WebKitErrorDomain", code == 102 { pageLoading = false; return }
        waiting?.cancel()
        pageLoading = false; pageLoaded = false; navigationFailed = true
        apply(.absent)
        updateHistory()
    }

    // MARK: Appearance (auto + the person's choice; the page and the app move together)

    private func adopt(theme next: KitThemeMode) {
        guard next != theme else { return }
        theme = next
        UserDefaults.standard.set(next.rawValue, forKey: Self.themeKey)
        applyTheme()
    }

    private func applyTheme() {
        let app = NSApplication.shared
        switch theme {
        case .auto: app.appearance = nil
        case .light: app.appearance = NSAppearance(named: .aqua)
        case .dark: app.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func choose(theme next: KitThemeMode) {
        adopt(theme: next)
        // The page keeps the choice (it is the one the iPhone and the browser read too).
        if phase.isSignedIn { Task { await perform(.theme, argument: next.rawValue, silent: true) } }
    }

    // MARK: Native -> page (the closed list of actions the page accepts)

    @discardableResult
    func perform(_ action: OAction, argument: Any? = nil, key: String? = nil, silent: Bool = false) async -> OActionResult {
        guard OAction.allowed.contains(action.rawValue), onOwnPage else { return OActionResult(ok: false, code: "failed") }
        let slot = key ?? action.rawValue
        guard !busy.contains(slot) else { return OActionResult(ok: false, code: "busy") }
        busy.insert(slot)
        defer { busy.remove(slot) }
        let result: OActionResult
        do {
            let raw = try await webView.callAsyncJavaScript(
                "const run = window.__nativeDataActions; if (typeof run !== 'function') return { ok: false, code: 'not-allowed' }; return await run(name, arg);",
                arguments: ["name": action.rawValue, "arg": argument ?? NSNull()], in: nil, contentWorld: .page)
            result = OActionResult.parse(raw)
        } catch {
            result = OActionResult(ok: false, code: "failed")
        }
        if !result.ok, result.code != "busy", !silent {
            show(OToast(message: result.friendly(english: english), tone: .problem))
        }
        if result.ok { try? await Task.sleep(nanoseconds: 350_000_000); await readPage() }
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
    @discardableResult
    func copy(scope: String) async -> Bool {
        let r = await perform(.copy, argument: scope, key: "copy-" + scope, silent: true)
        guard r.ok, let text = r.text, !text.isEmpty else {
            if r.code != "busy" { show(OToast(message: ot("تعذّر النسخ الآن، حاول بعد قليل.", "Could not copy right now, try again shortly."), tone: .problem)) }
            return false
        }
        place(onClipboard: text)
        show(OToast(message: scope == "all" ? ot("نُسخ — الصقه في كلود", "Copied — paste it into Claude") : ot("نُسخ", "Copied"), tone: .done))
        return true
    }

    func place(onClipboard text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func add(name: String, link: String) async -> OActionResult {
        await perform(.add, argument: ["name": name, "link": link], silent: true)
    }

    func remove(_ id: String) async {
        let r = await perform(.remove, argument: id, key: "remove-" + id, silent: true)
        if r.code == "busy" { return }
        show(r.ok ? OToast(message: ot("أُزيل البرنامج.", "The program was removed."), tone: .done)
                  : OToast(message: r.message ?? ot("تعذرت الإزالة الآن، حاول بعد قليل.", "Could not remove it now, try again shortly."), tone: .problem))
    }

    func logout() async {
        confirmingLogout = false
        _ = await perform(.logout)
        await readPage()
    }

    /// «البصمة»: the passkey panel is the page's own dialog, so the page comes forward for it.
    func openPasskeys() {
        section = .website
        Task { await perform(.passkeys) }
    }

    // MARK: Server reads, through the page (its own token or demo header; never Swift's)

    private struct Answer { var status: Int; var text: String }

    private func request(_ method: String, _ path: String, body: [String: Any]? = nil) async -> Answer? {
        guard ORequest.isAllowed(method: method, path: path), onOwnPage else { return nil }
        let json = body.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map { String(decoding: $0, as: UTF8.self) }
        do {
            let any = try await webView.callAsyncJavaScript(
                "const run = window.__nativeRequest; if (typeof run !== 'function') return { status: -4 }; try { const r = await run({ method: method, path: path, body: body, timeoutMs: 20000 }); return { status: r.status, text: r.text }; } catch (e) { return { status: -3 }; }",
                arguments: ["method": method, "path": path, "body": json.map { $0 as Any } ?? NSNull()], in: nil, contentWorld: .page)
            guard let d = any as? [String: Any], let status = (d["status"] as? NSNumber)?.intValue else { return nil }
            return Answer(status: status, text: (d["text"] as? String) ?? "")
        } catch { return nil }
    }

    /// «تقرير الأسبوع»: the server builds it; nil when it could not be read.
    func weeklyReport() async -> String? {
        guard let a = await request("GET", "/api/weekly-report"), a.status == 200,
              let o = try? JSONSerialization.jsonObject(with: Data(a.text.utf8)) as? [String: Any],
              let text = o["text"] as? String, !text.isEmpty else { return nil }
        return text
    }

    /// «اشرح» for one program. A second press while it is loading does nothing.
    func explain(_ id: String) async {
        if case .loading = explanations[id] { return }
        explanations[id] = .loading
        let a = await request("POST", "/api/explain", body: ["id": id])
        guard phase.isSignedIn else { return }
        if let a, a.status == 200, let e = try? JSONDecoder().decode(OExplanation.self, from: Data(a.text.utf8)) {
            explanations[id] = .done(e)
        } else {
            let msg: String
            switch a?.status {
            case nil, .some(-4), .some(-3): msg = ot("تعذّر الوصول إلى الصفحة الآن، حاول بعد قليل.", "Could not reach the page, try again shortly.")
            case .some(401), .some(403): msg = ot("انتهت الجلسة. ادخل مرة أخرى.", "Your session ended. Sign in again.")
            default: msg = ot("تعذر الشرح الآن، حاول بعد قليل.", "Could not explain it right now, try again shortly.")
            }
            explanations[id] = .failed(msg)
        }
    }
    func clearExplanation(_ id: String) { explanations[id] = nil }

    // MARK: Logos (shown exactly as the server sends them; never changed)

    private func loadLogosIfNeeded(for d: OData) {
        let ids = Set(d.rows.map(\.id))
        if ids.isEmpty { return }
        if let s = logoStamp, s.ids == ids, Date().timeIntervalSince(s.at) < 600 { return }
        logoStamp = (ids, Date())
        logoTask?.cancel()
        logoTask = Task { [weak self] in
            guard let self, let a = await self.request("GET", "/api/logos"), a.status == 200,
                  let o = try? JSONSerialization.jsonObject(with: Data(a.text.utf8)) as? [String: Any],
                  let map = o["logos"] as? [String: Any] else { return }
            var out: [String: NSImage] = [:]
            for (id, v) in map {
                guard let src = (v as? [String: Any])?["src"] as? String, let bytes = OAvatar.imageData(fromDataURI: src), let img = NSImage(data: bytes) else { continue }
                out[id] = img
            }
            guard !Task.isCancelled, self.phase.isSignedIn else { return }
            OLogoBook.shared.images = out
        }
    }
}

/// The content controller keeps its handler alive; this keeps it from keeping the model alive too.
private final class OrbitMacMessageRelay: NSObject, WKScriptMessageHandler {
    private weak var model: OrbitMacModel?
    init(_ model: OrbitMacModel) { self.model = model }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "orbitData", message.frameInfo.isMainFrame else { return }
        Task { @MainActor [weak model] in await model?.readPage() }
    }
}

// MARK: - Navigation: the window shows the app's own pages only

extension OrbitMacModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { pageStarted() }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { pageFinished() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { pageFailed(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { pageFailed(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { pageStarted(); reloadPage() }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // `targetFrame == nil` is a request for a new window; the allowlist is for the main frame, not for frames inside the page.
        switch OrbitMacNavigation.decide(url: action.request.url, isMainFrame: action.targetFrame?.isMainFrame, wantsDownload: action.shouldPerformDownload) {
        case .allow: decisionHandler(.allow)
        case .download: decisionHandler(.download)
        case .loadInPlace:
            decisionHandler(.cancel)
            webView.load(action.request)
        case .openExternally:
            decisionHandler(.cancel)
            if let url = action.request.url { NSWorkspace.shared.open(url) }
        case .cancel: decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        let attachment = ((response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? "").lowercased().hasPrefix("attachment")
        guard attachment || !response.canShowMIMEType else { decisionHandler(.allow); return }
        // Something the window cannot show: a file from the app's own pages is saved, anything else is dropped.
        let own = response.response.url.map { OrbitMacNavigation.isOwn($0) || OrbitMacNavigation.isPageMade($0) } ?? false
        decisionHandler(own ? .download : .cancel)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }
}

// MARK: - Downloads: the person chooses where every file goes

extension OrbitMacModel: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = OrbitMacNavigation.safeFileName(suggestedFilename)
        panel.canCreateDirectories = true
        present(panel) { answer in
            guard answer == .OK, let url = panel.url else { completionHandler(nil); return }   // nil cancels the download
            // The panel has already asked about replacing; WebKit refuses to write over a file that is there.
            try? FileManager.default.removeItem(at: url)
            completionHandler(url)
        }
    }

    func downloadDidFinish(_ download: WKDownload) {
        show(OToast(message: ot("حُفظ الملف.", "The file was saved."), tone: .done))
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        show(OToast(message: ot("تعذّر حفظ الملف. أعد المحاولة.", "The file could not be saved. Try again."), tone: .problem))
    }
}

// MARK: - The page's own dialogs, file pickers and new windows

extension OrbitMacModel: WKUIDelegate {
    private var hostWindow: NSWindow? { webView.window ?? NSApp.keyWindow ?? NSApp.mainWindow }

    private func present(_ panel: NSSavePanel, _ done: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = hostWindow { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
    }

    private func present(_ alert: NSAlert, _ done: @escaping (NSApplication.ModalResponse) -> Void) {
        if let window = hostWindow { alert.beginSheetModal(for: window, completionHandler: done) } else { done(alert.runModal()) }
    }

    /// The app's name for its own page; a frame from elsewhere is named, so its words are never taken for the app's.
    private func dialogTitle(for frame: WKFrameInfo) -> String {
        if frame.isMainFrame { return KitConfig.current.appName }
        return frame.securityOrigin.host.isEmpty ? KitConfig.current.appName : frame.securityOrigin.host
    }

    private func alert(_ message: String, frame: WKFrameInfo) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = dialogTitle(for: frame)
        alert.informativeText = String(message.prefix(2000))
        return alert
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let panel = alert(message, frame: frame)
        panel.addButton(withTitle: ot("حسنًا", "OK"))
        present(panel) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let panel = alert(message, frame: frame)
        panel.addButton(withTitle: ot("حسنًا", "OK"))
        panel.addButton(withTitle: ot("إلغاء", "Cancel"))
        present(panel) { completionHandler($0 == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let panel = alert(prompt, frame: frame)
        let field = NSTextField(string: defaultText ?? "")
        field.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        panel.accessoryView = field
        panel.window.initialFirstResponder = field
        panel.addButton(withTitle: ot("حسنًا", "OK"))
        panel.addButton(withTitle: ot("إلغاء", "Cancel"))
        present(panel) { completionHandler($0 == .alertFirstButtonReturn ? field.stringValue : nil) }
    }

    /// `<input type="file">`: the system's own picker; the page gets only what the person chose.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        present(panel) { completionHandler($0 == .OK ? panel.urls : nil) }
    }

    /// `window.open` and `target=_blank`: there is one window. The app's own page loads in it; anything else goes to the browser.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        switch OrbitMacNavigation.decide(url: action.request.url, isMainFrame: nil) {
        case .loadInPlace: webView.load(action.request)
        case .openExternally: if let url = action.request.url { NSWorkspace.shared.open(url) }
        default: break
        }
        return nil
    }

    /// No camera or microphone in this app (it has no entitlement for either): the page is told no, without a prompt.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(.deny)
    }
}
