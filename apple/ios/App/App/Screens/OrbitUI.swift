import SwiftUI
import UIKit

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
        // A web-first tab root keeps the Duo-closed rail's top capsule («افحص الآن», «إضافة برنامج»), and only there.
        .modifier(WebTabRail(active: placement == .tabs && !showsNative) { OrbitWebRailButtons() })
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

/// Refresh (⌘R on a keyboard) and «open on the web» in every native screen's bar.
struct OMenu: ToolbarContent {
    @Environment(\.oEnglish) private var en
    var destination: String
    var refresh: () -> Void
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                Button { refresh() } label: { Label(en ? "Refresh" : "تحديث", systemImage: "arrow.clockwise") }
                    .keyboardShortcut("r", modifiers: .command)
                Button { OrbitNative.shared.forceWeb(destination) } label: { Label(en ? "Open this screen on the web" : "افتح هذه الشاشة في الويب", systemImage: "safari") }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(en ? "More options" : "المزيد من الخيارات")
#if canImport(UIKit) // Duo rail, as in الجدول: «⋯» then search and alerts in one capsule (the shell is iPhone/iPad only)
            ShellRailButtons()
#endif
        }
    }
}

/// The Duo-closed rail's top capsule on a web-first tab: the two things أوربت does from anywhere. A check only reads;
/// «إضافة برنامج» opens the page's form and adds nothing until the person confirms there.
struct OrbitWebRailButtons: View {
    @ObservedObject private var native = OrbitNative.shared
    var body: some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            ShellModel.shared.checkNow()
        } label: { Image(systemName: "arrow.clockwise") }
        .accessibilityLabel(native.english ? "Check now" : "افحص الآن")
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            ShellModel.shared.openAddProgram()
        } label: { Image(systemName: "plus") }
        .accessibilityLabel(native.english ? "Add a program" : "إضافة برنامج")
        ShellRailButtons()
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
