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
        if #available(iOS 17.0, *) { OrbitProgramWidget(); OrbitCarWidget() }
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
    /// Names already removed while a Focus asks for none.
    let state: OrbitGlanceState
    var chosen: String? = nil
    var quiet = false
    var relevance: TimelineEntryRelevance? {
        guard case .reading(let g, let age, _) = state, age == .fresh, g.bad > 0 else { return nil }
        return TimelineEntryRelevance(score: 80)
    }
    var link: URL { OrbitLink.url((state.shown.map { $0.bad + $0.warn } ?? 0) > 0 ? "roster" : "orbit") }
}

/// One source for every widget: the server's reading (renewed here), or the app's own briefing until there is one.
enum OrbitTimeline {
    static func current() -> (reading: OrbitGlance, checkedAt: Date)? {
        OrbitGlance.current(saved: GlanceSource<OrbitGlance>.orbit.saved, briefing: OrbitShared.readBriefing())
    }

    static func entry(now: Date = Date(), preview: Bool = false, chosen: String? = nil) -> OrbitEntry {
        let hide = OrbitShared.readFocus().hideNames
        var found = current()
        if found == nil, preview { found = (sample, now) }
        if let f = found { found = (f.reading.masked(hide), f.checkedAt) }
        return OrbitEntry(date: now, state: .of(found, now: now), chosen: chosen, quiet: hide)
    }

    static func timeline(chosen: String? = nil) async -> Timeline<OrbitEntry> {
        let answer = await GlanceSource<OrbitGlance>.orbit.renew()
        let now = Date(), found = current(), first = entry(now: now, chosen: chosen)
        let dates = GlanceSchedule.dates(now: now, updatedAt: found?.checkedAt, limits: OrbitGlance.limits, moments: OrbitGlance.hourTurns(after: now))
        let entries = dates.map { date -> OrbitEntry in
            var state = first.state
            if case .reading(let g, _, let at) = state { state = .reading(g, age: OrbitGlance.limits.age(of: at, at: date), checkedAt: at) }
            return OrbitEntry(date: date, state: state, chosen: chosen, quiet: first.quiet)
        }
        return Timeline(entries: entries, policy: .after(GlanceSchedule.reload(now: now, active: (found?.reading.bad ?? 0) > 0, failed: answer == .failed)))
    }

    static var sample: OrbitGlance {
        let en = Locale.preferredLanguages.first?.hasPrefix("ar") != true
        let now = Int(Date().timeIntervalSince1970)
        return OrbitGlance(english: en, bad: 0, warn: 1, working: 6, total: 7, checked: now,
                           programs: [.init(id: "a", name: en ? "Example" : "مثال", tone: "warn", checked: now)]
                             + (1...6).map { .init(id: "p\($0)", name: (en ? "Program " : "برنامج ") + "\($0)", tone: "ok", checked: now) },
                           hour: now / 3600, hours: "..o..o....o..oxo..o..o.o")
    }
}

struct OrbitProvider: TimelineProvider {
    func placeholder(in context: Context) -> OrbitEntry {
        OrbitEntry(date: Date(), state: .reading(OrbitTimeline.sample, age: .fresh, checkedAt: Date()))
    }
    func getSnapshot(in context: Context, completion: @escaping (OrbitEntry) -> Void) {
        completion(OrbitTimeline.entry(preview: context.isPreview))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<OrbitEntry>) -> Void) {
        Task { completion(await OrbitTimeline.timeline()) }
    }
}

/// iOS 26 and later: the system hands the widgets their own push token; the next reading carries it to the server.
@available(iOS 26.0, *)
struct OrbitWidgetPush: WidgetPushHandler {
    func pushTokenDidChange(_ pushInfo: WidgetPushInfo, widgets: [WidgetInfo]) {
        // Like GlancePush.changed, through `renew` so a refused key takes the old names with it.
        let source = GlanceSource<OrbitGlance>.orbit
        source.vault.set(.push, text: pushInfo.token.map { String(format: "%02x", $0) }.joined())
        Task { _ = await source.renew() }
    }
}

extension WidgetConfiguration {
    func orbitPush() -> some WidgetConfiguration {
        if #available(iOS 26.0, *) { return pushHandler(OrbitWidgetPush.self) }
        return self
    }
}

private extension View {
    /// iOS 17+: containerBackground for every family (clear on the Lock Screen). iOS 16: a padded background for the Home Screen only.
    @ViewBuilder func fieldBackground(_ family: WidgetFamily, _ ink: OrbitInk) -> some View {
        let isAccessory = family == .accessoryRectangular || family == .accessoryInline || family == .accessoryCircular
        if #available(iOS 17.0, *) {
            if isAccessory { self.containerBackground(for: .widget) { Color.clear } }
            else { self.containerBackground(for: .widget) { OrbitSky(ink: ink) } }
        } else {
            if isAccessory { self } else { self.padding(14).background(OrbitSky(ink: ink)) }
        }
    }
}

/// «افحص» asks the page to check again (a read, never a write); «البرامج» opens the list.
struct OrbitWidgetButtons: View {
    let english: Bool
    let ink: OrbitInk
    var body: some View {
        HStack(spacing: 8) {
            Link(destination: OrbitLink.checkURL) { pill(english ? "Check now" : "افحص الآن", "arrow.clockwise", filled: true) }
            Link(destination: OrbitLink.url("roster")) { pill(english ? "Programs" : "البرامج", "circle.grid.2x2", filled: false) }
        }
    }
    private func pill(_ words: String, _ symbol: String, filled: Bool) -> some View {
        Label(words, systemImage: symbol).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(filled && !ink.plain ? (ink.light ? Color.white : OrbitPalette.ground) : ink.ink)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background { if filled && !ink.plain { Capsule().fill(ink.accent) } else { Capsule().strokeBorder(ink.ink.opacity(0.35), lineWidth: 1) } }
    }
}

/// The Home Screen's light or dark, and whether the system has taken the colours away (tinted, clear, StandBy at night).
private struct OrbitInked<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetFamily) private var family
    let content: (OrbitInk, WidgetFamily) -> Content
    var body: some View {
        OrbitModeReader(light: scheme == .light) { ink in content(ink, family).fieldBackground(family, ink) }
    }
}

private struct OrbitModeReader<Content: View>: View {
    @Environment(\.widgetRenderingMode) private var mode
    let light: Bool
    let content: (OrbitInk) -> Content
    var body: some View { content(OrbitInk(light: light && mode == .fullColor, plain: mode != .fullColor)) }
}

private func orbitFaceSize(_ family: WidgetFamily) -> OrbitFaceSize {
    switch family {
    case .systemMedium: return .medium
    case .systemLarge: return .large
    case .systemExtraLarge: return .extraLarge
    default: return .small
    }
}

/// «هل كل شيء يعمل؟»
struct OrbitStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitStatus", provider: OrbitProvider()) { entry in
            OrbitStatusView(entry: entry).widgetURL(entry.link)
        }
        .configurationDisplayName("المدار · Orbit")
        .description("هل كل البرامج تعمل؟ ومنذ متى رُصد التوقف. · Is everything running, and since when not.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge, .accessoryRectangular, .accessoryInline, .accessoryCircular])
        .accountCarPlayPolicy()
        .orbitPush()
    }
}

struct OrbitStatusView: View {
    let entry: OrbitEntry
    private var en: Bool { entry.state.english }

    var body: some View {
        OrbitInked { ink, family in
            Group {
                switch family {
                case .accessoryInline: inline
                case .accessoryCircular: circular
                case .accessoryRectangular: rectangular
                default:
                    let size = orbitFaceSize(family)
                    OrbitStatusFace(state: entry.state, now: entry.date, size: size, ink: ink,
                                    actions: size == .small ? nil : AnyView(OrbitWidgetButtons(english: en, ink: ink)))
                        .privacySensitive(entry.state != .signedOut)
                }
            }
            .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        }
    }

    // The Lock Screen: counts and times only, never a name.
    private var quietWords: String {
        entry.state == .signedOut ? (en ? "Open Orbit" : "افتح أوربت") : (en ? "Reading too old" : "القراءة قديمة")
    }

    @ViewBuilder private var inline: some View {
        if let g = entry.state.shown, !entry.state.old {
            Label(g.headline, systemImage: OrbitGlanceWords.symbol(g.tone)).privacySensitive()
        } else { Label(entry.state.old ? (en ? "Old reading" : "قراءة قديمة") : quietWords, systemImage: "circle.dashed") }
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            if let g = entry.state.shown, !entry.state.old, g.total > 0 {
                VStack(spacing: 0) {
                    Image(systemName: OrbitGlanceWords.symbol(g.tone)).font(.caption)
                    Text(verbatim: g.bad > 0 ? "\(g.bad)" : "\(g.working)/\(g.total)")
                        .font(.headline.monospacedDigit()).minimumScaleFactor(0.6).lineLimit(1)
                }
                .widgetAccentable()
                .privacySensitive()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: g.headline))
            } else {
                Image(systemName: "circle.dashed").font(.title3).accessibilityLabel(Text(verbatim: entry.state.old ? (en ? "Old reading" : "قراءة قديمة") : quietWords))
            }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let g = entry.state.shown {
                Label(g.headline, systemImage: OrbitGlanceWords.symbol(g.tone)).font(.headline).lineLimit(1).minimumScaleFactor(0.7).widgetAccentable().privacySensitive()
                Text(entry.state.old ? (en ? "Old reading" : "قراءة قديمة") : OrbitGlanceWords.moment(g, now: entry.date)).font(.caption).lineLimit(1)
                OrbitDayTrack(day: g.day(now: entry.date), ink: OrbitInk(light: false, plain: true), rightToLeft: !en)
                    .frame(height: 16).privacySensitive()
                    .accessibilityElement().accessibilityLabel(Text(verbatim: OrbitGlanceWords.day(g.day(now: entry.date), english: en)))
            } else {
                Text(quietWords).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// «ماذا حدث اليوم؟» (the kind stays, so a widget already on a Home Screen stays too).
@available(iOS 17.0, *)
struct OrbitQuickAccessWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitQuickAccess", provider: OrbitProvider()) { entry in
            OrbitDayView(entry: entry).widgetURL(entry.link)
        }
        .configurationDisplayName("مسار اليوم · Today")
        .description("آخر 24 ساعة: ما رُصد من توقف، والساعات بلا فحص تبقى فارغة. · The last 24 hours.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .accountCarPlayPolicy()
        .orbitPush()
    }
}

struct OrbitDayView: View {
    let entry: OrbitEntry
    var body: some View {
        OrbitInked { ink, family in
            OrbitDayFace(state: entry.state, now: entry.date, size: orbitFaceSize(family), ink: ink,
                         actions: AnyView(OrbitWidgetButtons(english: entry.state.english, ink: ink)))
                .privacySensitive(entry.state != .signedOut)
        }
    }
}

// MARK: - «برنامج محدد»

@available(iOS 17.0, *)
struct OrbitProgramChoice: AppEntity {
    var id: String
    var name: String
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "برنامج · Program"
    static let defaultQuery = OrbitProgramChoiceQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    static let automatic = OrbitProgramChoice(id: OrbitGlance.automatic, name: "تلقائي (الأحوج لنظرة) · Automatic")
}

@available(iOS 17.0, *)
struct OrbitProgramChoiceQuery: EntityQuery {
    private func all() -> [OrbitProgramChoice] {
        [.automatic] + (OrbitTimeline.current()?.reading.programs ?? []).map { OrbitProgramChoice(id: $0.id, name: $0.name) }
    }
    /// A saved choice stays chosen even when its program is gone: the widget then says so and shows the automatic one.
    func entities(for identifiers: [String]) async throws -> [OrbitProgramChoice] {
        let known = all()
        return identifiers.map { id in known.first { $0.id == id } ?? OrbitProgramChoice(id: id, name: id) }
    }
    func suggestedEntities() async throws -> [OrbitProgramChoice] { all() }
    func defaultResult() async -> OrbitProgramChoice? { .automatic }
}

@available(iOS 17.0, *)
struct OrbitProgramIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "اختر البرنامج · Choose a program"
    @Parameter(title: "البرنامج · Program") var program: OrbitProgramChoice?
}

@available(iOS 17.0, *)
struct OrbitProgramProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> OrbitEntry {
        OrbitEntry(date: Date(), state: .reading(OrbitTimeline.sample, age: .fresh, checkedAt: Date()))
    }
    func snapshot(for configuration: OrbitProgramIntent, in context: Context) async -> OrbitEntry {
        OrbitTimeline.entry(preview: context.isPreview, chosen: configuration.program?.id)
    }
    func timeline(for configuration: OrbitProgramIntent, in context: Context) async -> Timeline<OrbitEntry> {
        await OrbitTimeline.timeline(chosen: configuration.program?.id)
    }
}

@available(iOS 17.0, *)
struct OrbitProgramWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "OrbitProgram", intent: OrbitProgramIntent.self, provider: OrbitProgramProvider()) { entry in
            OrbitProgramView(entry: entry).widgetURL(OrbitLink.url("roster"))
        }
        .configurationDisplayName("برنامج محدد · One program")
        .description("حالة برنامج تختاره وآخر فحص له. · One program and its last check.")
        // Medium only: a small widget also goes to CarPlay and StandBy, and this one carries a name.
        .supportedFamilies([.systemMedium])
        .accountCarPlayPolicy()
        .orbitPush()
    }
}

struct OrbitProgramView: View {
    let entry: OrbitEntry
    var body: some View {
        OrbitInked { ink, _ in
            OrbitProgramFace(state: entry.state, now: entry.date, chosen: entry.chosen, ink: ink)
                .privacySensitive(entry.state != .signedOut)
        }
    }
}

/// For CarPlay's widget screen: one mark and one line, no names, no buttons.
@available(iOS 17.0, *)
struct OrbitCarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OrbitCar", provider: OrbitProvider()) { entry in
            OrbitCarView(entry: entry).widgetURL(entry.link)
        }
        .configurationDisplayName("أوربت في السيارة · Orbit for the car")
        .description("الكل يعمل، أو كم متوقف. · All working, or how many are down.")
        .supportedFamilies([.systemSmall])
        .orbitPush()
    }
}

struct OrbitCarView: View {
    let entry: OrbitEntry
    var body: some View {
        OrbitInked { ink, _ in OrbitCarFace(state: entry.state, ink: ink).privacySensitive(entry.state != .signedOut) }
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
