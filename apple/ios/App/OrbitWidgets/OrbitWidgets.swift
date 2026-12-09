import WidgetKit
import SwiftUI
import AppIntents
#if canImport(ActivityKit)
import ActivityKit
#endif

@main
struct OrbitWidgetsBundle: WidgetBundle {
    var body: some Widget {
        OrbitStatusWidget()
        if #available(iOS 16.2, *) { OrbitIncidentLiveActivity() }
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
// The Lock Screen card is always the app's own dark field (dark tint, light ink: contrast holds in light and dark mode, and the
// Dynamic Island is black anyway). Counts only. Layout follows the text size: a ring beside the words, or stacked at accessibility sizes.

#if canImport(ActivityKit)
@available(iOS 16.2, *)
struct OrbitIncidentLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OrbitIncidentAttributes.self) { context in
            OrbitIncidentLockScreen(state: context.state, stale: context.isStale)
                .activityBackgroundTint(OrbitPalette.ground)
                .activitySystemActionForegroundColor(OrbitPalette.ink)
                .widgetURL(OrbitLink.url("roster"))
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    OrbitRing(state: s).frame(width: 46, height: 46).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    OrbitSince(state: s).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(OrbitPalette.tone(OrbitIncidentLook.tone(s))).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(OrbitLivePhrase.headline(bad: s.bad, recovered: s.recovered, english: s.english))
                        .font(.headline).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        OrbitBar(state: s)
                        Text(OrbitLivePhrase.detail(working: s.working, total: s.total, english: s.english))
                            .font(.caption.weight(.medium)).foregroundStyle(OrbitPalette.muted).lineLimit(1).minimumScaleFactor(0.8)
                        if #available(iOS 17.0, *), !s.recovered { OrbitIncidentActions(english: s.english) }
                    }
                    .environment(\.layoutDirection, s.english ? .leftToRight : .rightToLeft)
                }
            } compactLeading: {
                Image(systemName: OrbitIncidentLook.symbol(s)).foregroundStyle(OrbitPalette.tone(OrbitIncidentLook.tone(s)))
            } compactTrailing: {
                Text(verbatim: s.recovered ? "✓" : String(s.bad)).font(.system(.caption, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(OrbitPalette.tone(OrbitIncidentLook.tone(s)))
            } minimal: {
                Image(systemName: OrbitIncidentLook.symbol(s)).foregroundStyle(OrbitPalette.tone(OrbitIncidentLook.tone(s)))
            }
            .keylineTint(OrbitPalette.indigo)
            .widgetURL(OrbitLink.url("roster"))
        }
    }
}

/// The card's two buttons: «افحص الآن» opens Orbit and reads again (a read, never a write); «أخفِ» ends the card for this incident
/// without opening the app (a LiveActivityIntent).
@available(iOS 17.0, *)
struct OrbitIncidentActions: View {
    let english: Bool
    private func say(_ ar: String, _ e: String) -> String { english ? e : ar }
    var body: some View {
        HStack(spacing: 8) {
            Link(destination: OrbitLink.checkURL) {
                Label(say("افحص الآن", "Check now"), systemImage: "arrow.clockwise")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(OrbitPalette.indigo, in: Capsule()).foregroundStyle(OrbitPalette.ink)
            }
            Button(intent: OrbitHideIncidentIntent()) {
                Label(say("أخفِ", "Hide"), systemImage: "eye.slash")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(OrbitPalette.card, in: Capsule()).foregroundStyle(OrbitPalette.muted)
            }
            .buttonStyle(.plain)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .environment(\.layoutDirection, english ? .leftToRight : .rightToLeft)
    }
}

enum OrbitIncidentLook {
    static func tone(_ s: OrbitIncidentState) -> String { s.recovered ? "ok" : "bad" }
    static func symbol(_ s: OrbitIncidentState) -> String { s.recovered ? "checkmark.circle.fill" : "exclamationmark.octagon.fill" }
}

/// Time since the app first saw the incident. Latin digits whatever the language; counts up.
@available(iOS 16.1, *)
struct OrbitSince: View {
    let state: OrbitIncidentState
    var body: some View {
        Group {
            if state.recovered { Image(systemName: "checkmark") }
            else { Text(timerInterval: state.since...state.since.addingTimeInterval(24 * 3600), pauseTime: nil, countsDown: false, showsHours: false) }
        }
        .multilineTextAlignment(.trailing)
        .environment(\.locale, Locale(identifier: "en_US"))
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: 76, alignment: .trailing)
    }
}

/// The orbit: a ring of the programs that work, the count of those that are down in the middle.
@available(iOS 16.1, *)
struct OrbitRing: View {
    let state: OrbitIncidentState
    var body: some View {
        let share = state.total > 0 ? Double(state.working) / Double(state.total) : 0
        ZStack {
            Circle().stroke(OrbitPalette.bad.opacity(0.35), lineWidth: 5)
            Circle().trim(from: 0, to: share).stroke(OrbitPalette.ok, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            if state.recovered { Image(systemName: "checkmark").font(.headline.weight(.bold)).foregroundStyle(OrbitPalette.ok) }
            else { Text(verbatim: String(state.bad)).font(.system(.headline, design: .rounded).weight(.heavy).monospacedDigit()).foregroundStyle(OrbitPalette.bad).minimumScaleFactor(0.6) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(OrbitLivePhrase.headline(bad: state.bad, recovered: state.recovered, english: state.english))
    }
}

/// Working / slow / down, as one segmented bar (left to right in both languages: it is a chart, not text).
@available(iOS 16.1, *)
struct OrbitBar: View {
    let state: OrbitIncidentState
    var body: some View {
        let total = max(1, state.working + state.warn + state.bad)
        GeometryReader { g in
            HStack(spacing: 2) {
                seg(OrbitPalette.ok, state.working, total, g.size.width)
                seg(OrbitPalette.warn, state.warn, total, g.size.width)
                seg(OrbitPalette.bad, state.bad, total, g.size.width)
            }
        }
        .frame(height: 6)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
    @ViewBuilder private func seg(_ c: Color, _ n: Int, _ total: Int, _ w: CGFloat) -> some View {
        if n > 0 { Capsule().fill(c).frame(width: max(6, (w - 4) * CGFloat(n) / CGFloat(total))) }
    }
}

@available(iOS 16.1, *)
struct OrbitIncidentLockScreen: View {
    let state: OrbitIncidentState
    let stale: Bool
    @Environment(\.dynamicTypeSize) private var type

    private var en: Bool { state.english }
    private func say(_ ar: String, _ e: String) -> String { en ? e : ar }
    private var tint: Color { OrbitPalette.tone(OrbitIncidentLook.tone(state)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(say("أوربت", "Orbit"), systemImage: "circle.circle").font(.caption.weight(.bold)).foregroundStyle(OrbitPalette.muted)
                Spacer(minLength: 4)
                if stale && !state.recovered {
                    Text(say("قراءة قديمة", "Old reading")).font(.caption2.weight(.semibold)).foregroundStyle(OrbitPalette.warn)
                }
            }
            if type.isAccessibilitySize { stacked } else { row }
            OrbitBar(state: state)
            if #available(iOS 17.0, *), !state.recovered { OrbitIncidentActions(english: en) }
        }
        .padding(14)
        .foregroundStyle(OrbitPalette.ink)
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .environment(\.dynamicTypeSize, min(type, .accessibility2))
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(OrbitLivePhrase.headline(bad: state.bad, recovered: state.recovered, english: en))
                .font(.headline).foregroundStyle(OrbitPalette.ink).lineLimit(2).minimumScaleFactor(0.8)
            Text(OrbitLivePhrase.detail(working: state.working, total: state.total, english: en))
                .font(.caption.weight(.medium)).foregroundStyle(OrbitPalette.muted).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private var row: some View {
        HStack(spacing: 12) {
            OrbitRing(state: state).frame(width: 52, height: 52)
            words.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                OrbitSince(state: state).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit()).foregroundStyle(tint)
                if !state.recovered { Text(say("منذ أول رصد", "since seen")).font(.caption2).foregroundStyle(OrbitPalette.muted).lineLimit(1).minimumScaleFactor(0.7) }
            }
        }
    }

    /// Accessibility text sizes: the ring leaves, everything reads top to bottom.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 4) {
            words
            OrbitSince(state: state).font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit()).foregroundStyle(tint)
        }
    }
}
#endif
