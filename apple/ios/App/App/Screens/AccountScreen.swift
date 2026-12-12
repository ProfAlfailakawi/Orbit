import SwiftUI
import UIKit

// MARK: - «الحساب»: appearance, alerts, passkeys, sign out

struct AccountScreen: View {
    @ObservedObject private var native = OrbitNative.shared
    @Environment(\.oEnglish) private var en
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .title3) private var badge: CGFloat = 56

    var body: some View {
        OStack {
            content
                .navigationTitle(ot("الحساب", "Account"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { OMenu(destination: "account") { native.pull() } }
        }
        .task { native.pull(force: false) }
    }

    @ViewBuilder
    private var content: some View {
        switch native.resource.state {
        case .idle, .loading:
            ScrollView { OSkeleton().oReadable() }.scrollDisabled(true)
        case .failed(let error):
            ScrollView { OErrorState(cause: error == .offline ? .offline : .page(error.message), retry: { native.pull() }) }
        case .loaded(let d, let stale, let savedAt):
            VStack(spacing: 0) {
                if stale { KitStaleBanner(savedAt: savedAt, reason: native.resource.staleReason, retry: { native.pull() }) }
                form(d)
            }
        }
    }

    private func form(_ d: OData) -> some View {
        List {
            Section { header(d).listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            if let b = d.banner, !b.isEmpty {
                // What the page says about the last step (the test alert's result, «تم تفعيل التنبيهات»…).
                Section { OBanner(message: b, tone: KitTheme.accent, symbol: "info.circle.fill").listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
            }
            Section(ot("المظهر", "Appearance")) {
                Picker(ot("المظهر", "Appearance"), selection: Binding(get: { d.themePref }, set: { v in Task { await native.perform(.theme, argument: v, key: "theme") } })) {
                    Text(ot("تلقائي", "Automatic")).tag("auto")
                    Text(ot("نهاري", "Light")).tag("light")
                    Text(ot("ليلي", "Dark")).tag("dark")
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
                .accessibilityHint(ot("تلقائي يتبع مظهر الجهاز", "Automatic follows the device"))
            }
            if let push = d.push { alerts(push) }
            if !d.demo { cardsLink }
            if d.canPasskeys {
                Section(ot("الأمان", "Security")) {
                    Button { native.openPasskeys() } label: {
                        HStack(spacing: 12) {
                            OGlyph(symbol: "touchid", tint: KitTheme.brand)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ot("الدخول بالبصمة", "Passkeys")).foregroundStyle(KitTheme.textPrimary)
                                Text(ot("تفعيل البصمة على الجهاز وإدارة الأجهزة المسجّلة", "Enable a passkey on this device and manage registered devices")).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
            Section {
                Button(role: .destructive) { KitHaptics.warning(); native.pending = .logout } label: {
                    HStack { Spacer(); if native.isBusy(.logout) { ProgressView().padding(.trailing, 6) }; Text(ot("تسجيل الخروج", "Sign out")).font(.headline); Spacer() }
                        .frame(minHeight: 44)
                }
                .disabled(native.isBusy(.logout))
            } footer: {
                Text(d.demo ? ot("العرض التجريبي ينتهي تلقائيًا ولا يحفظ شيئًا.", "The demo ends by itself and saves nothing.")
                            : ot("البصمة والخروج — كما في شريط أوربت العلوي.", "Passkeys and sign-out, as in Orbit's top bar."))
            }
            Section {
                Text(ot("أوربت يراقب ويقترح فقط، ولا يعدّل برامجك.", "Orbit only watches and suggests; it never edits your programs."))
                    .font(.footnote).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity, alignment: .center)
                    .listRowBackground(Color.clear)
                Text(versionLine).font(.caption.monospacedDigit()).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity, alignment: .center)
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .oReadable(720)
        .refreshable { native.pull() }
    }

    private var versionLine: String {
        let v = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? ""
        let b = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? ""
        return (ot("أوربت", "Orbit")) + " " + v + (b.isEmpty ? "" : " (\(b))")
    }

    private func header(_ d: OData) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            ZStack {
                Circle().fill(LinearGradient(colors: [KitTheme.brand, Color(kitHex: "#6A3FE0")], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: d.demo ? "theatermasks.fill" : "person.fill").font(.system(size: badge * 0.43, weight: .semibold)).foregroundStyle(.white)
            }
            .frame(width: badge, height: badge)
            .shadow(color: KitTheme.brand.opacity(0.35), radius: 10, y: 5)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(d.demo ? ot("العرض التجريبي", "Demo mode") : ot("المشغّل", "Operator")).font(.title3.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                Text(ot("\(d.rows.count) برنامجًا تحت المراقبة", "\(d.rows.count) programs under watch")).font(.footnote).foregroundStyle(KitTheme.textSecondary)
            }
            if !type.isAccessibilitySize { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(KitTheme.Space.l)
        .background(KitTheme.surface, in: RoundedRectangle(cornerRadius: KitTheme.Radius.l, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.l, style: .continuous).strokeBorder(KitTheme.separator, lineWidth: 0.7))
        .accessibilityElement(children: .combine)
    }

    // MARK: Lock Screen cards (the calm charter's page: which cards, which alerts, quiet hours)

    private var cardsLink: some View {
        Section {
            NavigationLink {
                OrbitCardsScreen()
            } label: {
                HStack(spacing: 12) {
                    OGlyph(symbol: "lock.rectangle.stack", tint: KitTheme.brand)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OrbitCardWords.settingsRowTitle(english: en)).foregroundStyle(KitTheme.textPrimary)
                        Text(OrbitCardWords.settingsRowDetail(english: en)).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                    }
                }
            }
            .frame(minHeight: 44)
        }
    }

    // MARK: Alerts (not offered in the demo: the page publishes no `push` for it)

    @ViewBuilder
    private func alerts(_ p: OPush) -> some View {
        Section {
            switch p.state {
            case "on", "off":
                let on = p.state == "on"
                Toggle(isOn: Binding(get: { on }, set: { _ in Task { await native.perform(.push, key: "push") } })) {
                    HStack(spacing: 12) {
                        OGlyph(symbol: on ? "bell.badge.fill" : "bell", tint: on ? KitTheme.success : KitTheme.brand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(on ? ot("التنبيهات مفعّلة على هذا الجهاز", "Alerts are on for this device") : ot("التنبيهات متوقفة على هذا الجهاز", "Alerts are off for this device")).foregroundStyle(KitTheme.textPrimary)
                            Text(ot("سيصلك إشعار عند أي مشكلة جديدة.", "You get a notification for any new problem.")).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                        }
                    }
                }
                .disabled(native.isBusy(.push))
                .frame(minHeight: 44)
                if p.devices > 0 { testButton(p) }
            case "blocked":
                VStack(alignment: .leading, spacing: 10) {
                    Label(ot("التنبيهات محجوبة. فعّلها من «الإعدادات ‹ الإشعارات ‹ Orbit».", "Alerts are blocked. Turn them on in Settings › Notifications › Orbit."), systemImage: "bell.slash.fill")
                        .font(.subheadline).foregroundStyle(KitTheme.warning)
                    Button(ot("افتح الإعدادات", "Open Settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.bordered).tint(KitTheme.accent)
                }
                .padding(.vertical, 4)
                if p.devices > 0 { testButton(p) }
            default:
                Label(ot("التنبيهات غير متاحة على هذا الجهاز.", "Alerts are not available on this device."), systemImage: "bell.slash")
                    .font(.subheadline).foregroundStyle(KitTheme.textSecondary)
                // Like the web's bell menu: other registered devices can still be sent a test alert from here.
                if p.devices > 0 { testButton(p) }
            }
        } header: {
            Text(ot("التنبيهات", "Alerts"))
        } footer: {
            Text(ot("هذا المفتاح يحدد هل تصل الإشعارات إلى هذا الجهاز أصلاً. صوتها وساعات الهدوء وبطاقة شاشة القفل في «بطاقات شاشة القفل» أدناه.",
                    "This switch decides whether notifications reach this device at all. Their sound, quiet hours and the Lock Screen card are in \"Lock Screen cards\" below."))
        }
    }

    /// «إرسال تنبيه تجريبي», offered whenever a device is registered (the web's bell menu shows it in every state).
    private func testButton(_ p: OPush) -> some View {
        Button { Task { await sendTest() } } label: {
            HStack(spacing: 12) {
                OGlyph(symbol: "paperplane.fill", tint: KitTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ot("إرسال تنبيه تجريبي", "Send a test alert")).foregroundStyle(KitTheme.textPrimary)
                    Text(ot("الأجهزة المسجّلة: ", "Registered devices: ") + OPhrase.devices(p.devices, english: en)).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                }
                Spacer(minLength: 0)
                if native.isBusy(.pushTest) { ProgressView() }
            }
            .frame(minHeight: 44)
        }
        .disabled(native.isBusy(.pushTest))
    }

    private func sendTest() async {
        let r = await native.perform(.pushTest, key: "pushTest", silent: true)
        if !r.ok, r.code != "busy" { native.show(OToast(message: r.friendly(english: en), tone: .problem)) }
    }
}
