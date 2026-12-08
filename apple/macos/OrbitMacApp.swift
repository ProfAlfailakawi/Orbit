import AppKit
import SwiftUI
import WebKit

// MARK: - أوربت for Mac: one window, the app's real sections, the signed-in operator's real data

@main
struct OrbitMacApp: App {
    @StateObject private var model = OrbitMacModel()

    var body: some Scene {
        // One window, not a group: there is one page and one session, so ⌘N never opens a second, empty copy of it.
        // The system keeps the window's size and place between launches; the model keeps the section, the filter and the theme.
        Window("أوربت", id: "orbit.main") {
            OrbitMacWindow(model: model)
                .frame(minWidth: 940, minHeight: 620)
                .onContinueUserActivity("com.dralfailakawi.orbit.browsing") { model.continueActivity($0) }
        }
        .defaultSize(width: 1320, height: 860)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands { OrbitMacCommands(model: model) }
    }
}

/// The menu bar: every section, a new check, search and the page's own history, each with its keys.
struct OrbitMacCommands: Commands {
    @ObservedObject var model: OrbitMacModel

    var body: some Commands {
        let en = model.english
        let signedIn = model.phase.isSignedIn
        // ⌘N adds a program (the only «new» there is here).
        CommandGroup(replacing: .newItem) {
            Button(en ? "Add a Program…" : "إضافة برنامج…") { model.sheet = .add }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!signedIn)
        }
        CommandGroup(after: .pasteboard) {
            Divider()
            Button(en ? "Find in Programs" : "بحث في البرامج") { model.find() }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(!signedIn)
            Button(en ? "Copy All Problems" : "انسخ كل المشاكل") { Task { await model.copy(scope: "all") } }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(model.data?.summary.buttonLabel == nil)
        }
        SidebarCommands()
        CommandGroup(before: .sidebar) {
            ForEach(OrbitMacSection.allCases) { s in
                Button(s.title(english: en)) { model.select(s) }
                    .keyboardShortcut(KeyEquivalent(s.shortcut), modifiers: .command)
            }
            Divider()
            Picker(en ? "Appearance" : "المظهر", selection: Binding(get: { model.theme }, set: { model.choose(theme: $0) })) {
                ForEach(KitThemeMode.allCases) { m in Text(OrbitMacWords.theme(m, english: en)).tag(m) }
            }
            Divider()
        }
        CommandMenu(en ? "Orbit" : "المدار") {
            Button(model.section.isNative ? (en ? "Check Now" : "فحص جديد") : (en ? "Reload Page" : "إعادة تحميل الصفحة")) { model.refresh() }
                .keyboardShortcut("r", modifiers: .command)
                .disabled(model.isBusy(.refresh))
            Button(en ? "Reload the Page" : "إعادة تحميل الموقع") { model.reloadPage() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Divider()
            Button(en ? "Weekly Report" : "تقرير الأسبوع") { model.sheet = .weekly }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(model.data?.canWeekly != true)
            Divider()
            Button(en ? "Back" : "السابق") { model.goBack() }
                .keyboardShortcut("[", modifiers: .command)
                .disabled(model.section != .website || !model.canGoBack)
            Button(en ? "Forward" : "التالي") { model.goForward() }
                .keyboardShortcut("]", modifiers: .command)
                .disabled(model.section != .website || !model.canGoForward)
            Divider()
            if signedIn {
                Button(en ? "Sign Out…" : "تسجيل الخروج…") { model.confirmingLogout = true }
            } else {
                Button(en ? "Sign In…" : "تسجيل الدخول…") { model.beginSignIn() }
            }
        }
    }
}

enum OrbitMacWords {
    static func theme(_ m: KitThemeMode, english: Bool) -> String {
        switch m {
        case .auto: return english ? "Automatic" : "تلقائي"
        case .light: return english ? "Light" : "نهاري"
        case .dark: return english ? "Dark" : "ليلي"
        }
    }
}

// MARK: - The window: sidebar, toolbar, and the page kept alive underneath

struct OrbitMacWindow: View {
    @ObservedObject var model: OrbitMacModel
    @AppStorage("orbit.mac.sidebarHidden") private var sidebarHidden = false
    @State private var columns: NavigationSplitViewVisibility = .automatic
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let en = model.english
        NavigationSplitView(columnVisibility: $columns) {
            OrbitMacSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 320)
        } detail: {
            detail
                .navigationTitle(model.section.title(english: en))
                .navigationSubtitle(subtitle)
                .toolbar { toolbar }
        }
        .searchable(text: $model.query, isPresented: $model.searchPresented, placement: .toolbar, prompt: Text(en ? "Search programs" : "ابحث في البرامج"))
        .onChange(of: model.query) { _, q in
            // Typing a search from anywhere lands on the list it searches.
            if !q.isEmpty, model.section != .programs, model.section != .attention, model.phase.isSignedIn { model.select(.programs) }
        }
        .onAppear { columns = sidebarHidden ? .detailOnly : .all }
        .onChange(of: columns) { _, v in sidebarHidden = v == .detailOnly }
        .tint(KitTheme.accent)
        .environment(\.oEnglish, en)
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .environment(\.locale, OrbitLocale.locale(english: en))
        .overlay(alignment: .top) { toast }
        .animation(reduceMotion ? nil : KitMotion.spring, value: model.toast)
        .sheet(item: $model.sheet) { which in
            Group {
                switch which {
                case .add: OrbitMacAddSheet(model: model)
                case .weekly: OrbitMacWeeklySheet(model: model)
                }
            }
            .environment(\.oEnglish, en)
            .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
            .environment(\.locale, OrbitLocale.locale(english: en))
        }
        .confirmationDialog(ot("تسجيل الخروج من أوربت؟", "Sign out of Orbit?"), isPresented: $model.confirmingLogout, titleVisibility: .visible) {
            Button(ot("تسجيل الخروج", "Sign out"), role: .destructive) { Task { await model.logout() } }
            Button(ot("إلغاء", "Cancel"), role: .cancel) {}
        } message: {
            Text(ot("ستحتاج رمز الدخول أو البصمة لتدخل من جديد.", "You will need your access code or passkey to sign in again."))
        }
    }

    private var subtitle: String {
        guard model.section.isNative, let d = model.data, d.loaded else { return "" }
        return OPhrase.lastCheck(at: d.lastCheckAt, now: model.now.timeIntervalSince1970 * 1000, english: d.english)
    }

    /// The page is never taken out of the window (its session, its timers and its dialogs live in it). A native section is
    /// drawn above it; «الموقع» simply lets it show.
    private var detail: some View {
        let native = model.section.isNative
        return ZStack {
            OrbitMacWebView(webView: model.webView)
                .opacity(native ? 0 : 1)
                .allowsHitTesting(!native)
                .accessibilityHidden(native)
            if native {
                OrbitMacContent(model: model)
                    .background(KitBackdrop().ignoresSafeArea())
                    .transition(.opacity)
            } else if model.navigationFailed {
                ScrollView { OErrorState(cause: .offline, retry: { model.reloadPage() }) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(KitBackdrop().ignoresSafeArea())
            }
        }
        .animation(reduceMotion ? nil : KitMotion.quick, value: native)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        let en = model.english
        ToolbarItemGroup(placement: .primaryAction) {
            if model.section == .website {
                Button { model.goBack() } label: { Label(en ? "Back" : "السابق", systemImage: "chevron.backward") }
                    .disabled(!model.canGoBack).help(en ? "Back" : "السابق")
                Button { model.goForward() } label: { Label(en ? "Forward" : "التالي", systemImage: "chevron.forward") }
                    .disabled(!model.canGoForward).help(en ? "Forward" : "التالي")
                Button { model.reloadPage() } label: { Label(en ? "Reload" : "إعادة التحميل", systemImage: "arrow.clockwise") }
                    .help(en ? "Reload the page (⇧⌘R)" : "إعادة تحميل الصفحة (⇧⌘R)")
                if model.pageLoading { ProgressView().controlSize(.small) }
            } else if let d = model.data {
                if d.summary.buttonLabel != nil {
                    Button { Task { await model.copy(scope: "all") } } label: { Label(en ? "Copy all problems" : "انسخ كل المشاكل", systemImage: "doc.on.doc") }
                        .disabled(model.isBusy("copy-all")).help(en ? "Copy a ready text to paste into Claude (⇧⌘C)" : "ينسخ نصًّا جاهزًا للصقه في كلود (⇧⌘C)")
                }
                Button { model.sheet = .add } label: { Label(en ? "Add a program" : "إضافة برنامج", systemImage: "plus") }
                    .help(en ? "Add a program (⌘N)" : "إضافة برنامج (⌘N)")
                Button { model.refresh() } label: {
                    if d.syncing || model.isBusy(.refresh) { ProgressView().controlSize(.small) }
                    else { Label(en ? "Check now" : "فحص جديد", systemImage: "arrow.clockwise") }
                }
                .disabled(d.syncing || model.isBusy(.refresh)).help(en ? "Check every program now (⌘R)" : "افحص كل البرامج الآن (⌘R)")
            } else {
                Button { model.reloadPage() } label: { Label(en ? "Reload" : "إعادة التحميل", systemImage: "arrow.clockwise") }
                    .help(en ? "Try again" : "أعد المحاولة")
            }
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let t = model.toast {
            OBanner(message: t.message, tone: t.tone == .problem ? KitTheme.danger : KitTheme.success,
                    symbol: t.tone == .problem ? "exclamationmark.circle.fill" : "checkmark.circle.fill") { model.toast = nil }
                .frame(maxWidth: 460)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
                .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
                .id(t.id)
        }
    }
}

// MARK: - Sidebar

struct OrbitMacSidebar: View {
    @ObservedObject var model: OrbitMacModel

    var body: some View {
        let en = model.english
        List(selection: Binding<OrbitMacSection?>(get: { model.section }, set: { if let s = $0 { model.select(s) } })) {
            Section {
                ForEach([OrbitMacSection.orbit, .programs, .attention, .account]) { s in
                    Label(s.title(english: en), systemImage: s.symbol)
                        .badge(s == .attention ? model.attentionCount : s == .programs ? (model.data?.rows.count ?? 0) : 0)
                        .tag(s)
                }
            } header: { Text(en ? "Your space" : "مساحتك") }
            Section {
                Label(OrbitMacSection.website.title(english: en), systemImage: OrbitMacSection.website.symbol).tag(OrbitMacSection.website)
            } header: { Text(en ? "On the web" : "على الويب") }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) { brand }
        .safeAreaInset(edge: .bottom, spacing: 0) { status }
    }

    /// The app's own icon, as it is.
    private var brand: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high).frame(width: 38, height: 38)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(ot("أوربت", "Orbit")).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                Text(ot("كل برامجك في مدارٍ واحد", "All your programs in one orbit")).font(.caption).foregroundStyle(KitTheme.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.top, 6).padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }

    /// Who is in, and how the fleet is, at a glance.
    @ViewBuilder
    private var status: some View {
        let en = model.english
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            switch model.phase {
            case .ready(let d), .waiting(let d), .failed(let d):
                HStack(spacing: 8) {
                    PulseDot(tone: d.loaded ? d.summary.overall : .local)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.demo ? (en ? "Demo" : "العرض التجريبي") : (en ? "Operator" : "المشغّل")).font(.caption.weight(.semibold)).foregroundStyle(KitTheme.textPrimary)
                        Text(d.loaded ? (d.verifiable.isEmpty ? ot("لا برامج بعد", "No programs yet") : ot("تعمل \(d.working) من \(d.verifiable.count)", "\(d.working) of \(d.verifiable.count) working"))
                                      : ot("جارٍ قراءة الحالة…", "Reading the state…"))
                            .font(.caption).foregroundStyle(KitTheme.textSecondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if !d.online { Image(systemName: "wifi.slash").foregroundStyle(KitTheme.warning).help(en ? "No internet connection" : "لا يوجد اتصال بالإنترنت") }
                }
            case .signedOut:
                Label(en ? "Signed out" : "لم تسجّل الدخول", systemImage: "lock").font(.caption).foregroundStyle(KitTheme.textSecondary)
            case .unreachable:
                Label(en ? "Cannot reach Orbit" : "تعذّر الوصول إلى أوربت", systemImage: "wifi.slash").font(.caption).foregroundStyle(KitTheme.warning)
            case .connecting, .webOnly:
                HStack(spacing: 8) {
                    if model.phase == .connecting { ProgressView().controlSize(.small) }
                    Text(model.phase == .connecting ? (en ? "Connecting…" : "جارٍ الاتصال…") : (en ? "On the web" : "على الويب")).font(.caption).foregroundStyle(KitTheme.textSecondary)
                }
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 12)
        .accessibilityElement(children: .combine)
    }
}

struct OrbitMacWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
