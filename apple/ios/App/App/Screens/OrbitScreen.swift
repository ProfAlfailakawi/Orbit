import SwiftUI

// MARK: - «المدار»: the summary, the orbit and the selected program

struct OrbitScreen: View {
    @ObservedObject private var native = OrbitNative.shared
    @Environment(\.oEnglish) private var en
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showRuns = false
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
                if !d.demo {
                    Button { showRuns = true } label: {
                        Label(ot("تابع عملية نشر أو بناء", "Track a deployment or build"), systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.bordered)
                    .sheet(isPresented: $showRuns) {
                        if #available(iOS 16.2, *) { OrbitRunPicker(rows: d.rows, english: en) }
                    }
                }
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
                if let label = d.summary.buttonLabel { copyAllButton(label: label, attention: d.summary.overall == .bad) }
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

    private func copyAllButton(label: String, attention: Bool) -> some View {
        let done = copied == "all"
        let busy = native.isBusy("copy-all")
        return Button { copy("all") } label: {
            Label(done ? ot("نُسخ — الصقه في كلود", "Copied — paste it into Claude") : label, systemImage: done ? "checkmark" : "doc.on.doc")
                .font(.headline).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent).tint(done ? OColor.edgeDeep(.ok) : KitTheme.brand).controlSize(.large)
        // The web's `.btn-attn`: while something is broken the button breathes a coral glow (none under Reduce Motion).
        .modifier(OAttention(active: attention && !done))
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
            if let raw = row.detail { ORawDetail(raw: raw, tint: OColor.heroMuted) }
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

/// «التفاصيل»: the raw technical line behind the short Arabic status, selectable for copying.
struct ORawDetail: View {
    let raw: String
    var tint: Color = KitTheme.textSecondary
    @Environment(\.oEnglish) private var en

    var body: some View {
        DisclosureGroup {
            Text(verbatim: raw).font(.caption.monospaced()).textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
        } label: {
            Text(en ? "Details" : "التفاصيل").font(.footnote.weight(.semibold))
        }
        .tint(tint).foregroundStyle(tint)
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

@available(iOS 16.2, *)
struct OrbitRunPicker: View {
    let rows: [ORow]
    let english: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var list: OrbitRunTracking.List?
    @State private var loading = false
    @State private var failed = false
    @State private var selected: ORow?
    private func say(_ ar: String, _ en: String) -> String { english ? en : ar }
    var body: some View {
        NavigationStack {
            List {
                if !OrbitCalm.settings.cardAllowed(kind: OrbitCardKinds.run) {
                    Label(OrbitCardWords.runsOff(english: english), systemImage: "lock.iphone")
                } else if let selected {
                    Section(selected.name) {
                        if loading { ProgressView() }
                        else if failed { Text(say("تعذر تحميل العمليات", "Could not load runs")) }
                        else if let list, list.runs.isEmpty { Text(say("لا عمليات جارية", "No active runs")) }
                        else if let list {
                            ForEach(list.runs) { run in
                                Button {
                                    if #available(iOS 16.2, *) {
                                        if OrbitRunTracking.start(run, platform: selected.id, project: list.project, english: english) { dismiss() }
                                        else { failed = true }
                                    }
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(run.workflow)
                                        Text(run.phase == "queued" ? say("في الانتظار", "Queued") : say("جارٍ التنفيذ", "Running"))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    ForEach(rows.filter { $0.tone != .local }) { row in
                        Button(row.name) {
                            selected = row; list = nil; failed = false; loading = true
                            Task {
                                if #available(iOS 16.2, *) { list = await OrbitRunTracking.list(row.id) }
                                failed = list == nil; loading = false
                            }
                        }
                    }
                }
            }
            .navigationTitle(say("متابعة العمليات", "Track runs"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(say("إغلاق", "Close")) { dismiss() } }
                if selected != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Button(say("البرامج", "Programs")) { selected = nil; list = nil }
                    }
                }
            }
        }
    }
}
