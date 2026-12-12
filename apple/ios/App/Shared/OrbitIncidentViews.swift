import SwiftUI

// MARK: - The incident card's views (Lock Screen, Dynamic Island pieces, Watch Smart Stack and CarPlay)
//
// Moved here, unchanged in look and wording, from OrbitWidgets.swift so that the widget extension and the unit tests' gallery draw
// the very same views (apple/NativeTests, OrbitLiveGalleryTests). The widget supplies the real buttons (App Intents); the
// gallery supplies their look. Counts and times only; the one program's name only in the expanded island. See apple/LIVE_ACTIVITY.md.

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
    /// `.peak` for the one moment of the «رجع يعمل» bounce (OrbitCelebration), `.rest` always otherwise.
    @Environment(\.liveCelebrationPhase) private var celebration
    var body: some View {
        let share = state.total > 0 ? Double(state.working) / Double(state.total) : 0
        let down = stale ? OrbitPalette.muted : OrbitPalette.bad
        ZStack {
            Circle().stroke(down.opacity(0.35), lineWidth: 5)
            Circle().trim(from: 0, to: share).stroke(LiveDim.color(stale ? OrbitPalette.muted : OrbitPalette.ok, dim), style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            if state.recovered {
                Image(systemName: "checkmark").font(.headline.weight(.bold)).foregroundStyle(OrbitPalette.ok)
                    .scaleEffect(celebration == .peak ? 1.3 : 1)
            }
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
struct OrbitIncidentLockScreen<Actions: View>: View {
    let state: OrbitIncidentState
    let stale: Bool
    /// The card's buttons (the widget passes the real ones; the gallery passes their look). Never drawn once recovered.
    let actions: Actions
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.isLuminanceReduced) private var dim

    init(state: OrbitIncidentState, stale: Bool, @ViewBuilder actions: () -> Actions) {
        self.state = state
        self.stale = stale
        self.actions = actions()
    }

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
            if !state.recovered { actions }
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

// MARK: Dynamic Island pieces (the widget wraps them in its regions and links; the gallery composes the same pieces)

/// The mark in the compact leading and the minimal island: tone and symbol from the one look.
@available(iOS 16.1, *)
struct OrbitIslandSymbol: View {
    let state: OrbitIncidentState
    let stale: Bool
    var body: some View {
        let look = OrbitIncidentLook(state: state, stale: stale && !state.recovered)
        Image(systemName: look.symbol).foregroundStyle(OrbitPalette.tone(look.tone))
            .accessibilityLabel(OrbitLivePhrase.spoken(state, stale: stale && !state.recovered, withName: false))
    }
}

/// The one number on the compact trailing side: programs down, or a check once everything is back.
@available(iOS 16.1, *)
struct OrbitIslandCount: View {
    let state: OrbitIncidentState
    let stale: Bool
    var body: some View {
        let look = OrbitIncidentLook(state: state, stale: stale && !state.recovered)
        Text(verbatim: state.recovered ? "\u{2713}" : String(state.bad)).font(.system(.caption, design: .rounded).weight(.bold))
            .foregroundStyle(OrbitPalette.tone(look.tone)).liveNumeric()
            .accessibilityLabel(OrbitLivePhrase.headline(bad: state.bad, recovered: state.recovered, english: state.english))
    }
}

/// The expanded island's trailing time, in the incident's tone.
@available(iOS 16.1, *)
struct OrbitIslandSince: View {
    let state: OrbitIncidentState
    let stale: Bool
    var body: some View {
        let look = OrbitIncidentLook(state: state, stale: stale && !state.recovered)
        OrbitSince(state: state).font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
            .foregroundStyle(OrbitPalette.tone(look.tone))
    }
}

/// The expanded island's centre: the headline, and the one program's name when the device may show it.
@available(iOS 16.1, *)
struct OrbitIslandCenter: View {
    let state: OrbitIncidentState
    let stale: Bool
    let name: String?
    var body: some View {
        let look = OrbitIncidentLook(state: state, stale: stale && !state.recovered)
        VStack(spacing: 1) {
            Text(OrbitLivePhrase.headline(bad: state.bad, recovered: state.recovered, english: state.english))
                .font(.headline).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
                .contentTransition(.numericText())
            if let name { OrbitIslandName(name: name, tone: OrbitPalette.tone(look.tone)) }
        }
        .liveDirection(english: state.english)
        .liveTypeCap()
        .liveSpoken(OrbitLivePhrase.spoken(state, stale: stale && !state.recovered, withName: name != nil))
    }
}

/// The expanded island's bottom: the bar, one line of counts (or «old reading»), and the buttons.
@available(iOS 16.1, *)
struct OrbitIslandBottom<Actions: View>: View {
    let state: OrbitIncidentState
    let stale: Bool
    let actions: Actions
    init(state: OrbitIncidentState, stale: Bool, @ViewBuilder actions: () -> Actions) {
        self.state = state
        self.stale = stale
        self.actions = actions()
    }
    var body: some View {
        VStack(spacing: 6) {
            OrbitBar(state: state)
            Text(stale && !state.recovered ? (state.english ? "Old reading" : "قراءة قديمة") : OrbitLivePhrase.second(state))
                .font(.caption.weight(.medium)).foregroundStyle(stale && !state.recovered ? OrbitPalette.warn : OrbitPalette.muted)
                .lineLimit(1).minimumScaleFactor(0.8).liveNumeric()
            if !state.recovered { actions }
        }
        .liveDirection(english: state.english)
        .liveTypeCap()
    }
}

// MARK: The card's two buttons: their look (the widget wraps each label in a real App Intent button; the gallery draws the label)

@available(iOS 16.1, *)
struct OrbitActionLabel: View {
    enum Role { case check, hide }
    let role: Role
    let english: Bool
    @Environment(\.isLuminanceReduced) private var dim
    private func say(_ ar: String, _ e: String) -> String { english ? e : ar }
    var body: some View {
        Label(role == .check ? say("افحص الآن", "Check now") : say("أخفِ", "Hide"), systemImage: role == .check ? "arrow.clockwise" : "eye.slash")
            .font(.caption.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
            .background(LiveDim.background(role == .check ? OrbitPalette.indigo : OrbitPalette.card, dim), in: Capsule())
            .foregroundStyle(role == .check ? OrbitPalette.ink : OrbitPalette.muted)
    }
}

@available(iOS 16.1, *)
struct OrbitActionRow<Check: View, Hide: View>: View {
    let english: Bool
    let check: Check
    let hide: Hide
    init(english: Bool, @ViewBuilder check: () -> Check, @ViewBuilder hide: () -> Hide) {
        self.english = english
        self.check = check()
        self.hide = hide()
    }
    var body: some View {
        HStack(spacing: 8) { check; hide }
            .lineLimit(1).minimumScaleFactor(0.8)
            .environment(\.layoutDirection, english ? .leftToRight : .rightToLeft)
    }
}
