import AppKit
import SwiftUI
import WebKit

private let home = URL(string: "https://orbitq8.web.app")!

@MainActor
final class OrbitWorkspace: NSObject, ObservableObject, WKNavigationDelegate, WKScriptMessageHandler {
    @Published private(set) var bad = 0
    @Published private(set) var warnings = 0
    @Published private(set) var available = false
    @Published private(set) var loading = true
    @Published private(set) var failed = false
    private(set) var web: WKWebView!
    private var refreshed: Date?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "orbitDesktop")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.allowsBackForwardNavigationGestures = true
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.clear() }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.openHome() }
            })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshSnapshot() }
        }
        openHome()
    }

    private func clear() {
        available = false
        bad = 0
        warnings = 0
        refreshed = nil
    }

    func openHome() {
        clear()
        web.load(URLRequest(url: home, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 45))
    }

    func reload() { clear(); web.reload() }
    func back() { if web.canGoBack { clear(); web.goBack() } }
    func forward() { if web.canGoForward { clear(); web.goForward() } }
    func openBrowser() { NSWorkspace.shared.open(web.url ?? home) }

    private func refreshSnapshot() {
        if let date = refreshed, Date().timeIntervalSince(date) > 90 { clear() }
        guard web.url?.host == home.host else { clear(); return }
        web.evaluateJavaScript("JSON.stringify(window.__nativeData || null)") { [weak self] value, _ in
            Task { @MainActor in
                guard let self, self.web.url?.host == home.host,
                      let json = value as? String, let data = json.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    self?.clear()
                    return
                }
                self.apply(object)
            }
        }
    }

    private func apply(_ object: [String: Any]) {
        guard object["v"] as? Int == 1, object["authenticated"] as? Bool == true,
              object["demo"] as? Bool == false, object["loaded"] as? Bool == true,
              object["online"] as? Bool == true, object["stateError"] is NSNull,
              let checked = object["lastCheckAt"] as? Double,
              checked > 0, Date().timeIntervalSince1970 * 1000 - checked < 30 * 60 * 1000,
              (object["watch"] as? [String: Any])?["stale"] as? Bool != true,
              let summary = object["summary"] as? [String: Any],
              let b = summary["bad"] as? Int, let w = summary["warn"] as? Int,
              b >= 0, w >= 0 else { clear(); return }
        bad = b
        warnings = w
        available = true
        refreshed = Date()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.protocol == "https",
              message.frameInfo.securityOrigin.host == home.host else { return }
        if let object = message.body as? [String: Any] { apply(object) } else { clear() }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        clear()
        loading = true
        failed = false
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        failed = false
        refreshSnapshot()
        objectWillChange.send()
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        clear(); loading = false; failed = true
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        clear(); loading = false; failed = true
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let host = url.host?.lowercased() ?? ""
        let allowed = url.scheme == "https" && (host == home.host || host.hasSuffix(".firebaseapp.com") || host.hasSuffix(".googleapis.com"))
        if allowed {
            if action.targetFrame == nil { webView.load(action.request); decisionHandler(.cancel) }
            else { decisionHandler(.allow) }
        } else {
            if action.targetFrame?.isMainFrame != false && ["https", "mailto"].contains(url.scheme ?? "") {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }

    var status: String {
        guard available else { return "لا توجد قراءة حديثة" }
        if bad > 0 { return "أعطال نشطة: \(bad)" }
        if warnings > 0 { return "تنبيهات: \(warnings)" }
        return "الأنظمة مستقرة"
    }
}

private struct OrbitWebView: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

private struct OrbitWindow: View {
    @ObservedObject var workspace: OrbitWorkspace
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Label("أوربت", systemImage: "dot.radiowaves.left.and.right")
                    .font(.headline)
                Spacer()
                Button(action: workspace.back) { Image(systemName: "chevron.right") }
                    .disabled(workspace.web?.canGoBack != true).help("السابق")
                Button(action: workspace.forward) { Image(systemName: "chevron.left") }
                    .disabled(workspace.web?.canGoForward != true).help("التالي")
                Button(action: workspace.reload) { Image(systemName: "arrow.clockwise") }.help("تحديث")
                Button(action: workspace.openBrowser) { Image(systemName: "safari") }.help("فتح في المتصفح")
            }
            .buttonStyle(.bordered)
            .padding()
            .background(.regularMaterial)
            if workspace.loading { ProgressView().progressViewStyle(.linear) }
            if workspace.failed {
                VStack(spacing: 16) {
                    Image(systemName: "wifi.exclamationmark").font(.largeTitle)
                    Text("تعذر تحميل أوربت")
                    Button("إعادة المحاولة", action: workspace.openHome)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                OrbitWebView(web: workspace.web)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .tint(Color(red: 63/255.0, green: 70/255.0, blue: 224/255.0))
    }
}

@main
struct OrbitMacApp: App {
    @StateObject private var workspace = OrbitWorkspace()
    var body: some Scene {
        WindowGroup("أوربت", id: "main") {
            OrbitWindow(workspace: workspace).frame(minWidth: 900, minHeight: 600)
        }
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandMenu("أوربت") {
                Button("الرئيسية", action: workspace.openHome).keyboardShortcut("0", modifiers: .command)
                Button("تحديث", action: workspace.reload).keyboardShortcut("r", modifiers: .command)
            }
        }
        MenuBarExtra {
            OrbitMenu(workspace: workspace)
        } label: {
            Image(systemName: "dot.radiowaves.left.and.right")
        }
        .menuBarExtraStyle(.window)
    }
}

private struct OrbitMenu: View {
    @ObservedObject var workspace: OrbitWorkspace
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("أوربت", systemImage: "dot.radiowaves.left.and.right").font(.headline)
            Text(workspace.status).font(.callout).foregroundStyle(.secondary)
            Button("فتح أوربت") { openWindow(id: "main"); NSApp.activate(ignoringOtherApps: true) }
        }
        .padding(16)
        .frame(width: 260, alignment: .leading)
        .environment(\.layoutDirection, .rightToLeft)
    }
}
