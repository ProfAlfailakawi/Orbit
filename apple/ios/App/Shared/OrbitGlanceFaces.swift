import SwiftUI

// MARK: - The widgets' faces (Home Screen and car), without WidgetKit, so the tests can draw every state

enum OrbitFaceSize: CaseIterable { case small, medium, large, extraLarge }

private struct OrbitQuiet: View {
    let state: OrbitGlanceState
    let ink: OrbitInk
    var body: some View {
        let en = state.english
        VStack(spacing: 6) {
            OrbitSystemArt(tones: [], overall: "none", ink: ink)
            Text(state == .signedOut ? OrbitGlanceWords.say("سجّل دخولك في أوربت", "Sign in to Orbit", en)
                                     : OrbitGlanceWords.say("القراءة قديمة جداً", "Reading too old", en))
                .font(.subheadline.weight(.semibold)).foregroundStyle(ink.ink)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            Text(OrbitGlanceWords.say("افتح التطبيق", "Open the app", en)).font(.caption2).foregroundStyle(ink.muted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The last line of every face: the moment the words belong to, or that they are old.
private struct OrbitFooter: View {
    let state: OrbitGlanceState
    let now: Date
    let ink: OrbitInk
    var body: some View {
        if case .reading(let g, let age, let checkedAt) = state {
            HStack(spacing: 3) {
                if age == .old { Image(systemName: "clock.arrow.circlepath") }
                Text(age == .old ? OrbitGlanceWords.stale(checkedAt, now: now, english: g.english) : OrbitGlanceWords.moment(g, now: now))
                    .lineLimit(1).minimumScaleFactor(0.7).monospacedDigit()
            }
            .font(.caption2).foregroundStyle(ink.muted)
        }
    }
}

/// «هل كل شيء يعمل؟»
struct OrbitStatusFace: View {
    let state: OrbitGlanceState
    let now: Date
    var size: OrbitFaceSize = .small
    let ink: OrbitInk
    /// Buttons, for the sizes that have them.
    var actions: AnyView? = nil

    var body: some View {
        Group {
            if let g = state.shown {
                switch size {
                case .small: small(g)
                case .medium: medium(g)
                case .large: grid(g, columns: 2, rows: 7)
                case .extraLarge: grid(g, columns: 4, rows: 7)
                }
            } else { OrbitQuiet(state: state, ink: ink) }
        }
        .environment(\.layoutDirection, state.english ? .leftToRight : .rightToLeft)
    }

    private func headline(_ g: OrbitGlance, _ font: Font) -> some View {
        Text(g.headline).font(font.weight(.bold)).foregroundStyle(ink.ink).lineLimit(2).minimumScaleFactor(0.75)
    }
    private func art(_ g: OrbitGlance) -> some View {
        OrbitSystemArt(tones: artTones(g), overall: g.tone, ink: ink).opacity(state.old ? 0.45 : 1)
    }
    /// Every program the reading names; when it names only the troubled ones, the working ones are still drawn.
    private func artTones(_ g: OrbitGlance) -> [String] {
        let named = g.programs.map(\.tone)
        let more = max(0, g.total - named.filter { $0 != "local" }.count)
        return named + Array(repeating: "ok", count: more)
    }

    private func small(_ g: OrbitGlance) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            art(g).frame(maxWidth: .infinity, maxHeight: .infinity)
            headline(g, .subheadline)
            OrbitFooter(state: state, now: now, ink: ink)
        }
    }

    private func medium(_ g: OrbitGlance) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                headline(g, .headline)
                let named = g.programs.filter { ($0.tone == "bad" || $0.tone == "warn") && !$0.name.isEmpty }
                if named.isEmpty {
                    if g.total > 0 { Text(OrbitLivePhrase.detail(working: g.working, total: g.total, english: g.english)).font(.caption).foregroundStyle(ink.muted).lineLimit(1) }
                } else {
                    ForEach(named.prefix(2), id: \.id) { p in
                        Label { Text(verbatim: p.name).foregroundStyle(ink.ink) } icon: { Image(systemName: OrbitGlanceWords.symbol(p.tone)).foregroundStyle(ink.tone(p.tone)) }
                            .font(.caption.weight(.medium)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                OrbitFooter(state: state, now: now, ink: ink)
                actions
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            art(g).frame(width: 132)
        }
    }

    /// The whole fleet: a body and its name in each cell.
    private func grid(_ g: OrbitGlance, columns: Int, rows: Int) -> some View {
        let shown = Array(g.programs.prefix(columns * rows))
        let more = g.programs.count - shown.count
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                art(g).frame(width: 86, height: 62)
                VStack(alignment: .leading, spacing: 2) {
                    headline(g, .headline)
                    OrbitFooter(state: state, now: now, ink: ink)
                }
                Spacer(minLength: 0)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: columns), alignment: .leading, spacing: 6) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, p in
                    HStack(spacing: 5) {
                        Image(systemName: OrbitGlanceWords.symbol(p.tone)).font(.caption2.weight(.bold)).foregroundStyle(ink.tone(p.tone))
                        Text(verbatim: p.name.isEmpty ? OrbitGlanceWords.tone(p.tone, english: g.english) : p.name)
                            .font(.caption).foregroundStyle(ink.ink).lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 8).strokeBorder(p.tone == "bad" ? ink.tone("bad") : ink.muted.opacity(0.2), lineWidth: 1))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: p.name + " " + OrbitGlanceWords.tone(p.tone, english: g.english)))
                }
            }
            .opacity(state.old ? 0.55 : 1)
            Spacer(minLength: 0)
            HStack {
                if more > 0 { Text(verbatim: "+\(more)").font(.caption2.monospacedDigit()).foregroundStyle(ink.muted) }
                Spacer(minLength: 0)
                actions
            }
        }
    }
}

/// «ماذا حدث اليوم؟»
struct OrbitDayFace: View {
    let state: OrbitGlanceState
    let now: Date
    var size: OrbitFaceSize = .medium
    let ink: OrbitInk
    var actions: AnyView? = nil

    var body: some View {
        Group {
            if let g = state.shown { face(g) } else { OrbitQuiet(state: state, ink: ink) }
        }
        .environment(\.layoutDirection, state.english ? .leftToRight : .rightToLeft)
    }

    @ViewBuilder private func face(_ g: OrbitGlance) -> some View {
        let en = g.english, day = g.day(now: now)
        let down = day.filter { $0 == .down }.count, looked = day.filter { $0 != .unknown }.count
        let summary = looked == 0 ? OrbitGlanceWords.say("لا فحص مسجل بعد", "No check recorded yet", en) : OrbitGlanceWords.downHours(down, english: en)
        if size == .small {
            VStack(spacing: 2) {
                ZStack {
                    OrbitDayDial(day: day, ink: ink)
                    VStack(spacing: 0) {
                        if looked == 0 { Image(systemName: "circle.dashed").font(.title3).foregroundStyle(ink.muted) }
                        else if down == 0 { Image(systemName: "checkmark").font(.title3.weight(.bold)).foregroundStyle(ink.tone("ok")) }
                        else { Text(verbatim: "\(down)").font(.title.weight(.bold).monospacedDigit()).foregroundStyle(ink.tone("bad")) }
                        Text(OrbitGlanceWords.say("24 ساعة", "24 hours", en)).font(.caption2).foregroundStyle(ink.muted)
                    }
                }
                .opacity(state.old ? 0.5 : 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: OrbitGlanceWords.day(day, english: en)))
                Text(summary).font(.caption2.weight(.semibold)).foregroundStyle(ink.ink).lineLimit(1).minimumScaleFactor(0.7)
                OrbitFooter(state: state, now: now, ink: ink)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(OrbitGlanceWords.say("مسار اليوم", "Today's path", en)).font(.caption.weight(.semibold)).foregroundStyle(ink.accent)
                    Spacer(minLength: 6)
                    OrbitFooter(state: state, now: now, ink: ink)
                }
                Text(summary).font(.headline.weight(.bold)).foregroundStyle(ink.ink).lineLimit(1).minimumScaleFactor(0.75)
                if size == .large {
                    ZStack {
                        OrbitDayDial(day: day, ink: ink)
                        OrbitSystemArt(tones: g.programs.map(\.tone), overall: g.tone, ink: ink).padding(46)
                    }
                    .frame(maxHeight: .infinity)
                    .opacity(state.old ? 0.5 : 1)
                }
                OrbitDayTrack(day: day, ink: ink, rightToLeft: !en)
                    .frame(minHeight: 30, maxHeight: 40)
                    .opacity(state.old ? 0.5 : 1)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: OrbitGlanceWords.day(day, english: en)))
                HStack {
                    Text(OrbitGlanceWords.say("قبل 24 ساعة", "24 h ago", en))
                    Spacer()
                    Text(OrbitGlanceWords.say("الفراغ: بلا فحص", "Gap: not checked", en))
                    Spacer()
                    Text(OrbitGlanceWords.say("الآن", "Now", en))
                }
                .font(.caption2).foregroundStyle(ink.muted).lineLimit(1).minimumScaleFactor(0.7)
                if size == .large { actions }
            }
        }
    }
}

/// One program the person chose: in its orbit, or out of it.
struct OrbitProgramFace: View {
    let state: OrbitGlanceState
    let now: Date
    var chosen: String? = nil
    var wide = false
    let ink: OrbitInk

    var body: some View {
        Group {
            if let g = state.shown, let p = g.program(chosen).program { face(g, p, missing: g.program(chosen).missing) }
            else { OrbitQuiet(state: state, ink: ink) }
        }
        .environment(\.layoutDirection, state.english ? .leftToRight : .rightToLeft)
    }

    private func face(_ g: OrbitGlance, _ p: OrbitGlanceProgram, missing: Bool) -> some View {
        let en = g.english
        let words = VStack(alignment: .leading, spacing: 2) {
            if !p.name.isEmpty { Text(verbatim: p.name).font(.headline.weight(.bold)).foregroundStyle(ink.ink).lineLimit(1).minimumScaleFactor(0.7) }
            Label(OrbitGlanceWords.tone(p.tone, english: en), systemImage: OrbitGlanceWords.symbol(p.tone))
                .font(.subheadline.weight(.semibold)).foregroundStyle(ink.tone(p.tone)).lineLimit(1).minimumScaleFactor(0.8)
            Text(state.old ? stale(en) : OrbitGlanceWords.checked(p.checked, now: now, english: en))
                .font(.caption2).foregroundStyle(ink.muted).lineLimit(1).minimumScaleFactor(0.7)
            if missing { Text(OrbitGlanceWords.say("اختيارك غير موجود، هذا تلقائي", "Choice gone, automatic", en)).font(.caption2).foregroundStyle(ink.muted).lineLimit(2).minimumScaleFactor(0.8) }
        }
        let art = OrbitSystemArt(tones: [p.tone], overall: p.tone, ink: ink).opacity(state.old ? 0.45 : 1)
        return Group {
            if wide {
                HStack(spacing: 8) { words.frame(maxWidth: .infinity, alignment: .leading); art.frame(width: 140) }
            } else {
                VStack(alignment: .leading, spacing: 2) { art.frame(maxHeight: .infinity); words }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private func stale(_ en: Bool) -> String {
        if case .reading(_, _, let at) = state { return OrbitGlanceWords.stale(at, now: now, english: en) }
        return ""
    }
}

/// The car: one big mark and one line. No names, no button.
struct OrbitCarFace: View {
    let state: OrbitGlanceState
    let ink: OrbitInk

    var body: some View {
        VStack(spacing: 0) {
            if let g = state.shown {
                let words = OrbitGlanceWords.car(g)
                Text(verbatim: words.big).font(.system(size: 54, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(ink.tone(g.tone)).lineLimit(1).minimumScaleFactor(0.5)
                Text(state.old ? OrbitGlanceWords.say("قراءة قديمة", "Old reading", g.english) : words.line)
                    .font(.title3.weight(.semibold)).foregroundStyle(ink.ink).lineLimit(1).minimumScaleFactor(0.6)
            } else {
                Image(systemName: "circle.dashed").font(.system(size: 40)).foregroundStyle(ink.muted)
                Text(OrbitGlanceWords.say("افتح أوربت", "Open Orbit", state.english)).font(.headline).foregroundStyle(ink.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.layoutDirection, state.english ? .leftToRight : .rightToLeft)
    }
}
