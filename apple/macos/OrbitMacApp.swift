import AppKit
import SwiftUI
import WebKit

enum OrbitMacPage: String, CaseIterable, Identifiable {
    case orbit = "المدار", programs = "البرامج", website = "الموقع"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .orbit: "circle.hexagongrid"
        case .programs: "square.grid.2x2"
        case .website: "globe"
        }
    }
}

@MainActor
final class OrbitMacModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    static let home = URL(string: "https://orbitq8.web.app")!
    @Published var page: OrbitMacPage = .orbit
    @Published private(set) var data: OData?
    @Published private(set) var loading = true
    @Published private(set) var connectionFailed = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    #if DEBUG
    @Published private(set) var diagnostic = "waiting"
    #endif
    let webView: WKWebView
    private var readSequence = 0

    override init() {
        let configuration = WKWebViewConfiguration()
        #if DEBUG
        configuration.websiteDataStore = .nonPersistent()
        #else
        configuration.websiteDataStore = .default()
        #endif
        let bridge = "Object.defineProperty(window,'__orbitMacShell',{value:true});window.addEventListener('native-data',function(){window.webkit.messageHandlers.orbitData.postMessage(1)})"
        configuration.userContentController.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        configuration.userContentController.add(self, name: "orbitData")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.load(URLRequest(url: Self.home))
    }

    func select(_ next: OrbitMacPage) {
        page = next
        Task { await readPage() }
    }

    func refresh() {
        if page == .website { webView.reload() }
        else { Task { await performPageAction("refresh") } }
    }

    func openWebsite() { page = .website }
    func goBack() { if webView.canGoBack { webView.goBack() } }
    func goForward() { if webView.canGoForward { webView.goForward() } }

    func continueActivity(_ activity: NSUserActivity) {
        guard activity.activityType == "com.dralfailakawi.orbit.browsing",
              let url = activity.webpageURL, url.scheme == "https", url.host == Self.home.host,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              ["/", "/dashboard"].contains(url.path) else { return }
        page = .website
        webView.load(URLRequest(url: url))
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "orbitData", message.frameInfo.isMainFrame else { return }
        Task { await readPage() }
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        readSequence += 1
        loading = true; connectionFailed = false; data = nil; updateHistory()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false; connectionFailed = false; updateHistory()
        Task { await readPage() }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loading = false; connectionFailed = true; data = nil; updateHistory()
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loading = false; connectionFailed = true; data = nil; updateHistory()
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.cancel); return }
        let host = url.host?.lowercased() ?? ""
        if url.scheme == "https" && (host == "orbitq8.web.app" || host == "orbitq8.firebaseapp.com") {
            if action.targetFrame == nil { webView.load(action.request); decisionHandler(.cancel) }
            else { decisionHandler(.allow) }
        } else {
            if url.scheme == "https" || url.scheme == "mailto" { NSWorkspace.shared.open(url) }
            decisionHandler(.cancel)
        }
    }
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }

    private func updateHistory() {
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    private func readPage() async {
        readSequence += 1
        let sequence = readSequence
        #if DEBUG
        do {
            let state = try await webView.callAsyncJavaScript("return JSON.stringify({marker:window.__orbitMacShell||false, data:window.__nativeData||null})", arguments: [:], in: nil, contentWorld: .page)
            diagnostic = String(describing: state).prefix(160).description
        } catch { diagnostic = String(describing: error) }
        #endif
        guard let value = try? await webView.callAsyncJavaScript("return JSON.stringify(window.__nativeData || null)", arguments: [:], in: nil, contentWorld: .page),
              let json = value as? String,
              let snapshot = OData.decode(json) else {
            if sequence == readSequence { data = nil }
            return
        }
        if sequence == readSequence { data = snapshot }
    }

    private func performPageAction(_ action: String) async {
        let script = "if (typeof window.__nativeDataActions === 'function') { await window.__nativeDataActions(action, null); return true; } return false;"
        _ = try? await webView.callAsyncJavaScript(script, arguments: ["action": action], in: nil, contentWorld: .page)
        await readPage()
    }
}

@main
struct OrbitMacApp: App {
    @StateObject private var model = OrbitMacModel()
    var body: some Scene {
        WindowGroup {
            OrbitMacWindow(model: model)
                .frame(minWidth: 960, minHeight: 640)
                .onContinueUserActivity("com.dralfailakawi.orbit.browsing") { model.continueActivity($0) }
        }
        .defaultSize(width: 1320, height: 860)
        .commands {
            CommandMenu("التنقّل") {
                Button("المدار") { model.select(.orbit) }.keyboardShortcut("1", modifiers: .command)
                Button("البرامج") { model.select(.programs) }.keyboardShortcut("2", modifiers: .command)
                Button("الموقع") { model.select(.website) }.keyboardShortcut("3", modifiers: .command)
                Divider()
                Button("فحص جديد") { model.refresh() }.keyboardShortcut("r", modifiers: .command)
            }
        }
    }
}

private struct OrbitMacWindow: View {
    @ObservedObject var model: OrbitMacModel
    private let violet = Color(red: 0.25, green: 0.27, blue: 0.88)
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 11) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.title2.bold()).foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .background(violet.gradient, in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("أوربت").font(.title3.bold())
                        Text("مركز قيادة الأنظمة").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 14).padding(.top, 23)
                List(selection: Binding(get: { model.page }, set: { model.select($0) })) {
                    Section("مساحتك") {
                        ForEach(OrbitMacPage.allCases) { page in
                            Label(page.rawValue, systemImage: page.symbol).tag(page)
                        }
                    }
                }
                .listStyle(.sidebar)
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            Group {
                if model.page == .website {
                    ZStack {
                        OrbitMacWebView(webView: model.webView)
                        if model.connectionFailed {
                            ContentUnavailableView("تعذّر الاتصال", systemImage: "wifi.exclamationmark", description: Text("تحقق من اتصال الإنترنت ثم أعد المحاولة."))
                        }
                    }
                } else {
                    OrbitMacDashboard(model: model)
                }
            }
            .toolbar {
                ToolbarItemGroup {
                    if model.loading { ProgressView().controlSize(.small) }
                    if model.page == .website {
                        Button(action: model.goBack) { Image(systemName: "chevron.right") }.disabled(!model.canGoBack).help("السابق")
                        Button(action: model.goForward) { Image(systemName: "chevron.left") }.disabled(!model.canGoForward).help("التالي")
                    }
                    Button(action: model.refresh) { Image(systemName: "arrow.clockwise") }.help("تحديث")
                }
            }
        }
        .tint(violet)
        .environment(\.layoutDirection, .rightToLeft)
    }
}

private struct OrbitMacWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
