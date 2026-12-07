import WidgetKit
import SwiftUI
#if canImport(ActivityKit)
import ActivityKit
#endif

@main
struct OrbitWidgetsBundle: WidgetBundle {
    var body: some Widget {
        OrbitStatusWidget()
        if #available(iOS 16.2, *) { OrbitIncidentLiveActivity() }
    }
}

struct OrbitEntry: TimelineEntry {
    let date: Date
    let briefing: OrbitBriefing?
}

struct OrbitProvider: TimelineProvider {
    func placeholder(in context: Context) -> OrbitEntry { OrbitEntry(date: Date(), briefing: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (OrbitEntry) -> Void) {
        completion(OrbitEntry(date: Date(), briefing: OrbitShared.readBriefing() ?? (context.isPreview ? Self.sample : nil)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<OrbitEntry>) -> Void) {
        let now = Date()
        completion(Timeline(entries: [OrbitEntry(date: now, briefing: OrbitShared.readBriefing())], policy: .after(now.addingTimeInterval(30 * 60))))
    }
    static let sample = OrbitBriefing(
        account: "", updatedAt: Date(), tone: "warn", headline: "يوجد برنامج واحد فيه مشكلة", detail: "الموقع بطيء الظهور",
        bad: 0, warn: 1, working: 4, total: 5, problems: [.init(name: "مثال", tone: "warn")], english: false, destination: "roster")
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

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(name, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(OrbitPalette.tone(entry.briefing?.tone ?? "none"))
            Spacer(minLength: 0)
            if let b = entry.briefing {
                Text(b.headline).font(.headline).foregroundStyle(OrbitPalette.ink).lineLimit(3).privacySensitive()
                if !b.detail.isEmpty { Text(b.detail).font(.caption).foregroundStyle(OrbitPalette.muted).lineLimit(2).privacySensitive() }
            } else { Text(say("افتح أوربت", "Open Orbit")).font(.headline).foregroundStyle(OrbitPalette.ink) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Label(name, systemImage: symbol).font(.caption.weight(.semibold)).foregroundStyle(OrbitPalette.tone(entry.briefing?.tone ?? "none"))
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
                }
                .frame(width: 104, alignment: .leading)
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
