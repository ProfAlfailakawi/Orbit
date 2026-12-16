import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit)
import ActivityKit
#endif

@main
struct OrbitWidgetsBundle: WidgetBundle {
    var body: some Widget {
        if #available(iOS 17.0, *) { OrbitQuickAccessWidget() }
        OrbitStatusWidget()
        if #available(iOS 16.2, *) { OrbitIncidentLiveActivity(); OrbitRunLiveActivity() }
        if #available(iOS 18.0, *) { OrbitLiveControl() }
    }
}

/// Control Center, the Lock Screen and the Action button: «المدار», Orbit's main live screen.
@available(iOS 18.0, *)
struct OrbitLiveControl: ControlWidget {
    static let kind = "com.dralfailakawi.orbit.live-control"
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: OpenOrbitLiveIntent()) {
                Label("المدار", systemImage: "circle.circle")
            }
        }
        .displayName("المدار · Orbit")
        .description("افتح شاشة المدار الحيّة في أوربت. · Open Orbit's live overview.")
    }
}

struct OrbitEntry: TimelineEntry {
    let date: Date
    let briefing: OrbitBriefing?
    /// A Focus asked for no program names: the reading is already masked; the widget shows a quiet mark.
    var quiet = false
    /// Which problem the small widget spotlights («التالي» moves it).
    var spot = 0
}

/// The widget's own memory (the extension's defaults: nothing the app reads, nothing shared).
enum OrbitWidgetMemory {
    static let spotKey = "orbit.widget.spot"
    static var spot: Int {
        get { UserDefaults.standard.integer(forKey: spotKey) }
        set { UserDefaults.standard.set(newValue, forKey: spotKey) }
    }
}

struct OrbitProvider: TimelineProvider {
    func placeholder(in context: Context) -> OrbitEntry { OrbitEntry(date: Date(), briefing: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (OrbitEntry) -> Void) {
        completion(Self.entry(fallback: context.isPreview ? Self.sample : nil))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<OrbitEntry>) -> Void) {
        let now = Date()
        completion(Timeline(entries: [Self.entry(now: now)], policy: .after(now.addingTimeInterval(30 * 60))))
    }
    /// The shared reading as the current Focus lets it show.
    static func entry(now: Date = Date(), fallback: OrbitBriefing? = nil) -> OrbitEntry {
        let focus = OrbitShared.readFocus()
        let b = OrbitShared.readBriefing().map { focus.apply(to: $0) } ?? fallback
        return OrbitEntry(date: now, briefing: b, quiet: focus.hideNames,
                          spot: OrbitShared.spot(OrbitWidgetMemory.spot, count: b?.problems.count ?? 0))
    }
    static let sample = OrbitBriefing(
        account: "", updatedAt: Date(), tone: "warn", headline: "يوجد برنامج واحد فيه مشكلة", detail: "الموقع بطيء الظهور",
        bad: 0, warn: 1, working: 4, total: 5, problems: [.init(name: "مثال", tone: "warn")], english: false, destination: "roster")
}

// MARK: - Interactive (iOS 17): buttons that act inside the widget, on the reading it already holds

/// «التالي»: the small widget moves to the next program that needs a look. Runs in the widget; touches only its own memory.
@available(iOS 17.0, *)
struct OrbitNextProblemIntent: AppIntent {
    static let title: LocalizedStringResource = "البرنامج التالي · Next program"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        let count = OrbitShared.readBriefing()?.problems.count ?? 0
        OrbitWidgetMemory.spot = OrbitShared.nextSpot(OrbitWidgetMemory.spot, count: count)
        return .result()
    }
}

/// «حدّث»: reads the shared reading again (the app may have written a newer one since the last timeline).
@available(iOS 17.0, *)
struct OrbitReloadWidgetIntent: AppIntent {
    static let title: LocalizedStringResource = "حدّث الودجت · Refresh widget"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadTimelines(ofKind: "OrbitStatus")
        return .result()
    }
}

struct OrbitStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitStatus", provider: OrbitProvider()) { entry in
            OrbitStatusView(entry: entry).widgetURL(OrbitLink.url(entry.briefing?.destination ?? "orbit"))
        }
        .configurationDisplayName("أوربت · Orbit")
        .description("هل برامجك تعمل؟ حالة واحدة بجملة قصيرة. · Is everything running? One line.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline, .accessoryCircular])
        .accountCarPlayPolicy()
    }
}

private extension View {
    /// iOS 17+: containerBackground for every family (clear on the Lock Screen). iOS 16: a padded background for the Home Screen only.
    @ViewBuilder func fieldBackground(_ family: WidgetFamily) -> some View {
        let isAccessory = family == .accessoryRectangular || family == .accessoryInline || family == .accessoryCircular
        if #available(iOS 17.0, *) {
            if isAccessory { self.containerBackground(for: .widget) { Color.clear } }
            else { self.containerBackground(for: .widget) { OrbitPalette.field } }
        } else {
            if isAccessory { self } else { self.padding(14).background(OrbitPalette.field) }
        }
    }
}

struct OrbitStatusView: View {
    let entry: OrbitEntry
    @Environment(\.widgetFamily) private var family

    private var en: Bool { entry.briefing?.english ?? false }
    private func say(_ ar: String, _ e: String) -> String { en ? e : ar }
    private var name: String { say("أوربت", "Orbit") }
    private var symbol: String {
        switch entry.briefing?.tone { case "bad": return "exclamationmark.octagon.fill"; case "warn": return "exclamationmark.triangle.fill"; case "ok": return "checkmark.circle.fill"; default: return "circle.circle" }
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .systemMedium: medium
            default: small
            }
        }
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .fieldBackground(family)
    }

    @ViewBuilder private var inline: some View {
        if let b = entry.briefing { Text(b.headline).privacySensitive() } else { Text(name) }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text("\((entry.briefing?.bad ?? 0) + (entry.briefing?.warn ?? 0))").font(.title3.weight(.bold).monospacedDigit()).privacySensitive()
                Image(systemName: symbol).font(.caption2)
            }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let b = entry.briefing {
                Text(name).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Text(b.headline).font(.headline).lineLimit(2).privacySensitive()
                if !b.detail.isEmpty { Text(b.detail).font(.caption).lineLimit(1).privacySensitive() }
            } else { Text(say("افتح أوربت", "Open Orbit")).font(.headline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The header: the app's name in the reading's tone, and a moon while a Focus keeps names off the widget.
    private var header: some View {
        HStack(spacing: 4) {
            Label(name, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(OrbitPalette.tone(entry.briefing?.tone ?? "none"))
            Spacer(minLength: 0)
            if entry.quiet {
                Image(systemName: "moon.fill").font(.caption2).foregroundStyle(OrbitPalette.muted)
                    .accessibilityLabel(say("وضع التركيز: بلا أسماء", "Focus: no names"))
            }
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            Spacer(minLength: 0)
            if let b = entry.briefing {
                Text(b.headline).font(.headline).foregroundStyle(OrbitPalette.ink).lineLimit(b.problems.isEmpty ? 3 : 2).privacySensitive()
                if b.problems.isEmpty {
                    if !b.detail.isEmpty { Text(b.detail).font(.caption).foregroundStyle(OrbitPalette.muted).lineLimit(2).privacySensitive() }
                } else { spotlight(b) }
            } else { Text(say("افتح أوربت", "Open Orbit")).font(.headline).foregroundStyle(OrbitPalette.ink) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    /// One program that needs a look; with two or more, «التالي» steps through them in place (iOS 17).
    @ViewBuilder private func spotlight(_ b: OrbitBriefing) -> some View {
        let i = min(entry.spot, b.problems.count - 1)
        let p = b.problems[i]
        HStack(spacing: 6) {
            Label(p.name, systemImage: "circle.fill").font(.caption.weight(.medium)).foregroundStyle(OrbitPalette.tone(p.tone))
                .lineLimit(1).privacySensitive()
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, alignment: en ? .leading : .trailing)
            if b.problems.count > 1, #available(iOS 17.0, *) {
                Button(intent: OrbitNextProblemIntent()) {
                    HStack(spacing: 2) {
                        Text(verbatim: "\(i + 1)/\(b.problems.count)").font(.caption2.weight(.semibold).monospacedDigit())
                        Image(systemName: en ? "chevron.right" : "chevron.left").font(.caption2.weight(.bold))
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(OrbitPalette.ink.opacity(0.12)))
                    .foregroundStyle(OrbitPalette.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(say("البرنامج التالي", "Next program"))
            }
        }
    }

    /// Medium: «افحص الآن» opens Orbit and checks again; «حدّث» re-reads in place (iOS 17).
    private var actions: some View {
        HStack(spacing: 6) {
            Link(destination: OrbitLink.checkURL) {
                Label(say("افحص", "Check"), systemImage: "arrow.clockwise")
                    .font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Capsule().fill(OrbitPalette.indigo))
                    .foregroundStyle(Color.white)
            }
            .accessibilityLabel(say("افحص الآن", "Check now"))
            if #available(iOS 17.0, *) {
                Button(intent: OrbitReloadWidgetIntent()) {
                    Image(systemName: "arrow.triangle.2.circlepath").font(.caption.weight(.semibold))
                        .padding(5).background(Circle().fill(OrbitPalette.ink.opacity(0.12)))
                        .foregroundStyle(OrbitPalette.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(say("حدّث الودجت", "Refresh widget"))
            }
        }
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                header
                Spacer(minLength: 0)
                if let b = entry.briefing {
                    Text(b.headline).font(.title3.weight(.bold)).foregroundStyle(OrbitPalette.ink).lineLimit(2).privacySensitive()
                    ForEach(Array(b.problems.prefix(3).enumerated()), id: \.offset) { _, p in
                        Label(p.name, systemImage: "circle.fill").font(.caption).foregroundStyle(OrbitPalette.tone(p.tone)).lineLimit(1).privacySensitive()
                            .environment(\.layoutDirection, .leftToRight)
                    }
                    if b.problems.isEmpty, !b.detail.isEmpty { Text(b.detail).font(.caption).foregroundStyle(OrbitPalette.muted).lineLimit(2).privacySensitive() }
                } else { Text(say("افتح أوربت", "Open Orbit")).font(.title3.weight(.bold)).foregroundStyle(OrbitPalette.ink) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let b = entry.briefing {
                VStack(alignment: .leading, spacing: 10) {
                    stat(b.working, say("تعمل", "Working"), OrbitPalette.ok)
                    stat(b.bad + b.warn, say("تحتاج نظرة", "Need a look"), (b.bad + b.warn) > 0 ? OrbitPalette.warn : OrbitPalette.muted)
                    Spacer(minLength: 0)
                    actions
                }
                .frame(width: 104, alignment: .leading)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
    }

    private func stat(_ n: Int, _ label: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("\(n)").font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(tint)
            Text(label).font(.caption2).foregroundStyle(OrbitPalette.muted).lineLimit(2)
        }
    }
}


// MARK: - Live Activity and Dynamic Island: an open incident
//
// The Lock Screen card is the app's own dark field (dark tint, light ink: contrast holds in light and dark mode, and the
// Dynamic Island is black anyway). Counts and times; the program's name only in the unlocked, expanded Dynamic Island.
// A designed small view for the Watch Smart Stack and CarPlay, quieter colours on the Always-On display, one VoiceOver
// sentence, and a stale reading shown as stale everywhere. Layout follows the text size.

#if canImport(ActivityKit)
@available(iOS 16.2, *)
struct OrbitIncidentLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OrbitIncidentAttributes.self) { context in
            LiveFamily {
                OrbitIncidentSmall(state: context.state, stale: context.isStale)
            } full: {
                OrbitIncidentLockScreen(state: context.state, stale: context.isStale) {
                    if #available(iOS 17.0, *) { OrbitIncidentActions(english: context.state.english) }
                }
                .orbitCelebration(context.state, isStale: context.isStale)
            }
            .activityBackgroundTint(OrbitPalette.ground)
            .activitySystemActionForegroundColor(OrbitPalette.ink)
            .widgetURL(OrbitLink.url("roster"))
        } dynamicIsland: { context in
            let s = context.state
            let stale = context.isStale && !s.recovered
            // A Focus that hides names also hides it here, whatever the server sent.
            let name = OrbitShared.readFocus().hideNames ? nil : s.name
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Link(destination: OrbitLink.url("orbit")) { OrbitRing(state: s, stale: stale).frame(width: 46, height: 46) }
                        .padding(.leading, 4)
                        .liveDirection(english: s.english)
                        .orbitCelebration(s, isStale: context.isStale, slot: "expanded")
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Link(destination: OrbitLink.url("roster")) { OrbitIslandSince(state: s, stale: stale) }
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Link(destination: OrbitLink.url("roster")) { OrbitIslandCenter(state: s, stale: stale, name: name) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    OrbitIslandBottom(state: s, stale: stale) {
                        if #available(iOS 17.0, *) { OrbitIncidentActions(english: s.english) }
                    }
                }
            } compactLeading: {
                OrbitIslandSymbol(state: s, stale: stale)
            } compactTrailing: {
                OrbitIslandCount(state: s, stale: stale)
            } minimal: {
                OrbitIslandSymbol(state: s, stale: stale)
            }
            .keylineTint(OrbitPalette.indigo)
            .widgetURL(OrbitLink.url("roster"))
        }
        .liveSmallFamily()
    }
}

/// The card's two buttons, both without opening the app: «افحص الآن» has the server visit the sites again (a read, never a
/// write); «أخفِ» ends the card for this incident. Their look is `OrbitActionRow` (Shared/OrbitIncidentViews.swift).
@available(iOS 17.0, *)
struct OrbitIncidentActions: View {
    let english: Bool
    var body: some View {
        OrbitActionRow(english: english) {
            Button(intent: OrbitCheckNowIntent()) { OrbitActionLabel(role: .check, english: english) }.buttonStyle(.plain)
        } hide: {
            Button(intent: OrbitHideIncidentIntent()) { OrbitActionLabel(role: .hide, english: english) }.buttonStyle(.plain)
        }
    }
}
#endif

#if canImport(ActivityKit)
@available(iOS 16.2, *)
struct OrbitRunLiveActivity: Widget {
    private func phase(_ s: OrbitIncidentState) -> String {
        switch s.runPhase {
        case "queued": return s.english ? "Queued" : "في الانتظار"
        case "in_progress": return s.english ? "Running" : "جارٍ التنفيذ"
        case "success": return s.english ? "Completed" : "اكتمل"
        case "failure": return s.english ? "Failed" : "تعذر التنفيذ"
        case "cancelled": return s.english ? "Cancelled" : "أُلغي"
        default: return s.english ? "Tracking ended" : "انتهت المتابعة"
        }
    }
    private func symbol(_ s: OrbitIncidentState) -> String {
        switch s.runPhase {
        case "success": return "checkmark.circle.fill"
        case "failure": return "exclamationmark.triangle.fill"
        case "cancelled": return "xmark.circle"
        case "queued": return "clock"
        default: return "arrow.triangle.2.circlepath"
        }
    }
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OrbitRunAttributes.self) { context in
            let s = context.state
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Label(s.runProject ?? "Orbit", systemImage: symbol(s)).font(.headline)
                    Spacer()
                    Text(context.isStale ? (s.english ? "Old reading" : "قراءة قديمة") : phase(s)).font(.subheadline.weight(.semibold))
                }
                Text(s.runWorkflow ?? "GitHub Actions").font(.caption).lineLimit(1)
            }
            .foregroundStyle(OrbitPalette.ink)
            .padding(16)
            .activityBackgroundTint(OrbitPalette.ground)
            .widgetURL(OrbitLink.url("orbit"))
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Label(s.runProject ?? "Orbit", systemImage: symbol(s)).font(.caption).lineLimit(1) }
                DynamicIslandExpandedRegion(.trailing) { Text(context.isStale ? "…" : phase(s)).font(.caption) }
                DynamicIslandExpandedRegion(.bottom) { Text(s.runWorkflow ?? "GitHub Actions").font(.subheadline).lineLimit(1) }
            } compactLeading: {
                Image(systemName: symbol(s))
            } compactTrailing: {
                Text(context.isStale ? "…" : phase(s)).font(.caption2).lineLimit(1)
            } minimal: {
                Image(systemName: symbol(s))
            }
            .widgetURL(OrbitLink.url("orbit"))
        }
    }
}
#endif


// Home Screen reading of the app's existing, role-scoped briefing.
@available(iOS 17.0, *)
struct OrbitQuickAccessWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitQuickAccess", provider: OrbitProvider()) { entry in
            QuickPanel(title: "أوربت", tint: Color(red: 0.1490, green: 0.2118, blue: 0.3137),
                first: ("المدار", "circle.hexagongrid", OrbitLink.url("orbit")),
                second: ("الخدمات", "server.rack", OrbitLink.url("roster")), reading: reading(entry), symbol: "circle.hexagongrid")
        }
        .configurationDisplayName("أوربت · نظرة موجزة")
        .description("نظرة على المعلومات المتاحة في التطبيق.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .accountCarPlayPolicy()
    }

    private func reading(_ entry: OrbitEntry) -> QuickReading? {
        guard let b = entry.briefing, !b.account.isEmpty else { return nil }
        return QuickReading(headline: b.headline, detail: entry.quiet ? "" : b.detail,
            metrics: [(b.english ? "Critical" : "حرجة", b.bad), (b.english ? "Warning" : "تحذير", b.warn)],
            url: OrbitLink.url(b.destination), date: b.updatedAt, english: b.english)
    }
}

@available(iOS 17.0, *)
private struct QuickReading {
    var headline: String
    var detail: String
    var metrics: [(String, Int)]
    var url: URL
    var date: Date?
    var english = false
    var progress: Double? = nil
}

@available(iOS 17.0, *)
private struct QuickPanel: View {
    let title: String
    let tint: Color
    let first: (String, String, URL)
    let second: (String, String, URL)
    let reading: QuickReading?
    let symbol: String
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.caption.weight(.semibold))
                    .padding(6).background(.white.opacity(0.17), in: Circle())
                Text(title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
                if let date = reading?.date {
                    Text(date, style: .relative).font(.caption2).foregroundStyle(.white.opacity(0.8))
                }
            }
            if let reading {
                Link(destination: reading.url) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(reading.headline).font(.headline.weight(.semibold)).lineLimit(family == .systemLarge ? 4 : 2)
                        if !reading.detail.isEmpty {
                            Text(reading.detail).font(.caption).foregroundStyle(.white.opacity(0.84)).lineLimit(2)
                        }
                        if let progress = reading.progress {
                            ProgressView(value: progress).tint(.white)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.privacySensitive()
                if !reading.metrics.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(Array(reading.metrics.prefix(2).enumerated()), id: \.offset) { _, metric in
                            HStack(spacing: 5) {
                                Text("\(metric.1)").font(.subheadline.monospacedDigit().weight(.bold))
                                Text(metric.0).font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 9))
                        }
                    }.privacySensitive()
                }
            }
            if family == .systemLarge || reading == nil {
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    shortcut(first)
                    shortcut(second)
                }
            }
        }
        .foregroundStyle(.white)
        .environment(\.layoutDirection, reading?.english == true ? .leftToRight : .rightToLeft)
        .containerBackground(for: .widget) {
            ZStack(alignment: .topTrailing) {
                LinearGradient(colors: [tint, tint.opacity(0.85), Color(white: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().stroke(.white.opacity(0.08), lineWidth: 20).frame(width: 120, height: 120).offset(x: 35, y: -65)
            }.clipped()
        }
    }

    private func shortcut(_ item: (String, String, URL)) -> some View {
        Link(destination: item.2) {
            HStack(spacing: 6) {
                Image(systemName: item.1).font(.caption.weight(.semibold))
                Text(item.0).font(.caption.weight(.semibold)).lineLimit(2)
                Spacer(minLength: 0)
            }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
        }
    }
}

/// CarPlay displays small widgets in a shared vehicle. Keep account-specific screens disfavored there.
extension WidgetConfiguration {
    func accountCarPlayPolicy() -> some WidgetConfiguration {
        if #available(iOS 17.0, *) {
            return disfavoredLocations(carPlayAccountLocations, for: [.systemSmall])
        }
        return self
    }
}

@available(iOS 17.0, *)
private var carPlayAccountLocations: [WidgetLocation] {
    if #available(iOS 26.0, *) { return [.carPlay] }
    return []
}
