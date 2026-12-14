import SwiftUI

// MARK: - One screen (level «ب»), the crown scrolls it
//
// The hero is one word and one number: «كل البرامج تعمل», or the count of programs down with its dot. Under it, only when
// there is something to say: the names of the programs down or needing a look, since when, «X من Y تعمل», when the server last
// checked, and two buttons that hand the iPhone a screen («افحص الآن», «برامجك»). Nothing redraws each second.

struct OrbitRootView: View {
    @ObservedObject private var receiver = WatchReceiver.shared
    @ObservedObject private var handoff = OrbitWristHandoff.shared
    @Environment(\.scenePhase) private var scenePhase
    private let text = OrbitWristText.current

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                StatusPage(snapshot: receiver.snapshot, now: context.date, text: text)
            }
        }
        .containerBackground(OrbitWristStyle.field, for: .navigation)
        .tint(OrbitWristStyle.focus)
        .watchKitTheme(OrbitWristStyle.theme)
        .watchLanguage(arabic: text.arabic)
        .userActivity(OrbitWristHandoff.activityType, isActive: handoff.route != nil) { activity in
            activity.isEligibleForHandoff = true
            activity.userInfo = [WatchHandoff.routeKey: handoff.route ?? ""]
            activity.title = text.openOnPhone
        }
        .onAppear { receiver.ask(); Task { await OrbitWristHaptics.shared.runDue() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { receiver.ask(); Task { await OrbitWristHaptics.shared.runDue() } }
        }
        .onChange(of: receiver.snapshot) { _, _ in Task { await OrbitWristHaptics.shared.runDue() } }
    }
}

private struct StatusPage: View {
    let snapshot: WatchSnapshot?
    let now: Date
    let text: OrbitWristText
    @ObservedObject private var handoff = OrbitWristHandoff.shared
    @Environment(\.watchKitTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                switch OrbitWrist.face(snapshot, at: now) {
                case .reading(let r):
                    HeroCard(reading: r, now: now, text: text, zone: snapshot?.timeZone ?? .current)
                    if !r.down.isEmpty { NameList(title: text.downTitle, names: r.down, level: .bad) }
                    if !r.slow.isEmpty { NameList(title: text.slowTitle, names: r.slow, level: .warn) }
                    if r.level != .ok, r.level != .none, r.down.isEmpty, r.slow.isEmpty {
                        Text(text.namesHidden).font(.caption2).foregroundStyle(.secondary)
                    }
                    actions(level: r.level)
                    if let s = snapshot { WatchKitUpdatedLine(readAt: s.readAt, now: now, zone: s.timeZone, words: text.kit) }
                case .state(let day):
                    if let lines = text.card(for: day, now: now, zone: snapshot?.timeZone ?? .current) {
                        WatchKitStateCard(symbol: OrbitWristStyle.symbol(for: day), lines: lines)
                    }
                }
                WatchKitQuietHoursLink(arabic: text.kit.arabic)
            }
            .padding(.horizontal, 2)
        }
        .navigationTitle(text.appName)
    }

    @ViewBuilder
    private func actions(level: OrbitLevel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { handoff.offer("check") } label: { Label(text.checkOnPhone, systemImage: "arrow.clockwise") }
                .tint(theme.accent)
            if level == .bad || level == .warn {
                Button { handoff.offer("roster") } label: { Label(text.programsOnPhone, systemImage: "iphone") }
            }
            if handoff.route != nil {
                Text(text.handoffHint).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// The one hero: the dot, the count (or a check mark), the headline, then the quiet lines.
private struct HeroCard: View {
    let reading: OrbitWristNow
    let now: Date
    let text: OrbitWristText
    let zone: TimeZone
    @Environment(\.isLuminanceReduced) private var dimmed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.watchKitTheme) private var theme
    @State private var doneMoment = false

    private var tone: Color { reading.recovered ? OrbitWristStyle.ok : OrbitWristStyle.color(reading.level) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: reading.recovered ? "checkmark.circle.fill" : OrbitWristStyle.symbol(reading.level))
                    .font(.title2)
                    .foregroundStyle(tone)
                    .scaleEffect(doneMoment ? 1.25 : 1)
                    .accessibilityHidden(true)
                if reading.level == .bad, !reading.recovered {
                    Text(verbatim: String(reading.facts.bad))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold).monospacedDigit())
                        .foregroundStyle(tone)
                        .clockDirection()
                }
                Spacer(minLength: 0)
            }
            Text(text.headline(reading))
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            if reading.facts.total > 0 {
                Text(text.working(reading.facts.working, of: reading.facts.total)).font(.footnote).foregroundStyle(.secondary)
            }
            if reading.level == .bad, let since = reading.facts.downSince {
                Text(verbatim: "\(text.sinceSeen) · \(text.span(now.timeIntervalSince(since)))").font(.footnote).foregroundStyle(theme.highlight)
            }
            if let c = reading.facts.checkedAt {
                Text(text.checked(text.clock(c, zone: zone))).font(.caption2).foregroundStyle(.secondary)
            }
            if reading.old {
                Text(text.oldReading).font(.caption2.weight(.semibold)).foregroundStyle(theme.near)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.card) }
        .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(tone.opacity(0.45), lineWidth: 1) }
        .accessibilityElement(children: .combine)
        .onAppear(perform: playDoneMoment)
    }

    /// A short visual «تم» once when everything is back: no sound, not under Reduce Motion or on the dimmed Always-On screen.
    private func playDoneMoment() {
        guard reading.recovered, !reduceMotion, !dimmed else { return }
        withAnimation(.spring(duration: 0.35)) { doneMoment = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            withAnimation(.easeOut(duration: 0.4)) { doneMoment = false }
        }
    }
}

/// Program names, the operator's own (never a person, a link or an error text). At most a handful shown; the rest counted.
private struct NameList: View {
    let title: String
    let names: [String]
    let level: OrbitLevel
    private let shown = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(names.prefix(shown).enumerated()), id: \.offset) { _, name in
                HStack(spacing: 6) {
                    Circle().fill(OrbitWristStyle.color(level)).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(name).font(.footnote).lineLimit(2)
                    Spacer(minLength: 0)
                }
            }
            if names.count > shown {
                Text(OrbitWristText.current.more(names.count - shown)).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
