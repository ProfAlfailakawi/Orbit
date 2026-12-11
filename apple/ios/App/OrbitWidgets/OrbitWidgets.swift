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
                OrbitIncidentLockScreen(state: context.state, stale: context.isStale)
            }
            .activityBackgroundTint(OrbitPalette.ground)
            .activitySystemActionForegroundColor(OrbitPalette.ink)
            .widgetURL(OrbitLink.url("roster"))
        } dynamicIsland: { context in
            let s = context.state
            let stale = context.isStale && !s.recovered
            let look = OrbitIncidentLook(state: s, stale: stale)
            // A Focus that hides names also hides it here, whatever the server sent.
            let name = OrbitShared.readFocus().hideNames ? nil : s.name
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Link(destination: OrbitLink.url("orbit")) { OrbitRing(state: s, stale: stale).frame(width: 46, height: 46) }
                        .padding(.leading, 4)
                        .liveDirection(english: s.english)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Link(destination: OrbitLink.url("roster")) {
                        OrbitSince(state: s).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                            .foregroundStyle(OrbitPalette.tone(look.tone))
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    Link(destination: OrbitLink.url("roster")) {
                        VStack(spacing: 1) {
                            Text(OrbitLivePhrase.headline(bad: s.bad, recovered: s.recovered, english: s.english))
                                .font(.headline).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                                .contentTransition(.numericText())
                            if let name { OrbitIslandName(name: name, tone: OrbitPalette.tone(look.tone)) }
                        }
                    }
                    .liveDirection(english: s.english)
                    .liveTypeCap()
                    .liveSpoken(OrbitLivePhrase.spoken(s, stale: stale, withName: name != nil))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        OrbitBar(state: s)
                        Text(stale ? (s.english ? "Old reading" : "قراءة قديمة") : OrbitLivePhrase.second(s))
                            .font(.caption.weight(.medium)).foregroundStyle(stale ? OrbitPalette.warn : OrbitPalette.muted)
                            .lineLimit(1).minimumScaleFactor(0.8).liveNumeric()
                        if #available(iOS 17.0, *), !s.recovered { OrbitIncidentActions(english: s.english) }
                    }
                    .liveDirection(english: s.english)
                    .liveTypeCap()
                }
            } compactLeading: {
                Image(systemName: look.symbol).foregroundStyle(OrbitPalette.tone(look.tone))
                    .accessibilityLabel(OrbitLivePhrase.spoken(s, stale: stale, withName: false))
            } compactTrailing: {
                Text(verbatim: s.recovered ? "✓" : String(s.bad)).font(.system(.caption, design: .rounded).weight(.bold))
                    .foregroundStyle(OrbitPalette.tone(look.tone)).liveNumeric()
                    .accessibilityLabel(OrbitLivePhrase.headline(bad: s.bad, recovered: s.recovered, english: s.english))
            } minimal: {
                Image(systemName: look.symbol).foregroundStyle(OrbitPalette.tone(look.tone))
                    .accessibilityLabel(OrbitLivePhrase.spoken(s, stale: stale, withName: false))
            }
            .keylineTint(OrbitPalette.indigo)
            .widgetURL(OrbitLink.url("roster"))
        }
        .liveSmallFamily()
    }
}

/// The one program's name, in the expanded island only: nothing on a dimmed (Always-On) or redacted (Lock Screen, Watch) surface.
@available(iOS 16.1, *)
struct OrbitIslandName: View {
    let name: String
    let tone: Color
    @Environment(\.isLuminanceReduced) private var dim
    @Environment(\.redactionReasons) private var redaction
    var body: some View {
        if !dim && redaction.isEmpty {
            Text(verbatim: name).font(.caption.weight(.semibold)).foregroundStyle(tone).lineLimit(1).privacySensitive()
        }
    }
}

/// The card's two buttons, both without opening the app: «افحص الآن» has the server visit the sites again (a read, never a
/// write); «أخفِ» ends the card for this incident.
@available(iOS 17.0, *)
struct OrbitIncidentActions: View {
    let english: Bool
    @Environment(\.isLuminanceReduced) private var dim
    private func say(_ ar: String, _ e: String) -> String { english ? e : ar }
    var body: some View {
        HStack(spacing: 8) {
            Button(intent: OrbitCheckNowIntent()) {
                Label(say("افحص الآن", "Check now"), systemImage: "arrow.clockwise")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(LiveDim.background(OrbitPalette.indigo, dim), in: Capsule()).foregroundStyle(OrbitPalette.ink)
            }
            .buttonStyle(.plain)
            Button(intent: OrbitHideIncidentIntent()) {
                Label(say("أخفِ", "Hide"), systemImage: "eye.slash")
                    .font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
                    .background(LiveDim.background(OrbitPalette.card, dim), in: Capsule()).foregroundStyle(OrbitPalette.muted)
            }
            .buttonStyle(.plain)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .environment(\.layoutDirection, english ? .leftToRight : .rightToLeft)
    }
}

/// Tone and mark, the same in every presentation: an old reading never looks like a fresh one.
struct OrbitIncidentLook {
    let state: OrbitIncidentState
    let stale: Bool
    var tone: String { state.recovered ? "ok" : stale ? "none" : "bad" }
    var symbol: String { state.recovered ? "checkmark.circle.fill" : stale ? "clock.badge.exclamationmark" : "exclamationmark.octagon.fill" }
}

/// Time since the incident was first seen. Latin digits whatever the language; counts up. After recovery, a check mark.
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
    var stale = false
    @Environment(\.isLuminanceReduced) private var dim
    var body: some View {
        let share = state.total > 0 ? Double(state.working) / Double(state.total) : 0
        let down = stale ? OrbitPalette.muted : OrbitPalette.bad
        ZStack {
            Circle().stroke(down.opacity(0.35), lineWidth: 5)
            Circle().trim(from: 0, to: share).stroke(LiveDim.color(stale ? OrbitPalette.muted : OrbitPalette.ok, dim), style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            if state.recovered { Image(systemName: "checkmark").font(.headline.weight(.bold)).foregroundStyle(OrbitPalette.ok) }
            else { Text(verbatim: String(state.bad)).font(.system(.headline, design: .rounded).weight(.heavy)).foregroundStyle(down).minimumScaleFactor(0.6).liveNumeric() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(OrbitLivePhrase.headline(bad: state.bad, recovered: state.recovered, english: state.english))
    }
}

/// Working / slow / down, as one segmented bar (left to right in both languages: it is a chart, not text).
@available(iOS 16.1, *)
struct OrbitBar: View {
    let state: OrbitIncidentState
    @Environment(\.isLuminanceReduced) private var dim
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
        if n > 0 { Capsule().fill(LiveDim.color(c, dim)).frame(width: max(6, (w - 4) * CGFloat(n) / CGFloat(total))) }
    }
}

/// Watch Smart Stack and CarPlay: how many are down, and for how long.
@available(iOS 16.1, *)
struct OrbitIncidentSmall: View {
    let state: OrbitIncidentState
    let stale: Bool
    @Environment(\.isLuminanceReduced) private var dim

    var body: some View {
        let look = OrbitIncidentLook(state: state, stale: stale && !state.recovered)
        VStack(alignment: .leading, spacing: 3) {
            Label(OrbitLivePhrase.headline(bad: state.bad, recovered: state.recovered, english: state.english), systemImage: look.symbol)
                .font(.headline).foregroundStyle(LiveDim.color(OrbitPalette.tone(look.tone), dim)).lineLimit(2).minimumScaleFactor(0.7)
            if stale && !state.recovered {
                Text(state.english ? "Old reading" : "قراءة قديمة").font(.caption2).foregroundStyle(OrbitPalette.warn)
            } else if state.recovered {
                Text(OrbitLivePhrase.second(state)).font(.caption2).foregroundStyle(OrbitPalette.muted).lineLimit(1).minimumScaleFactor(0.7)
            } else {
                OrbitSince(state: state).font(.system(.body, design: .rounded).weight(.bold).monospacedDigit()).foregroundStyle(OrbitPalette.ink)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liveDirection(english: state.english)
        .liveSpoken(OrbitLivePhrase.spoken(state, stale: stale, withName: false))
    }
}

@available(iOS 16.1, *)
struct OrbitIncidentLockScreen: View {
    let state: OrbitIncidentState
    let stale: Bool
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.isLuminanceReduced) private var dim

    private var en: Bool { state.english }
    private func say(_ ar: String, _ e: String) -> String { en ? e : ar }
    private var look: OrbitIncidentLook { OrbitIncidentLook(state: state, stale: stale && !state.recovered) }
    private var tint: Color { LiveDim.color(OrbitPalette.tone(look.tone), dim) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Read as one sentence; the buttons below stay buttons.
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Label(say("أوربت", "Orbit"), systemImage: "circle.circle").font(.caption.weight(.bold)).foregroundStyle(OrbitPalette.muted)
                    Spacer(minLength: 4)
                    if stale && !state.recovered {
                        Text(say("قراءة قديمة", "Old reading")).font(.caption2.weight(.semibold)).foregroundStyle(OrbitPalette.warn)
                    } else if let at = state.checked {
                        Text(OrbitLivePhrase.checked(at, english: en)).font(.caption2).foregroundStyle(OrbitPalette.muted)
                    }
                }
                if type.isAccessibilitySize { stacked } else { row; OrbitBar(state: state) }
            }
            .liveSpoken(OrbitLivePhrase.spoken(state, stale: stale, withName: false))
            if #available(iOS 17.0, *), !state.recovered { OrbitIncidentActions(english: en) }
        }
        .padding(14)
        .foregroundStyle(OrbitPalette.ink)
        .liveDirection(english: en)
        .liveTypeCap()
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(OrbitLivePhrase.headline(bad: state.bad, recovered: state.recovered, english: en))
                .font(.headline).foregroundStyle(OrbitPalette.ink).lineLimit(2).minimumScaleFactor(0.8)
                .contentTransition(.numericText())
            Text(OrbitLivePhrase.second(state))
                .font(.caption.weight(.medium)).foregroundStyle(OrbitPalette.muted).lineLimit(1).minimumScaleFactor(0.7).liveNumeric()
        }
    }

    private var row: some View {
        HStack(spacing: 12) {
            OrbitRing(state: state, stale: stale && !state.recovered).frame(width: 52, height: 52)
            words.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 2) {
                OrbitSince(state: state).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit()).foregroundStyle(tint)
                if !state.recovered { Text(say("منذ أول رصد", "since seen")).font(.caption2).foregroundStyle(OrbitPalette.muted).lineLimit(1).minimumScaleFactor(0.7) }
            }
        }
    }

    /// Accessibility text sizes: the ring and the bar leave, everything reads top to bottom.
    private var stacked: some View {
        VStack(alignment: .leading, spacing: 4) {
            words
            OrbitSince(state: state).font(.system(.headline, design: .rounded).weight(.bold).monospacedDigit()).foregroundStyle(tint)
        }
    }
}
#endif
