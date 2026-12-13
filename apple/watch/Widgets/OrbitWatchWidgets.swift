import RelevanceKit
import SwiftUI
import WidgetKit

// MARK: - Complications and the Smart Stack
//
// Both widgets read the reading the watch app keeps in the shared keychain item (WatchVault): no network, no App Group.
// The face says one thing: a dot (running, warning, down) and, when something is down, how many. The Smart Stack card rises
// while an incident is open and for half an hour after everything is back. Program names never appear on a face.

@main
struct OrbitWatchWidgets: WidgetBundle {
    var body: some Widget {
        OrbitFaceComplication()
        OrbitStackWidget()
    }
}

struct OrbitEntry: TimelineEntry {
    let date: Date
    let snapshot: WatchSnapshot?
    let relevance: TimelineEntryRelevance?
}

struct OrbitProvider: TimelineProvider {
    private var sample: WatchSnapshot? { OrbitWristSample.snapshot("down", at: Date(), arabic: OrbitWristText.current.arabic) }

    func placeholder(in context: Context) -> OrbitEntry {
        OrbitEntry(date: Date(), snapshot: sample, relevance: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (OrbitEntry) -> Void) {
        let kept = WatchVault.read()
        completion(OrbitEntry(date: Date(), snapshot: context.isPreview && kept == nil ? sample : kept, relevance: nil))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<OrbitEntry>) -> Void) {
        let now = Date()
        guard let s = WatchVault.read() else {
            completion(Timeline(entries: [OrbitEntry(date: now, snapshot: nil, relevance: nil)], policy: .never))
            return
        }
        let entries = OrbitWrist.timelineDates(s, from: now).map { date in
            OrbitEntry(date: date, snapshot: s, relevance: TimelineEntryRelevance(score: OrbitWrist.relevance(s, at: date)))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    func relevance() async -> WidgetRelevance<Void> {
        // An outage is not a scheduled event, so the plain date span is used on every watchOS (the reference app's
        // `.scheduled` kind on watchOS 26 describes calendar items).
        WidgetRelevance(OrbitWrist.relevantSpans(WatchVault.read(), from: Date()).map { span in
            WidgetRelevanceAttribute(context: .date(from: span.start, to: span.end))
        })
    }
}

struct OrbitFaceComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: OrbitWristKinds.face, provider: OrbitProvider()) { entry in
            FaceView(entry: entry)
        }
        .configurationDisplayName(OrbitWristText.current.faceName)
        .description(OrbitWristText.current.faceDescription)
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct OrbitStackWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: OrbitWristKinds.stack, provider: OrbitProvider()) { entry in
            StackView(entry: entry)
        }
        .configurationDisplayName(OrbitWristText.current.stackName)
        .description(OrbitWristText.current.stackDescription)
        .supportedFamilies([.accessoryRectangular])
    }
}

// MARK: - What an entry says

private struct Glance {
    let face: OrbitFace
    let snapshot: WatchSnapshot?
    let date: Date
    let text = OrbitWristText.current

    init(_ entry: OrbitEntry) {
        face = OrbitWrist.face(entry.snapshot, at: entry.date)
        snapshot = entry.snapshot
        date = entry.date
    }

    var reading: OrbitWristNow? { if case .reading(let r) = face { return r }; return nil }

    var level: OrbitLevel { reading.map { $0.recovered ? .ok : $0.level } ?? .none }

    var symbol: String {
        switch face {
        case .reading(let r): return r.recovered ? "checkmark.circle.fill" : OrbitWristStyle.symbol(r.level)
        case .state(let day): return OrbitWristStyle.symbol(for: day)
        }
    }

    var tone: Color { reading == nil ? OrbitWristStyle.muted : OrbitWristStyle.color(level) }

    /// The one line a face may carry: «برنامجان متوقفان», «كل البرامج تعمل», or the state's short line.
    var line: String {
        switch face {
        case .reading(let r): return text.headline(r)
        case .state(let day): return text.shortLine(for: day)
        }
    }

    /// A big short value for the circle and the corner: the number down; nothing when all is well.
    var number: String? {
        guard let r = reading, r.level == .bad, !r.recovered else { return nil }
        return WatchWaiting.shown(r.facts.bad)
    }

    /// «6 من 9 تعمل», or «قراءة قديمة», or the last update of a reading too old to show.
    var second: String? {
        switch face {
        case .reading(let r):
            if r.old { return text.oldReading }
            return r.facts.total > 0 ? text.working(r.facts.working, of: r.facts.total) : nil
        case .state(.stale(let read)):
            return text.lastUpdate(text.kit.when(read, now: date, zone: snapshot?.timeZone ?? .current))
        default: return nil
        }
    }
}

struct FaceView: View {
    let entry: OrbitEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let g = Glance(entry)
        content(g)
            .watchLanguage(arabic: g.text.arabic)
            .containerBackground(for: .widget) { OrbitWristStyle.field }
    }

    @ViewBuilder
    private func content(_ g: Glance) -> some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: g.symbol).font(.system(size: g.number == nil ? 20 : 11)).foregroundStyle(g.tone).widgetAccentable()
                    if let n = g.number {
                        Text(verbatim: n).font(.system(.body, design: .rounded).weight(.semibold).monospacedDigit())
                            .minimumScaleFactor(0.6).lineLimit(1)
                    }
                }
            }
        case .accessoryCorner:
            Image(systemName: g.symbol)
                .font(.title3)
                .foregroundStyle(g.tone)
                .widgetAccentable()
                .widgetLabel { Text(g.number.map { "\($0) · \(g.text.levelWord(g.level))" } ?? g.line) }
        case .accessoryInline:
            Text(g.line)
        default:
            RectLines(g: g)
        }
    }
}

struct StackView: View {
    let entry: OrbitEntry

    var body: some View {
        let g = Glance(entry)
        RectLines(g: g)
            .watchLanguage(arabic: g.text.arabic)
            .containerBackground(for: .widget) { OrbitWristStyle.field }
    }
}

/// Three lines: the app with its dot, the headline, and the counts (or how old the reading is). Since when, on an incident.
private struct RectLines: View {
    let g: Glance

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(g.text.appName, systemImage: g.symbol)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(g.tone)
                .widgetAccentable()
                .lineLimit(1)
            Text(g.line).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
            if let r = g.reading, r.level == .bad, !r.recovered, !r.old, let since = r.facts.downSince {
                // The system's own count, from the first sighting upward: it never sits at 0:00.
                HStack(spacing: 4) {
                    Text(g.text.sinceSeen).font(.caption2).foregroundStyle(.secondary)
                    Text(timerInterval: since...since.addingTimeInterval(OrbitWrist.trustFor), countsDown: false)
                        .font(.caption2).monospacedDigit().foregroundStyle(g.tone).clockDirection().fixedSize()
                }
            } else if let second = g.second {
                Text(second).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
