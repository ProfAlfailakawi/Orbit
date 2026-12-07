import SwiftUI
import UIKit

// MARK: - Language, direction, numbers

private struct OEnglishKey: EnvironmentKey { static let defaultValue = false }
private struct OEmbeddedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// The page's language is English: the native screens follow it word for word (the kit's own words too).
    var oEnglish: Bool { get { self[OEnglishKey.self] } set { self[OEnglishKey.self] = newValue } }
    /// «المزيد» pushes the screen inside its own stack, so the screen must not open another one.
    var oEmbedded: Bool { get { self[OEmbeddedKey.self] } set { self[OEmbeddedKey.self] = newValue } }
}

enum OrbitLocale {
    /// Latin digits and the Gregorian calendar in both languages (the page's own numbering).
    static func locale(english: Bool) -> Locale { Locale(identifier: english ? "en_US_POSIX" : "ar-u-nu-latn-ca-gregory") }
}

/// Text typed by people (program names, links) isolated so mixed Arabic and English never reorder the words around it.
func oIso(_ s: String) -> String { "\u{2066}" + s + "\u{2069}" }

/// Arabic or English, as the page's language says.
func ot(_ ar: String, _ en: String) -> String { KitConfig.say(ar, en) }

// MARK: - Colours: the page's own tones

enum OColor {
    /// Text-safe tone colour (≥ 4.5:1 on the page's cards in both appearances).
    static func ink(_ t: OTone) -> Color {
        switch t {
        case .bad: return .kitDynamic(light: "#A3200F", dark: "#FFB5A8")
        case .warn: return .kitDynamic(light: "#7A4300", dark: "#FFD88F")
        case .ok: return .kitDynamic(light: "#046A41", dark: "#8CE6B6")
        case .local: return .kitDynamic(light: "#475069", dark: "#B4BDD8")
        }
    }
    /// For fills, rings and glows (never for text).
    static func edge(_ t: OTone) -> Color {
        switch t {
        case .bad: return .kitDynamic(light: "#E0402E", dark: "#FF7060")
        case .warn: return .kitDynamic(light: "#BD7600", dark: "#F5AC35")
        case .ok: return .kitDynamic(light: "#0D8D52", dark: "#43D391")
        case .local: return .kitDynamic(light: "#6B7599", dark: "#98A2CC")
        }
    }
    /// The hero's own hues (`--hero-bad` …).
    static func hero(_ t: OTone) -> Color {
        switch t {
        case .bad: return .kitDynamic(light: "#B3261E", dark: "#FF7A68")
        case .warn: return .kitDynamic(light: "#8A4A00", dark: "#F7B23C")
        case .ok: return .kitDynamic(light: "#08704F", dark: "#6BE8BE")
        case .local: return .kitDynamic(light: "#4A5480", dark: "#98A2CC")
        }
    }
    static var heroTop: Color { .kitDynamic(light: "#F3F8FD", dark: "#0E172F") }
    static var heroBottom: Color { .kitDynamic(light: "#E2F1F1", dark: "#102C47") }
    static var heroInk: Color { .kitDynamic(light: "#0D1B33", dark: "#F2FBF8") }
    static var heroMuted: Color { .kitDynamic(light: "#3B4E66", dark: "#BCD6E8") }
    static var mint: Color { .kitDynamic(light: "#0A6F5C", dark: "#86EDC9") }
}

extension OTone {
    /// One plain shape per state, so meaning never depends on colour alone: ! problem, ? not verified, ✓ working, • local.
    var symbol: String {
        switch self { case .bad: return "exclamationmark"; case .warn: return "questionmark"; case .ok: return "checkmark"; case .local: return "circle.fill" }
    }
    func label(_ en: Bool) -> String {
        switch self {
        case .bad: return en ? "Problem" : "مشكلة"
        case .warn: return en ? "Needs a look" : "تنبيه"
        case .ok: return en ? "Working" : "يعمل"
        case .local: return en ? "Local" : "محلي"
        }
    }
}

// MARK: - What a destination shows: the native screen, or the page as before

/// The web view is never taken out of the window (sign-in, passkeys, print, downloads and the Duo geometry bridge live in it). The native
/// screen is drawn above the very slot the page would have filled. Signed out, an older page that never speaks the native protocol, or a
/// person who chose «افتح في الويب»: the page, exactly as before.
struct OrbitContent: View {
    @ObservedObject var model: ShellModel
    @ObservedObject private var native = OrbitNative.shared
    let id: String
    let placement: ShellPlacement
    var stopsAtBottomBar = false
    var ignoredEdges: Edge.Set = [.top, .bottom]
    var embedded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let showsNative = native.showsNative(for: id)
        ZStack {
            WebSlot(placement: placement, stopsAtBottomBar: stopsAtBottomBar)
                .ignoresSafeArea(edges: ignoredEdges)
                .accessibilityHidden(showsNative)
                .allowsHitTesting(!showsNative)
                // A destination that stays web has no navigation bar of its own in the split view (the sidebar button is the shell's).
                .modifier(HideSplitBar(hidden: placement == .split && !showsNative))
            if showsNative {
                OrbitScreens.view(id)
                    .environment(\.oEnglish, native.english)
                    .environment(\.oEmbedded, embedded)
                    .environment(\.layoutDirection, native.english ? .leftToRight : .rightToLeft)
                    .environment(\.locale, OrbitLocale.locale(english: native.english))
                    .id(native.english)
                    .kitPage(id)
                    .background(KitBackdrop().ignoresSafeArea())
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : KitMotion.quick, value: showsNative)
        .overlay(alignment: .bottomLeading) {
            if !showsNative, native.offersReturn(to: id) {
                OReturnButton(id: id).padding(14).transition(.scale.combined(with: .opacity))
            }
        }
    }
}

struct HideSplitBar: ViewModifier {
    let hidden: Bool
    func body(content: Content) -> some View {
        if hidden { content.toolbar(.hidden, for: .navigationBar) } else { content }
    }
}

/// From a web screen opened out of a native one (the passkey panel): back to the native screen.
struct OReturnButton: View {
    let id: String
    @ObservedObject private var native = OrbitNative.shared
    var body: some View {
        let en = native.english
        Button { native.returnToNative(id) } label: {
            Label(en ? "Native screen" : "الشاشة الأصلية", systemImage: "rectangle.on.rectangle.angled")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        }
        .buttonStyle(KitPress())
        .foregroundStyle(KitTheme.accent)
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .accessibilityHint(en ? "Returns to the native screen" : "يعود إلى الشاشة الأصلية")
    }
}

@MainActor
enum OrbitScreens {
    @ViewBuilder
    static func view(_ id: String) -> some View {
        switch id {
        case "roster": RosterScreen()
        case "account": AccountScreen()
        default: OrbitScreen()
        }
    }
}

// MARK: - Navigation: own stack, or the parent's

struct OStack<Content: View>: View {
    @Environment(\.oEmbedded) private var embedded
    @ViewBuilder var content: () -> Content
    var body: some View {
        if embedded { content() } else { NavigationStack { content() } }
    }
}

/// The reading width on a wide screen (iPad, Mac, Duo open): content never stretches edge to edge.
struct OReadable: ViewModifier {
    var maxWidth: CGFloat = 980
    func body(content: Content) -> some View { content.frame(maxWidth: maxWidth).frame(maxWidth: .infinity) }
}
extension View { func oReadable(_ width: CGFloat = 980) -> some View { modifier(OReadable(maxWidth: width)) } }

/// Refresh (⌘R on a keyboard) and «open on the web» in every native screen's bar.
struct OMenu: ToolbarContent {
    @Environment(\.oEnglish) private var en
    var destination: String
    var refresh: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button { refresh() } label: { Label(en ? "Refresh" : "تحديث", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: .command)
                Button { OrbitNative.shared.forceWeb(destination) } label: { Label(en ? "Open this screen on the web" : "افتح هذه الشاشة في الويب", systemImage: "safari") }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(en ? "More options" : "المزيد من الخيارات")
        }
    }
}

// MARK: - A horizontal row that opens at its leading end (RTL-safe)

/// In a pushed screen, in right-to-left, a plain horizontal ScrollView can open already scrolled by a few items (the first chip off the edge).
struct OHScroll<Content: View>: View {
    static var firstID: String { "orbit.hscroll.first" }
    let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) { content.id(Self.firstID) }
                .onAppear { DispatchQueue.main.async { proxy.scrollTo(Self.firstID, anchor: .leading) } }
        }
    }
}

/// Side by side; stacked once the text is large (never squeeze a figure into a narrow column).
struct OAdaptiveRow<Content: View>: View {
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing)) : AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
        layout { content }
    }
}

// MARK: - Program avatar: the server's logo as it is, or the web's own monogram

struct OAvatarView: View {
    let row: ORow
    var size: CGFloat = 40
    @ObservedObject private var native = OrbitNative.shared

    var body: some View {
        Group {
            if let image = native.logos[row.id] {
                Image(uiImage: image).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                    .background(Circle().fill(Color.white))
            } else {
                let hue = OAvatar.hue(codeName: row.name)
                ZStack {
                    Circle().fill(LinearGradient(colors: [Color(hue: hue / 360, saturation: 0.62, brightness: 0.55), Color(hue: ((hue + 42).truncatingRemainder(dividingBy: 360)) / 360, saturation: 0.62, brightness: 0.36)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Text(verbatim: OAvatar.letter(row.name)).font(.system(size: size * 0.42, weight: .bold, design: .rounded)).foregroundStyle(.white)
                }
                .frame(width: size, height: size)
            }
        }
        .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.6))
        .accessibilityHidden(true)
    }
}

/// The small corner flag that says the state with a shape, not just a colour.
struct OFlag: View {
    let tone: OTone
    var size: CGFloat = 16
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack {
            Circle().fill(OColor.edge(tone))
            Image(systemName: tone.symbol).font(.system(size: size * (tone == .local ? 0.34 : 0.52), weight: .heavy))
                .foregroundStyle(scheme == .dark ? Color(kitHex: "#0A0E1F") : Color.white)
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(KitTheme.surface, lineWidth: 1.5))
        .accessibilityHidden(true)
    }
}

// MARK: - Depth: the hero, calm motion

/// The page's own hero surface (`--hero-1` → `--hero-2`), with a quiet tone aura and stars that breathe (none of it moves with Reduce Motion).
struct OHero<Content: View>: View {
    var tone: OTone = .ok
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var breathe = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KitTheme.Radius.l + 6, style: .continuous)
        content
            .padding(KitTheme.Space.l + 2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape.fill(LinearGradient(colors: [OColor.heroTop, OColor.heroBottom], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(
                        ZStack {
                            RadialGradient(colors: [OColor.edge(tone).opacity(scheme == .dark ? (tone == .ok ? 0.16 : 0.30) : 0.14), .clear], center: .top, startRadius: 0, endRadius: 280)
                                .opacity(breathe ? 1 : 0.78)
                            OStars().opacity(scheme == .dark ? 0.9 : 0.35)
                        }
                        .clipShape(shape).allowsHitTesting(false)
                    )
            )
            .overlay(shape.strokeBorder(LinearGradient(colors: [KitTheme.accent.opacity(scheme == .dark ? 0.35 : 0.22), KitTheme.separator.opacity(0.5)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7))
            .shadow(color: Color(kitHex: "#101A3D").opacity(scheme == .dark ? 0.55 : 0.16), radius: 18, y: 10)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 6).repeatForever(autoreverses: true)) { breathe = true }
            }
            .accessibilityElement(children: .contain)
    }
}

/// A fixed sprinkle of points (the same every time), a few of which glow slowly.
struct OStars: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false
    private static let points: [(CGFloat, CGFloat, CGFloat)] = (0..<26).map { i in
        let a = CGFloat((i * 37 + 11) % 100) / 100, b = CGFloat((i * 61 + 29) % 100) / 100, c = CGFloat(1 + (i * 13) % 3) / 2
        return (a, b, c)
    }
    var body: some View {
        GeometryReader { g in
            ForEach(Array(Self.points.enumerated()), id: \.offset) { i, p in
                Circle().fill(OColor.mint)
                    .frame(width: p.2 * 1.6, height: p.2 * 1.6)
                    .opacity(i % 4 == 0 ? (glow ? 0.9 : 0.3) : 0.45)
                    .position(x: p.0 * g.size.width, y: p.1 * g.size.height)
            }
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) { glow = true }
        }
        .accessibilityHidden(true)
    }
}

/// A figure with its name: a tinted glyph, the number, the caption. Tiles sit side by side and stack under a large text size.
struct OStatTile: View {
    let tone: OTone
    let value: Int
    let caption: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: tone.symbol).font(.system(size: 12, weight: .heavy))
                .foregroundStyle(OColor.hero(tone))
                .frame(width: 28, height: 28)
                .background(OColor.hero(tone).opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            Text(verbatim: String(value)).font(KitTheme.number(.title2)).contentTransition(.numericText())
                .foregroundStyle(OColor.heroInk)
            Text(caption).font(.footnote).foregroundStyle(OColor.heroMuted).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(KitTheme.Space.m)
        .background(OColor.hero(tone).opacity(0.10), in: RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous).strokeBorder(OColor.hero(tone).opacity(0.45), lineWidth: 0.8))
        .accessibilityElement(children: .combine)
    }
}

/// A calm entrance as a row scrolls into view (iOS 17+; with Reduce Motion, none).
struct OScrollFade: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *), !reduceMotion {
            content.scrollTransition(.animated(.easeOut(duration: 0.25))) { c, phase in
                c.opacity(phase.isIdentity ? 1 : 0.55).scaleEffect(phase.isIdentity ? 1 : 0.97)
            }
        } else { content }
    }
}
extension View { func oScrollFade() -> some View { modifier(OScrollFade()) } }

// MARK: - States: designed, never bare text

/// Nothing here yet: a glow, a glyph that floats very slowly, one sentence, one door out.
struct OEmptyState: View {
    let symbol: String
    let title: String
    var message: String?
    var tint: Color = KitTheme.accent
    var actionTitle: String?
    var action: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var up = false

    var body: some View {
        VStack(spacing: KitTheme.Space.m) {
            ZStack {
                Circle().fill(RadialGradient(colors: [tint.opacity(0.22), .clear], center: .center, startRadius: 0, endRadius: 70)).frame(width: 140, height: 140)
                Circle().strokeBorder(tint.opacity(0.22), lineWidth: 1).frame(width: 96, height: 96)
                Circle().strokeBorder(tint.opacity(0.10), lineWidth: 1).frame(width: 124, height: 124)
                Image(systemName: symbol).font(.system(size: 36, weight: .light)).foregroundStyle(tint)
                    .offset(y: up ? -4 : 3)
            }
            .accessibilityHidden(true)
            Text(title).font(KitTheme.headline()).multilineTextAlignment(.center)
            if let message { Text(message).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center) }
            if let actionTitle, let action {
                Button(action: action) { Text(actionTitle).font(.subheadline.weight(.semibold)).padding(.horizontal, 6) }
                    .buttonStyle(.borderedProminent).tint(KitTheme.brand).controlSize(.large)
            }
        }
        .frame(maxWidth: 380).padding(KitTheme.Space.xl)
        .frame(maxWidth: .infinity).padding(.top, 30)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) { up = true }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The reading could not be had: what happened in plain words (and only the real cause), try again, or leave for the web.
struct OErrorState: View {
    enum Cause: Equatable {
        case offline
        case server(Int?)
        case page(String)
    }
    let cause: Cause
    var retry: () -> Void
    @Environment(\.oEnglish) private var en

    private var symbol: String {
        switch cause { case .offline: return "wifi.slash"; case .server: return "icloud.slash"; case .page: return "exclamationmark.triangle.fill" }
    }
    private var title: String {
        switch cause {
        case .offline: return en ? "No internet connection." : "لا يوجد اتصال بالإنترنت."
        case .server: return en ? "The server could not give the programs' state." : "تعذّر على الخادم إعطاء حالة البرامج."
        case .page(let m): return m
        }
    }
    private var hint: String? {
        switch cause {
        case .offline: return en ? "The last saved reading appears here as soon as there is one." : "تظهر هنا آخر قراءة محفوظة متى وُجدت."
        case .server(let status): return status.map { en ? "The server answered with code \($0). Orbit tries again by itself." : "ردّ الخادم برمز \($0). يعيد أوربت المحاولة من تلقاء نفسه." } ?? (en ? "Orbit tries again by itself." : "يعيد أوربت المحاولة من تلقاء نفسه.")
        case .page: return nil
        }
    }

    var body: some View {
        VStack(spacing: KitTheme.Space.m) {
            ZStack {
                Circle().fill(KitTheme.danger.opacity(0.12)).frame(width: 84, height: 84)
                Circle().strokeBorder(KitTheme.danger.opacity(0.2), lineWidth: 1).frame(width: 108, height: 108)
                Image(systemName: symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(KitTheme.danger)
            }
            .accessibilityHidden(true)
            Text(title).font(KitTheme.headline()).multilineTextAlignment(.center)
            if let hint { Text(hint).font(.subheadline).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center) }
            Button { KitHaptics.tap(); retry() } label: { Label(en ? "Try again" : "أعد المحاولة", systemImage: "arrow.clockwise").font(.subheadline.weight(.semibold)) }
                .buttonStyle(.borderedProminent).tint(KitTheme.brand).controlSize(.large)
        }
        .frame(maxWidth: 380).padding(KitTheme.Space.xl)
        .frame(maxWidth: .infinity).padding(.top, 30)
        .accessibilityElement(children: .contain)
    }
}

/// The orbit's own loading shape: rings and a core drawn as blocks that shimmer.
struct OSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = 0
    var body: some View {
        VStack(spacing: KitTheme.Space.l) {
            VStack(alignment: .leading, spacing: 12) {
                KitSkeletonBlock(height: 22, width: 220)
                KitSkeletonBlock(height: 12, width: 150)
                HStack(spacing: 10) { ForEach(0..<3, id: \.self) { _ in KitSkeletonBlock(height: 64) } }
            }
            .padding(KitTheme.Space.l + 2).frame(maxWidth: .infinity, alignment: .leading)
            .background(KitTheme.surface, in: RoundedRectangle(cornerRadius: KitTheme.Radius.l + 6, style: .continuous))
            ZStack {
                Circle().strokeBorder(KitTheme.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 6])).frame(width: 250, height: 250)
                Circle().strokeBorder(KitTheme.separator, lineWidth: 1).frame(width: 160, height: 160)
                Circle().fill(KitTheme.separator.opacity(0.7)).frame(width: 86, height: 86)
                ForEach(0..<6, id: \.self) { i in
                    Circle().fill(KitTheme.separator.opacity(0.9)).frame(width: 30, height: 30)
                        .offset(x: 125 * cos(CGFloat(i) * .pi / 3 + phase), y: 125 * sin(CGFloat(i) * .pi / 3 + phase))
                }
            }
            .frame(height: 270)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.linear(duration: 18).repeatForever(autoreverses: false)) { phase = .pi * 2 }
            }
        }
        .padding(KitTheme.Space.l)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ot("جارٍ التحميل", "Loading"))
    }
}

/// An inline line for a failed or finished action (the screen stays as it was).
struct OBanner: View {
    let message: String
    var tone: Color = KitTheme.danger
    var symbol = "exclamationmark.circle.fill"
    var dismiss: (() -> Void)?
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).accessibilityHidden(true)
            Text(message).font(.footnote).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let dismiss { Button { dismiss() } label: { Image(systemName: "xmark").font(.caption.weight(.bold)) }.buttonStyle(.plain).accessibilityLabel(ot("إغلاق", "Close")) }
        }
        .foregroundStyle(tone)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.opacity(0.11), in: RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.s + 2, style: .continuous).strokeBorder(tone.opacity(0.22), lineWidth: 0.6))
        .accessibilityElement(children: .combine)
    }
}

/// The banners the web shows above the orbit (demo, offline, silent watch, token, the last sync's result), as native lines.
struct OBanners: View {
    let data: OData
    var body: some View {
        VStack(spacing: 8) {
            if data.demo {
                OBanner(message: ot("وضع تجريبي: بيانات وهمية معزولة تمامًا؛ لا اتصال بأي موقع أو مستودع أو سجل حقيقي، وتُمحى تلقائيًا.",
                                    "Demo mode: isolated fake data. Nothing real is reachable, and it is erased automatically."),
                        tone: KitTheme.info, symbol: "theatermasks.fill")
            }
            if !data.online {
                OBanner(message: ot("لا يوجد اتصال بالإنترنت. المعروض آخر ما وصل.", "No internet connection. What you see is the last that arrived."), tone: KitTheme.warning, symbol: "wifi.slash")
            }
            // The last reading of the state failed while the device itself is online (the server is down or refused): what is shown is old.
            if data.loaded, data.online, let err = data.stateError {
                OBanner(message: err == .offline
                        ? ot("تعذّر الوصول إلى الخادم الآن. المعروض آخر ما وصل.", "The server cannot be reached right now. What you see is the last that arrived.")
                        : ot("تعذّر على الخادم إعطاء الحالة الآن (الرمز \(data.stateErrorStatus.map(String.init) ?? "—")). المعروض آخر ما وصل.",
                             "The server could not give the state right now (code \(data.stateErrorStatus.map(String.init) ?? "—")). What you see is the last that arrived."),
                        tone: KitTheme.warning, symbol: "icloud.slash")
            }
            if let w = data.watch, w.stale {
                OBanner(message: ot("المراقبة التلقائية صامتة منذ \(OPhrase.span(minutes: w.minutes))، فقد لا تصلك التنبيهات. افحص جدولة GitHub Actions.",
                                    "The automatic watch has been silent for \(OPhrase.span(minutes: w.minutes, english: true)), so alerts may not arrive. Check the GitHub Actions schedule."),
                        tone: KitTheme.warning, symbol: "moon.zzz.fill")
            }
            if let t = data.token {
                OBanner(message: t.text, tone: t.isBad ? KitTheme.danger : KitTheme.warning, symbol: "key.fill")
            }
            if let b = data.banner, !b.isEmpty {
                OBanner(message: b, tone: KitTheme.accent, symbol: "info.circle.fill")
            }
        }
    }
}

// MARK: - Small shared pieces

struct OSectionHeader: View {
    let title: String
    var detail: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(KitTheme.headline()).foregroundStyle(KitTheme.textPrimary)
            Spacer(minLength: 8)
            if let detail { Text(verbatim: detail).font(.footnote.monospacedDigit()).foregroundStyle(KitTheme.textSecondary) }
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// A tinted square glyph for settings rows.
struct OGlyph: View {
    let symbol: String
    var tint: Color = KitTheme.brand
    var size: CGFloat = 30
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(LinearGradient(colors: [tint, tint.opacity(0.78)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .accessibilityHidden(true)
    }
}

// MARK: - Toast and confirmations, above everything

extension View {
    /// The toast and the confirmation dialogs of the native screens; attached once, to the shell's root.
    func orbitOverlays() -> some View { modifier(OrbitOverlays()) }
}

private struct OrbitOverlays: ViewModifier {
    @ObservedObject private var native = OrbitNative.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if let t = native.toast {
                    OBanner(message: t.message, tone: t.tone == .problem ? KitTheme.danger : KitTheme.success,
                            symbol: t.tone == .problem ? "exclamationmark.circle.fill" : "checkmark.circle.fill") { native.toast = nil }
                        .padding(.horizontal, 14).padding(.top, 8)
                        .background(Color.clear)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .environment(\.layoutDirection, native.english ? .leftToRight : .rightToLeft)
                        .zIndex(2)
                        .id(t.id)
                }
            }
            .animation(reduceMotion ? nil : KitMotion.spring, value: native.toast)
            .confirmationDialog(dialogTitle, isPresented: Binding(get: { native.pending != nil }, set: { if !$0 { native.pending = nil } }), titleVisibility: .visible, presenting: native.pending) { p in
                switch p {
                case .logout:
                    Button(ot("تسجيل الخروج", "Sign out"), role: .destructive) { Task { await native.confirm(p) } }
                }
                Button(ot("إلغاء", "Cancel"), role: .cancel) { native.pending = nil }
            } message: { p in
                switch p {
                case .logout: Text(ot("ستحتاج رمز الدخول أو البصمة لتدخل من جديد.", "You will need your access code or passkey to sign in again."))
                }
            }
    }

    private var dialogTitle: String {
        switch native.pending {
        case .logout?: return ot("تسجيل الخروج من أوربت؟", "Sign out of Orbit?")
        case nil: return ""
        }
    }
}
