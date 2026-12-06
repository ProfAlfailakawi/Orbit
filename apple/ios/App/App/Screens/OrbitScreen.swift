import SwiftUI

// MARK: - «المدار»: the summary, the orbit and the selected program

struct OrbitScreen: View {
    @ObservedObject private var native = OrbitNative.shared
    @Environment(\.oEnglish) private var en
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedId: String?
    @State private var copied: String?
    @State private var copyTask: Task<Void, Never>?

    var body: some View {
        OStack {
            content
                .background(Color.clear)
                .navigationTitle(ot("المدار", "Orbit"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    OMenu(destination: "orbit") { Task { await native.perform(.refresh) } }
                }
        }
        .task { native.pull(force: false) }
    }

    @ViewBuilder
    private var content: some View {
        switch native.resource.state {
        case .idle, .loading:
            ScrollView { OSkeleton().oReadable() }.scrollDisabled(true)
        case .failed(let error):
            ScrollView { OErrorState(cause: cause(for: error), retry: { native.pull() }) }
        case .loaded(let d, let stale, let savedAt):
            VStack(spacing: 0) {
                if stale { KitStaleBanner(savedAt: savedAt, reason: native.resource.staleReason, retry: { native.pull() }) }
                if !d.loaded, let err = d.stateError {
                    ScrollView { OErrorState(cause: err == .offline ? .offline : .server(d.stateErrorStatus), retry: { Task { await native.perform(.refresh) } }) }
                } else if !d.loaded {
                    ScrollView { OSkeleton().oReadable() }.scrollDisabled(true)
                } else {
                    main(d)
                }
            }
        }
    }

    private func cause(for error: KitError) -> OErrorState.Cause {
        if error == .offline { return .offline }
        return .page(error.message)
    }

    // MARK: Main

    private func main(_ d: OData) -> some View {
        let selected = d.rows.first { $0.id == selectedId }
        return ScrollView {
            GeometryReader { _ in Color.clear }.frame(height: 0)
            VStack(spacing: KitTheme.Space.l) {
                OBanners(data: d)
                if d.rows.isEmpty {
                    OEmptyState(symbol: "circle.dotted.circle", title: ot("لا توجد برامج بعد", "No programs yet"),
                                message: ot("أضف أول برنامج من «برامجك» وسيبدأ أوربت مراقبته.", "Add your first program from “Programs” and Orbit starts watching it."),
                                actionTitle: ot("إضافة برنامج", "Add a program")) { native.requestAdd() }
                } else {
                    layout(d, selected: selected)
                }
                if let sel = selected { OExplanationCard(id: sel.id) }
                footer
            }
            .padding(.horizontal, KitTheme.Space.l).padding(.vertical, KitTheme.Space.m)
            .oReadable(1100)
        }
        .refreshable { await native.perform(.refresh) }
        .onChange(of: d.rows.map(\.id)) { ids in if let s = selectedId, !ids.contains(s) { selectedId = nil } }
    }

    /// One column on a phone; the hero and the orbit side by side once there is room (iPad, Mac, Duo open).
    @ViewBuilder
    private func layout(_ d: OData, selected: ORow?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: KitTheme.Space.l) {
                hero(d, selected: selected).frame(maxWidth: .infinity)
                OrbitDiagram(rows: d.rows, working: d.working, total: d.verifiable.count, selectedId: $selectedId)
                    .frame(width: 400, height: 400)
            }
            .frame(minWidth: 780)
            VStack(spacing: KitTheme.Space.l) {
                hero(d, selected: selected)
                OrbitDiagram(rows: d.rows, working: d.working, total: d.verifiable.count, selectedId: $selectedId)
                    .frame(maxWidth: 440).aspectRatio(1, contentMode: .fit).frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Hero

    private func hero(_ d: OData, selected: ORow?) -> some View {
        OHero(tone: d.summary.overall) {
            VStack(alignment: .leading, spacing: 12) {
                if let selected { detail(selected) } else {
                    Label(ot("اضغط أي قمر لترى اسمه ومشكلته", "Tap any satellite to see its name and its problem"), systemImage: "hand.tap")
                        .font(.footnote).foregroundStyle(OColor.heroMuted)
                }
                Text(d.summary.headline).font(.system(.title, design: .rounded).weight(.bold)).foregroundStyle(OColor.heroInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let r = d.summary.reason, !r.isEmpty {
                    Text(ot("السبب: ", "Cause: ") + r).font(.subheadline).foregroundStyle(OColor.heroMuted).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    PulseDot(tone: d.summary.overall)
                    Text(OPhrase.lastCheck(at: d.lastCheckAt, now: native.now.timeIntervalSince1970 * 1000, english: en)).font(.footnote).foregroundStyle(OColor.heroMuted)
                    if d.syncing { ProgressView().controlSize(.mini).tint(OColor.heroMuted) }
                }
                .accessibilityElement(children: .combine)
                if !d.rows.isEmpty { tally(d) }
                if let label = d.summary.buttonLabel { copyAllButton(label: label) }
                if d.tokenMissing {
                    Text(ot("لم يُضبط توكن GitHub على الخادم، لذلك لا تُقرأ المستودعات الخاصة.", "The GitHub token is not set on the server, so private repositories are not read."))
                        .font(.footnote).foregroundStyle(OColor.hero(.warn)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func tally(_ d: OData) -> some View {
        let tones: [OTone] = [.ok, .bad, .warn, .local].filter { d.count($0) > 0 }
        return OAdaptiveRow(spacing: 8) {
            ForEach(tones, id: \.self) { t in
                OStatTile(tone: t, value: d.count(t), caption: tallyLabel(t))
            }
        }
        .accessibilityLabel(ot("ملخص الحالة", "Status summary"))
    }

    private func tallyLabel(_ t: OTone) -> String {
        switch t {
        case .ok: return ot("تعمل", "Working")
        case .bad: return ot("مشاكل", "Problems")
        case .warn: return ot("تنبيهات", "Alerts")
        case .local: return ot("محلية", "Local")
        }
    }

    private func copyAllButton(label: String) -> some View {
        let done = copied == "all"
        let busy = native.isBusy("copy-all")
        return Button { copy("all") } label: {
            Label(done ? ot("نُسخ — الصقه في كلود", "Copied — paste it into Claude") : label, systemImage: done ? "checkmark" : "doc.on.doc")
                .font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).tint(done ? OColor.edgeDeep(.ok) : KitTheme.brand).controlSize(.large)
        .disabled(busy)
        .accessibilityHint(ot("ينسخ نصًّا جاهزًا للصقه في كلود", "Copies a ready text to paste into Claude"))
    }

    private func copy(_ scope: String) {
        Task {
            let ok = await native.copy(scope: scope)
            if ok {
                withAnimation(reduceMotion ? nil : KitMotion.spring) { copied = scope }
                copyTask?.cancel()
                copyTask = Task { try? await Task.sleep(nanoseconds: 2_500_000_000); if !Task.isCancelled { withAnimation(reduceMotion ? nil : KitMotion.spring) { copied = nil } } }
            } else if !native.isBusy("copy-" + scope) {
                native.show(OToast(message: ot("تعذّر النسخ الآن، حاول بعد قليل.", "Could not copy right now, try again shortly."), tone: .problem))
            }
        }
    }

    // MARK: Selected program

    private func detail(_ row: ORow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    OAvatarView(row: row, size: 44)
                    OFlag(tone: row.tone, size: 18).offset(x: 4, y: 4)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: oIso(row.name)).font(.headline).foregroundStyle(OColor.heroInk).lineLimit(1)
                    Text(row.text).font(.footnote).foregroundStyle(OColor.hero(row.tone)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button { withAnimation(reduceMotion ? nil : KitMotion.quick) { selectedId = nil; native.clearExplanation(row.id) } } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(OColor.heroMuted)
                }
                .buttonStyle(.plain).accessibilityLabel(ot("إغلاق", "Close")).frame(minWidth: 44, minHeight: 44)
            }
            if row.needsCopy { detailActions(row) }
        }
        .transition(.opacity)
        .accessibilityElement(children: .contain)
    }

    private func detailActions(_ row: ORow) -> some View {
        let explaining: Bool = { if case .loading = native.explanations[row.id] { return true }; return false }()
        let done = copied == row.id
        return HStack(spacing: 8) {
            Button { Task { await native.explain(row.id) } } label: { Label(ot("اشرح", "Explain"), systemImage: "sparkles").font(.subheadline.weight(.semibold)) }
                .buttonStyle(.bordered).tint(OColor.hero(.ok)).disabled(explaining)
                .accessibilityLabel(ot("اشرح مشكلة: ", "Explain the problem of: ") + row.name)
            Button { copy(row.id) } label: { Label(done ? ot("نُسخ", "Copied") : ot("انسخ", "Copy"), systemImage: done ? "checkmark" : "doc.on.doc").font(.subheadline.weight(.semibold)) }
                .buttonStyle(.borderedProminent).tint(done ? OColor.edgeDeep(.ok) : KitTheme.brand)
                .accessibilityLabel(ot("انسخ مشكلة: ", "Copy the problem of: ") + row.name)
        }
        .controlSize(.regular)
    }

    private var footer: some View {
        Label(ot("أوربت يراقب ويقترح فقط، ولا يعدّل برامجك.", "Orbit only watches and suggests; it never edits your programs."), systemImage: "eye")
            .font(.footnote).foregroundStyle(KitTheme.textSecondary).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity).padding(.vertical, 8)
    }
}

extension OrbitNative {
    /// «إضافة برنامج» from the orbit's empty state: the roster opens its form.
    func requestAdd() {
        addRequested = true
        ShellModel.shared.openDestination("roster")
        ShellModel.shared.open("roster")
    }
}

/// The soft pulse beside «آخر فحص» (a still dot with Reduce Motion).
struct PulseDot: View {
    let tone: OTone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var out = false
    var body: some View {
        ZStack {
            Circle().fill(OColor.hero(tone).opacity(0.35)).frame(width: 8, height: 8).scaleEffect(out ? 2.4 : 1).opacity(out ? 0 : 0.8)
            Circle().fill(OColor.hero(tone)).frame(width: 8, height: 8)
        }
        .frame(width: 16, height: 16)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 2.2).repeatForever(autoreverses: false)) { out = true }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The orbit itself

/// The programs as satellites on two slow rings around a core that counts the working ones. Problems sit on the inner ring, nearest the core.
/// The geometry is the web's (`Orbit` in Dashboard.tsx); the motion is very slow, and absent with Reduce Motion.
struct OrbitDiagram: View {
    let rows: [ORow]
    let working: Int
    let total: Int
    @Binding var selectedId: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.oEnglish) private var en
    @State private var breathe = false

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            let inner = rows.count > 4 ? Int((Double(rows.count) * 0.36).rounded()) : 0
            let active = rows.first { $0.id == selectedId }
            ZStack {
                art(s)
                core(s, active: active)
                    .position(x: s / 2, y: s / 2)
                TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { ctx in
                    let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                    ZStack {
                        ring(Array(rows[inner...]), radius: 0.435 * s, phase: 0, rate: 360.0 / 96.0, t: t, s: s)
                        ring(Array(rows[..<inner]), radius: 0.275 * s, phase: 24, rate: -360.0 / 64.0, t: t, s: s)
                    }
                }
            }
            .frame(width: s, height: s)
            .position(x: g.size.width / 2, y: g.size.height / 2)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(reduceMotion ? nil : KitMotion.quick) { selectedId = nil } }
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) { breathe = true }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ot("برامجك", "Your programs"))
    }

    private func art(_ s: CGFloat) -> some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [OColor.mint.opacity(scheme == .dark ? 0.26 : 0.18), OColor.mint.opacity(0.06), .clear], center: .center, startRadius: 0, endRadius: s * 0.5))
                .scaleEffect(breathe ? 1.04 : 0.97)
            Circle().strokeBorder(OColor.mint.opacity(scheme == .dark ? 0.32 : 0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 6])).frame(width: 0.87 * s, height: 0.87 * s)
            Circle().strokeBorder(OColor.mint.opacity(scheme == .dark ? 0.30 : 0.42), lineWidth: 1).frame(width: 0.55 * s, height: 0.55 * s)
                .shadow(color: OColor.mint.opacity(0.12), radius: 14)
            Circle().stroke(OColor.mint.opacity(0.10), lineWidth: s * 0.022).frame(width: 0.412 * s, height: 0.412 * s)
            let frac = total > 0 ? Double(working) / Double(total) : 0
            Circle().trim(from: 0, to: max(0.002, frac))
                .stroke(OColor.hero(.ok), style: StrokeStyle(lineWidth: s * 0.022, lineCap: .round))
                .rotationEffect(.degrees(-90)).frame(width: 0.412 * s, height: 0.412 * s)
                .animation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.85), value: frac)
        }
        .frame(width: s, height: s)
        .accessibilityHidden(true)
    }

    private func core(_ s: CGFloat, active: ORow?) -> some View {
        let d = 0.344 * s
        return ZStack {
            Circle().fill(LinearGradient(colors: [Color(kitHex: "#2B6A69"), Color(kitHex: "#133D49"), Color(kitHex: "#142C40")], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
                .shadow(color: Color(kitHex: "#133D49").opacity(0.5), radius: 14, y: 6)
            VStack(spacing: 2) {
                if let a = active {
                    Text(verbatim: oIso(a.name)).font(.system(size: d * 0.16, weight: .bold, design: .rounded)).foregroundStyle(Color(kitHex: "#F2FBF8")).lineLimit(1).minimumScaleFactor(0.6)
                    Text(a.text).font(.system(size: d * 0.11)).foregroundStyle(Color(kitHex: "#D3EAF5")).lineLimit(3).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                } else {
                    Text("ORBIT ONE").font(.system(size: d * 0.085, weight: .semibold)).tracking(1.2).foregroundStyle(Color(kitHex: "#86EDC9"))
                    Text(verbatim: total > 0 ? String(working) : "—").font(.system(size: d * 0.36, weight: .bold, design: .rounded)).foregroundStyle(.white).monospacedDigit().contentTransition(.numericText())
                    Text(total > 0 ? (working == total ? ot("كلها تعمل، كل شيء بخير", "All working, all is well") : ot("تعمل من \(total)", "working of \(total)")) : ot("لا برامج", "No programs"))
                        .font(.system(size: d * 0.1)).foregroundStyle(Color(kitHex: "#D3EAF5")).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
                }
            }
            .padding(d * 0.12)
        }
        .frame(width: d, height: d)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(total > 0 ? ot("تعمل \(working) من \(total)", "\(working) of \(total) working") : ot("لا برامج", "No programs"))
    }

    private func ring(_ items: [ORow], radius: CGFloat, phase: Double, rate: Double, t: TimeInterval, s: CGFloat) -> some View {
        let size = max(36, s * 0.115)
        return ZStack {
            ForEach(Array(items.enumerated()), id: \.element.id) { k, row in
                let deg = -90 + (360.0 / Double(max(items.count, 1))) * Double(k) + phase + rate * t
                let a = deg * .pi / 180
                Satellite(row: row, size: size, selected: selectedId == row.id) {
                    withAnimation(reduceMotion ? nil : KitMotion.spring) { selectedId = selectedId == row.id ? nil : row.id }
                    KitHaptics.select()
                }
                .position(x: s / 2 + radius * CGFloat(cos(a)), y: s / 2 + radius * CGFloat(sin(a)))
            }
        }
        .frame(width: s, height: s)
    }
}

private struct Satellite: View {
    let row: ORow
    let size: CGFloat
    let selected: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bob = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .bottomTrailing) {
                OAvatarView(row: row, size: size)
                    .overlay(Circle().strokeBorder(OColor.edge(row.tone), lineWidth: selected ? 3 : 2))
                    .shadow(color: OColor.edge(row.tone).opacity(row.tone == .local ? 0 : (selected ? 0.8 : 0.45)), radius: selected ? 12 : 6)
                OFlag(tone: row.tone, size: max(14, size * 0.4)).offset(x: 3, y: 3)
            }
            .scaleEffect(selected ? 1.2 : 1)
            .offset(y: bob && !reduceMotion ? -2 : 2)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Circle())
        }
        .buttonStyle(KitPress())
        .accessibilityLabel(oIso(row.name) + ": " + row.text)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3 + Double(OAvatar.hash(row.id) % 20) / 10).repeatForever(autoreverses: true)) { bob = true }
        }
    }
}

/// «اشرح»: the server's reading of one program's problem, under whatever asked for it.
struct OExplanationCard: View {
    let id: String
    @ObservedObject private var native = OrbitNative.shared
    var body: some View {
        if let state = native.explanations[id] {
            VStack(alignment: .leading, spacing: 8) {
                switch state {
                case .loading:
                    HStack(spacing: 8) { ProgressView(); Text(ot("جارٍ الشرح…", "Explaining…")).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                case .failed(let m):
                    OBanner(message: m, tone: KitTheme.danger)
                case .done(let e):
                    KitChip(text: e.urgency, tint: e.level == .hot ? KitTheme.danger : e.level == .mid ? KitTheme.warning : KitTheme.success)
                    if let t = e.text, !t.isEmpty { Text(t).font(.subheadline) }
                    else {
                        Text(e.meaning).font(.subheadline)
                        Text(ot("الخطوة: ", "Next step: ") + e.action).font(.subheadline.weight(.semibold))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitCard()
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .accessibilityElement(children: .combine)
        }
    }
}
