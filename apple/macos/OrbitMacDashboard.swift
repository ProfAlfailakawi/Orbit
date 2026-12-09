import AppKit
import SwiftUI

// MARK: - What a native section draws: the signed-in operator's reading, or the designed state that explains its absence

struct OrbitMacContent: View {
    @ObservedObject var model: OrbitMacModel

    var body: some View {
        Group {
            switch model.phase {
            case .connecting:
                state { OSkeleton().oReadable(820) }
            case .waiting:
                state { OSkeleton().oReadable(820) }
            case .unreachable:
                state { OErrorState(cause: .offline, retry: { model.reloadPage() }) }
            case .failed(let d):
                state { OErrorState(cause: d.stateError == .offline ? .offline : .server(d.stateErrorStatus), retry: { model.refresh() }) }
            case .signedOut:
                OrbitMacSignedOut(model: model)
            case .webOnly:
                state {
                    OEmptyState(symbol: "globe", title: ot("هذه الشاشة على الموقع", "This screen is on the website"),
                                message: ot("صفحة أوربت لم تُرسل قراءتها إلى التطبيق. تابع من الموقع داخل هذه النافذة.", "The Orbit page did not hand its reading to the app. Carry on from the website in this window."),
                                actionTitle: ot("افتح الموقع", "Open the website")) { model.select(.website) }
                }
            case .ready(let d):
                switch model.section {
                case .programs: OrbitMacPrograms(model: model, data: d, attentionOnly: false)
                case .attention: OrbitMacPrograms(model: model, data: d, attentionOnly: true)
                case .account: OrbitMacAccount(model: model, data: d)
                default: OrbitMacOrbit(model: model, data: d)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func state<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        ScrollView { content().padding(.vertical, 28) }
    }
}

// MARK: - Signed out: the page signs in, the app never holds a code

struct OrbitMacSignedOut: View {
    @ObservedObject var model: OrbitMacModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn = false

    var body: some View {
        ScrollView {
            OHero(tone: .local) {
                HStack(alignment: .center, spacing: 28) {
                    VStack(alignment: .leading, spacing: 14) {
                        Label(ot("مساحة مراقبة خاصة", "A private watch space"), systemImage: "lock.shield")
                            .font(.footnote.weight(.semibold)).foregroundStyle(OColor.heroMuted)
                        Text(ot("كل برامجك في مدارٍ واحد.", "All your programs in one orbit."))
                            .font(.system(size: 34, weight: .bold, design: .rounded)).foregroundStyle(OColor.heroInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text(ot("سجّل الدخول برمزك أو ببصمتك في صفحة أوربت، وتظهر هنا حالة برامجك الحقيقية فورًا. يبقى دخولك محفوظًا على هذا الـMac.",
                                "Sign in with your access code or passkey on the Orbit page, and the real state of your programs appears here at once. You stay signed in on this Mac."))
                            .font(.body).foregroundStyle(OColor.heroMuted).fixedSize(horizontal: false, vertical: true)
                        Button { model.beginSignIn() } label: {
                            Label(ot("تسجيل الدخول", "Sign in"), systemImage: "person.badge.key").font(.headline).padding(.horizontal, 10)
                        }
                        .buttonStyle(.borderedProminent).tint(KitTheme.brand).controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    rings.frame(width: 230, height: 230)
                }
            }
            .oReadable(860)
            .padding(.horizontal, 28).padding(.vertical, 40)
            .kitReveal()
        }
    }

    /// The orbit with nobody's programs on it: rings, a quiet core, three points that travel slowly (still with Reduce Motion).
    private var rings: some View {
        ZStack {
            Circle().strokeBorder(OColor.mint.opacity(0.40), style: StrokeStyle(lineWidth: 1, dash: [3, 6]))
            Circle().strokeBorder(OColor.mint.opacity(0.34), lineWidth: 1).padding(38)
            Circle().fill(LinearGradient(colors: [Color(kitHex: "#2B6A69"), Color(kitHex: "#133D49"), Color(kitHex: "#142C40")], startPoint: .topLeading, endPoint: .bottomTrailing))
                .padding(78)
                .overlay(Image(systemName: "lock.fill").font(.system(size: 22, weight: .semibold)).foregroundStyle(Color(kitHex: "#86EDC9")))
                .shadow(color: Color(kitHex: "#133D49").opacity(0.5), radius: 14, y: 6)
            ForEach(0..<3, id: \.self) { i in
                Circle().fill(OColor.mint).frame(width: 9, height: 9).offset(y: i == 1 ? -77 : -115)
                    .rotationEffect(.degrees(Double(i) * 120 + (turn ? 360 : 0)))
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 48).repeatForever(autoreverses: false)) { turn = true }
        }
    }
}

// MARK: - «المدار»: the summary, the live orbit, and what needs a look

struct OrbitMacOrbit: View {
    @ObservedObject var model: OrbitMacModel
    let data: OData
    @State private var selectedId: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let d = data
        let selected = d.rows.first { $0.id == selectedId }
        ScrollView {
            VStack(spacing: KitTheme.Space.l + 4) {
                OBanners(data: d)
                if d.rows.isEmpty {
                    OEmptyState(symbol: "circle.dotted.circle", title: ot("لا توجد برامج بعد", "No programs yet"),
                                message: ot("أضف أول برنامج وسيبدأ أوربت مراقبته.", "Add your first program and Orbit starts watching it."),
                                actionTitle: ot("إضافة برنامج", "Add a program")) { model.sheet = .add }
                } else {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: KitTheme.Space.xl) {
                            hero(d, selected: selected).frame(maxWidth: .infinity)
                            diagram(d).frame(width: 430, height: 430)
                        }
                        .frame(minWidth: 820)
                        VStack(spacing: KitTheme.Space.l) {
                            hero(d, selected: selected)
                            diagram(d).frame(maxWidth: 440).aspectRatio(1, contentMode: .fit).frame(maxWidth: .infinity)
                        }
                    }
                    .kitReveal()
                    if let sel = selected { OrbitMacExplanation(model: model, id: sel.id) }
                    attention(d).kitReveal(delay: 0.08)
                }
                Label(ot("أوربت يراقب ويقترح فقط، ولا يعدّل برامجك.", "Orbit only watches and suggests; it never edits your programs."), systemImage: "eye")
                    .font(.footnote).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .padding(.horizontal, 28).padding(.vertical, 22)
            .oReadable(1180)
        }
        .onChange(of: d.rows.map(\.id)) { _, ids in if let s = selectedId, !ids.contains(s) { selectedId = nil } }
    }

    private func diagram(_ d: OData) -> some View {
        OrbitDiagram(rows: d.rows, working: d.working, total: d.verifiable.count, selectedId: $selectedId)
    }

    private func hero(_ d: OData, selected: ORow?) -> some View {
        OHero(tone: d.summary.overall) {
            VStack(alignment: .leading, spacing: 14) {
                if let selected {
                    OrbitMacRowHeader(row: selected, onHero: true) {
                        withAnimation(reduceMotion ? nil : KitMotion.quick) { selectedId = nil; model.clearExplanation(selected.id) }
                    }
                    if selected.needsCopy { OrbitMacRowActions(model: model, row: selected) }
                } else {
                    Label(ot("اضغط أي قمر لترى اسمه ومشكلته", "Click any satellite to see its name and its problem"), systemImage: "cursorarrow.click")
                        .font(.footnote).foregroundStyle(OColor.heroMuted)
                }
                Text(d.summary.headline).font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(OColor.heroInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let r = d.summary.reason, !r.isEmpty {
                    Text(ot("السبب: ", "Cause: ") + r).font(.body).foregroundStyle(OColor.heroMuted).fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    PulseDot(tone: d.summary.overall)
                    Text(OPhrase.lastCheck(at: d.lastCheckAt, now: model.now.timeIntervalSince1970 * 1000, english: d.english)).font(.footnote).foregroundStyle(OColor.heroMuted)
                    if d.syncing { ProgressView().controlSize(.mini) }
                }
                .accessibilityElement(children: .combine)
                HStack(alignment: .top, spacing: 8) {
                    ForEach([OTone.ok, .bad, .warn, .local].filter { d.count($0) > 0 }, id: \.self) { t in
                        OStatTile(tone: t, value: d.count(t), caption: OrbitMacPrograms.tallyLabel(t))
                    }
                }
                .accessibilityLabel(ot("ملخص الحالة", "Status summary"))
                if let label = d.summary.buttonLabel {
                    Button { Task { await model.copy(scope: "all") } } label: {
                        Label(label, systemImage: "doc.on.doc").font(.headline).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(KitTheme.brand).controlSize(.large)
                    .disabled(model.isBusy("copy-all"))
                    .help(ot("ينسخ نصًّا جاهزًا للصقه في كلود", "Copies a ready text to paste into Claude"))
                }
                if d.tokenMissing {
                    Text(ot("لم يُضبط توكن GitHub على الخادم، لذلك لا تُقرأ المستودعات الخاصة.", "The GitHub token is not set on the server, so private repositories are not read."))
                        .font(.footnote).foregroundStyle(OColor.hero(.warn)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The few that need a look, or one calm line when none does.
    @ViewBuilder
    private func attention(_ d: OData) -> some View {
        let rows = OrbitMacRows.attention(d.rows)
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                OSectionHeader(title: ot("يحتاج انتباهك", "Needs attention"), detail: rows.isEmpty ? nil : String(rows.count))
                if rows.count > 4 { Button(ot("عرض الكل", "Show all")) { model.select(.attention) }.buttonStyle(.link) }
            }
            if rows.isEmpty {
                Label(ot("لا شيء يحتاج انتباهك الآن. كل ما يمكن فحصه يعمل.", "Nothing needs your attention right now. Everything that can be checked is working."), systemImage: "checkmark.seal.fill")
                    .font(.subheadline).foregroundStyle(OColor.ink(.ok))
                    .frame(maxWidth: .infinity, alignment: .leading).kitCard()
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: KitTheme.Space.m, alignment: .top)], spacing: KitTheme.Space.m) {
                    ForEach(rows.prefix(4)) { row in OrbitMacRowCard(row: row, selected: false) { model.show(row) } }
                }
            }
        }
    }
}

// MARK: - «برامجك» and «يحتاج انتباهك»: the roster, a filter, search, and one program's page beside it

struct OrbitMacPrograms: View {
    @ObservedObject var model: OrbitMacModel
    let data: OData
    let attentionOnly: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func tallyLabel(_ t: OTone) -> String {
        switch t {
        case .ok: return ot("تعمل", "Working")
        case .bad: return ot("مشاكل", "Problems")
        case .warn: return ot("تنبيهات", "Alerts")
        case .local: return ot("محلية", "Local")
        }
    }
    private static func filterLabel(_ f: OFilter) -> String {
        switch f {
        case .all: return ot("الكل", "All")
        case .bad: return tallyLabel(.bad)
        case .warn: return tallyLabel(.warn)
        case .ok: return tallyLabel(.ok)
        case .local: return tallyLabel(.local)
        }
    }

    private var rows: [ORow] {
        let base = attentionOnly ? OrbitMacRows.attention(data.rows) : OrbitMacRows.sorted(data.rows)
        return OFilter.apply(attentionOnly ? .all : model.filter, query: model.query, to: base)
    }

    var body: some View {
        let list = rows
        let selected = attentionOnly ? nil : data.rows.first { $0.id == model.selectedProgram }
        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                    OBanners(data: data)
                    header(count: list.count)
                    if list.isEmpty { empty } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: KitTheme.Space.m, alignment: .top)], spacing: KitTheme.Space.m) {
                            ForEach(list) { row in
                                OrbitMacRowCard(row: row, selected: row.id == selected?.id) {
                                    if attentionOnly { model.show(row) }
                                    else { withAnimation(reduceMotion ? nil : KitMotion.spring) { model.selectedProgram = model.selectedProgram == row.id ? nil : row.id } }
                                }
                                .oScrollFade()
                            }
                        }
                    }
                }
                .padding(.horizontal, 28).padding(.vertical, 22)
                .frame(maxWidth: 1180, alignment: .leading).frame(maxWidth: .infinity)
            }
            if let selected {
                Divider()
                OrbitMacProgramPage(model: model, data: data, row: selected)
                    .frame(width: 340)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
    }

    private func header(count: Int) -> some View {
        HStack(alignment: .center, spacing: KitTheme.Space.m) {
            VStack(alignment: .leading, spacing: 3) {
                Text(attentionOnly ? ot("يحتاج انتباهك", "Needs attention") : ot("برامجك", "Your programs"))
                    .font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(KitTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(attentionOnly ? ot("المشاكل أولًا، ثم ما لم يُتحقق منه.", "Problems first, then what could not be verified.")
                                   : ot("الأكثر إلحاحًا أولًا. اضغط برنامجًا لتفتح صفحته.", "Most urgent first. Click a program to open its page."))
                    .font(.subheadline).foregroundStyle(KitTheme.textSecondary)
            }
            Spacer(minLength: 8)
            if !attentionOnly {
                Picker(ot("الحالة", "State"), selection: $model.filter) {
                    ForEach(OFilter.allCases.filter { $0 == .all || data.count(OTone(rawValue: $0.rawValue) ?? .ok) > 0 }) { f in
                        Text(Self.filterLabel(f)).tag(f)
                    }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            Text(verbatim: String(count)).font(KitTheme.number(.title3)).foregroundStyle(KitTheme.textSecondary)
                .accessibilityLabel(ot("\(count) برنامجًا", "\(count) programs"))
        }
    }

    @ViewBuilder
    private var empty: some View {
        if !model.query.trimmingCharacters(in: .whitespaces).isEmpty {
            OEmptyState(symbol: "magnifyingglass", title: ot("لا نتائج", "No results"), message: ot("لا برنامج يطابق «\(model.query)».", "No program matches “\(model.query)”."),
                        actionTitle: ot("عرض الكل", "Show all")) { model.query = ""; model.filter = .all }
        } else if attentionOnly {
            OEmptyState(symbol: "checkmark.seal", title: ot("كل شيء بخير", "All is well"),
                        message: ot("لا شيء يحتاج انتباهك الآن. يواصل أوربت المراقبة.", "Nothing needs your attention right now. Orbit keeps watching."), tint: OColor.edge(.ok))
        } else if data.rows.isEmpty {
            OEmptyState(symbol: "square.stack.3d.up", title: ot("لا توجد برامج بعد", "No programs yet"),
                        message: ot("اسم ورابط واحد يكفيان، وأوربت يبدأ المراقبة.", "A name and one link are enough, and Orbit starts watching."),
                        actionTitle: ot("إضافة برنامج", "Add a program")) { model.sheet = .add }
        } else {
            OEmptyState(symbol: "line.3.horizontal.decrease.circle", title: ot("لا نتائج", "No results"), message: ot("لا توجد برامج بهذه الحالة.", "No programs in this state."),
                        actionTitle: ot("عرض الكل", "Show all")) { model.filter = .all }
        }
    }
}

/// One program in the grid: who it is, how it is, in one sentence.
struct OrbitMacRowCard: View {
    let row: ORow
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    OAvatarView(row: row, size: 44)
                    OFlag(tone: row.tone, size: 18).offset(x: 4, y: 4)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: oIso(row.name)).font(KitTheme.headline()).foregroundStyle(KitTheme.textPrimary).lineLimit(1)
                    Text(row.text).font(.subheadline).foregroundStyle(OColor.ink(row.tone)).lineLimit(3)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if row.incidents > 0 {
                        KitChip(text: ot("حوادث مفتوحة مؤكدة: \(row.incidents)", "Confirmed open incidents: \(row.incidents)"), tint: OColor.ink(.bad))
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitCard()
            .overlay(RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous)
                .strokeBorder(selected ? KitTheme.accent : OColor.edge(row.tone).opacity(row.tone == .ok || row.tone == .local ? 0 : 0.45), lineWidth: selected ? 2 : 1))
            .offset(y: hovering && !reduceMotion ? -2 : 0)
            .contentShape(RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous))
        }
        .buttonStyle(KitPress())
        .onHover { h in withAnimation(reduceMotion ? nil : KitMotion.quick) { hovering = h } }
        .accessibilityLabel(oIso(row.name) + ": " + row.tone.label(KitConfig.english) + ". " + row.text)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// A program's name and state, with a way to close it.
struct OrbitMacRowHeader: View {
    let row: ORow
    var onHero = false
    let close: () -> Void
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                OAvatarView(row: row, size: 44)
                OFlag(tone: row.tone, size: 18).offset(x: 4, y: 4)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: oIso(row.name)).font(.headline).foregroundStyle(onHero ? OColor.heroInk : KitTheme.textPrimary).lineLimit(2)
                Text(row.text).font(.footnote).foregroundStyle(onHero ? OColor.hero(row.tone) : OColor.ink(row.tone)).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button(action: close) { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(onHero ? OColor.heroMuted : KitTheme.textSecondary) }
                .buttonStyle(.plain).accessibilityLabel(ot("إغلاق", "Close")).help(ot("إغلاق", "Close"))
        }
        .accessibilityElement(children: .contain)
    }
}

/// «اشرح» and «انسخ» for one program (only a program with a problem has either).
struct OrbitMacRowActions: View {
    @ObservedObject var model: OrbitMacModel
    let row: ORow
    var body: some View {
        let explaining: Bool = { if case .loading = model.explanations[row.id] { return true }; return false }()
        HStack(spacing: 8) {
            Button { Task { await model.explain(row.id) } } label: { Label(ot("اشرح", "Explain"), systemImage: "sparkles") }
                .buttonStyle(.bordered).disabled(explaining)
                .accessibilityLabel(ot("اشرح مشكلة: ", "Explain the problem of: ") + row.name)
            Button { Task { await model.copy(scope: row.id) } } label: { Label(ot("انسخ", "Copy"), systemImage: "doc.on.doc") }
                .buttonStyle(.borderedProminent).tint(KitTheme.brand).disabled(model.isBusy("copy-" + row.id))
                .accessibilityLabel(ot("انسخ مشكلة: ", "Copy the problem of: ") + row.name)
        }
        .controlSize(.regular)
    }
}

/// «اشرح»: the server's reading of one program's problem.
struct OrbitMacExplanation: View {
    @ObservedObject var model: OrbitMacModel
    let id: String
    var body: some View {
        if let state = model.explanations[id] {
            VStack(alignment: .leading, spacing: 8) {
                switch state {
                case .loading:
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text(ot("جارٍ الشرح…", "Explaining…")).font(.subheadline).foregroundStyle(KitTheme.textSecondary) }
                case .failed(let m):
                    OBanner(message: m, tone: KitTheme.danger)
                case .done(let e):
                    KitChip(text: e.urgency, tint: e.level == .hot ? KitTheme.danger : e.level == .mid ? KitTheme.warning : KitTheme.success)
                    if let t = e.text, !t.isEmpty { Text(t).font(.subheadline).textSelection(.enabled) }
                    else {
                        Text(e.meaning).font(.subheadline).textSelection(.enabled)
                        Text(ot("الخطوة: ", "Next step: ") + e.action).font(.subheadline.weight(.semibold)).textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitCard()
            .transition(.opacity)
            .accessibilityElement(children: .combine)
        }
    }
}

/// One program's page, beside the roster.
struct OrbitMacProgramPage: View {
    @ObservedObject var model: OrbitMacModel
    let data: OData
    let row: ORow
    @State private var confirmingRemove = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                OrbitMacRowHeader(row: row) { model.selectedProgram = nil; model.clearExplanation(row.id) }
                HStack(spacing: 6) {
                    KitChip(text: row.tone.label(data.english), tint: OColor.ink(row.tone))
                    if row.early { KitChip(text: ot("تنبيه مبكر", "Early warning"), tint: OColor.ink(.warn)) }
                    if row.incidents > 0 { KitChip(text: ot("حوادث: \(row.incidents)", "Incidents: \(row.incidents)"), tint: OColor.ink(.bad)) }
                }
                if row.needsCopy {
                    OrbitMacRowActions(model: model, row: row)
                    OrbitMacExplanation(model: model, id: row.id)
                } else {
                    Label(row.tone == .local ? ot("برنامج محلي: لا موقع له ليُفحص.", "A local program: it has no site to check.")
                                             : ot("لا مشكلة هنا الآن.", "No problem here right now."),
                          systemImage: row.tone == .local ? "circle.dashed" : "checkmark.seal")
                        .font(.subheadline).foregroundStyle(KitTheme.textSecondary)
                }
                if data.mine.contains(where: { $0.id == row.id }) {
                    Divider()
                    Button(role: .destructive) { confirmingRemove = true } label: { Label(ot("إزالة من المراقبة", "Remove from the watch"), systemImage: "minus.circle") }
                        .buttonStyle(.bordered).disabled(model.isBusy("remove-" + row.id))
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(KitTheme.surfaceRaised.opacity(0.55))
        .confirmationDialog(ot("إزالة البرنامج من المراقبة؟", "Remove the program from the watch?"), isPresented: $confirmingRemove, titleVisibility: .visible) {
            Button(ot("إزالة", "Remove"), role: .destructive) { Task { await model.remove(row.id) } }
            Button(ot("إلغاء", "Cancel"), role: .cancel) {}
        } message: {
            Text(ot("يتوقف أوربت عن مراقبة \(row.name). لا يُحذف البرنامج نفسه ولا موقعه ولا مستودعه.", "Orbit stops watching \(row.name). The program itself, its site and its repository are not deleted."))
        }
    }
}

// MARK: - «الحساب»: who is in, the appearance, the security, and the way out

struct OrbitMacAccount: View {
    @ObservedObject var model: OrbitMacModel
    let data: OData

    var body: some View {
        let d = data
        ScrollView {
            VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                OHero(tone: d.summary.overall) {
                    HStack(spacing: 14) {
                        OGlyph(symbol: d.demo ? "theatermasks.fill" : "person.fill", tint: KitTheme.brand, size: 52)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(d.demo ? ot("العرض التجريبي", "Demo") : ot("المشغّل", "Operator")).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(OColor.heroInk)
                            Text(ot("\(d.rows.count) برنامجًا تحت المراقبة", "\(d.rows.count) programs being watched")).font(.subheadline).foregroundStyle(OColor.heroMuted)
                        }
                        Spacer(minLength: 0)
                    }
                }
                if d.demo {
                    OBanner(message: ot("العرض التجريبي ينتهي تلقائيًا ولا يحفظ شيئًا.", "The demo ends by itself and keeps nothing."), tone: KitTheme.info, symbol: "theatermasks.fill")
                }

                card(ot("المظهر", "Appearance")) {
                    Picker(ot("المظهر", "Appearance"), selection: Binding(get: { model.theme }, set: { model.choose(theme: $0) })) {
                        ForEach(KitThemeMode.allCases) { m in Text(OrbitMacWords.theme(m, english: d.english)).tag(m) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 320)
                    Text(ot("تلقائي يتبع مظهر الجهاز. يتغيّر الموقع والتطبيق معًا.", "Automatic follows the Mac's appearance. The website and the app change together."))
                        .font(.footnote).foregroundStyle(KitTheme.textSecondary)
                }

                if d.canPasskeys || d.canWeekly {
                    card(ot("الأمان والتقارير", "Security and reports")) {
                        if d.canPasskeys {
                            line(symbol: "touchid", title: ot("الدخول بالبصمة", "Sign in with a passkey"),
                                 detail: ot("تفعيل البصمة وإدارة الأجهزة المسجّلة، في صفحة أوربت.", "Turn on a passkey and manage registered devices, on the Orbit page."),
                                 button: ot("افتح", "Open")) { model.openPasskeys() }
                        }
                        if d.canPasskeys && d.canWeekly { Divider() }
                        if d.canWeekly {
                            line(symbol: "calendar", title: ot("تقرير الأسبوع", "Weekly report"),
                                 detail: ot("ملخص أسبوع كامل، جاهز للنسخ.", "A full week's summary, ready to copy."),
                                 button: ot("اعرض", "Show")) { model.sheet = .weekly }
                        }
                    }
                }

                if !d.mine.isEmpty {
                    card(ot("برامج أضفتها", "Programs you added")) {
                        ForEach(d.mine) { m in
                            HStack {
                                Text(verbatim: oIso(m.name)).font(.subheadline)
                                Spacer(minLength: 8)
                                Button(ot("افتح", "Open")) { if let row = d.rows.first(where: { $0.id == m.id }) { model.show(row) } }
                                    .buttonStyle(.link).disabled(!d.rows.contains { $0.id == m.id })
                            }
                        }
                    }
                }

                card(nil) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ot("تسجيل الخروج", "Sign out")).font(.subheadline.weight(.semibold))
                            Text(ot("ستحتاج رمز الدخول أو البصمة لتدخل من جديد.", "You will need your access code or passkey to sign in again.")).font(.footnote).foregroundStyle(KitTheme.textSecondary)
                        }
                        Spacer(minLength: 8)
                        Button(ot("تسجيل الخروج", "Sign out"), role: .destructive) { model.confirmingLogout = true }
                            .buttonStyle(.bordered).disabled(model.isBusy(.logout))
                    }
                }
                Label(ot("أوربت يراقب ويقترح فقط، ولا يعدّل برامجك.", "Orbit only watches and suggests; it never edits your programs."), systemImage: "eye")
                    .font(.footnote).foregroundStyle(KitTheme.textSecondary).frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 28).padding(.vertical, 22)
            .oReadable(760)
        }
    }

    private func card<V: View>(_ title: String?, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.m) {
            if let title { OSectionHeader(title: title) }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .kitCard()
        .kitReveal()
    }

    private func line(symbol: String, title: String, detail: String, button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            OGlyph(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(KitTheme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(button, action: action).buttonStyle(.bordered)
        }
    }
}

// MARK: - Sheets

/// «إضافة برنامج»: a name and one link. The page checks both again and does the adding.
struct OrbitMacAddSheet: View {
    @ObservedObject var model: OrbitMacModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var link = ""
    @State private var problem: String?
    @State private var working = false
    @FocusState private var focus: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.l) {
            HStack(spacing: 12) {
                OGlyph(symbol: "plus", size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ot("إضافة برنامج", "Add a program")).font(KitTheme.title())
                    Text(ot("اسم ورابط واحد يكفيان، وأوربت يبدأ المراقبة.", "A name and one link are enough, and Orbit starts watching.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                TextField(ot("اسم البرنامج", "The program's name"), text: $name).textFieldStyle(.roundedBorder).focused($focus)
                TextField("https://", text: $link).textFieldStyle(.roundedBorder)
                    .environment(\.layoutDirection, .leftToRight).multilineTextAlignment(.leading)
                    .accessibilityLabel(ot("رابط الموقع أو المستودع", "The site or repository link"))
                    .onSubmit(submit)
            }
            if let problem { OBanner(message: problem, tone: KitTheme.danger) }
            HStack {
                Spacer()
                Button(ot("إلغاء", "Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(action: submit) {
                    if working { ProgressView().controlSize(.small) } else { Text(ot("إضافة", "Add")) }
                }
                .buttonStyle(.borderedProminent).tint(KitTheme.brand).keyboardShortcut(.defaultAction).disabled(working)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onAppear { focus = true }
    }

    private func submit() {
        guard !working else { return }
        switch OAddCheck.validate(name: name, link: link, english: KitConfig.english) {
        case .problem(let words): problem = words
        case .ok(let cleanName, let cleanLink):
            problem = nil
            working = true
            Task {
                let r = await model.add(name: cleanName, link: cleanLink)
                working = false
                if r.ok {
                    model.show(OToast(message: r.message ?? ot("تمت الإضافة. اضغط «فحص جديد» لربطه.", "Added. Press “Check now” to link it."), tone: .done))
                    dismiss()
                } else if r.code != "busy" {
                    problem = r.message ?? ot("تعذر إضافة البرنامج.", "Could not add the program.")
                }
            }
        }
    }
}

/// «تقرير الأسبوع»: the server writes it, the person reads and copies it.
struct OrbitMacWeeklySheet: View {
    @ObservedObject var model: OrbitMacModel
    @Environment(\.dismiss) private var dismiss
    private enum Load: Equatable { case loading, failed, done(String) }
    @State private var load: Load = .loading

    var body: some View {
        VStack(alignment: .leading, spacing: KitTheme.Space.l) {
            HStack(spacing: 12) {
                OGlyph(symbol: "calendar", size: 36)
                Text(ot("تقرير الأسبوع", "Weekly report")).font(KitTheme.title())
                Spacer()
            }
            Group {
                switch load {
                case .loading:
                    VStack(alignment: .leading, spacing: 10) { ForEach(0..<6, id: \.self) { i in KitSkeletonBlock(height: 14, width: i % 3 == 2 ? 220 : nil) } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .accessibilityLabel(ot("جارٍ الجلب…", "Fetching…"))
                case .failed:
                    OErrorState(cause: .page(ot("تعذر جلب التقرير", "Could not fetch the report")), retry: { Task { await fetch() } })
                case .done(let text):
                    ScrollView { Text(text).font(.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(14) }
                        .background(KitTheme.surfaceRaised, in: RoundedRectangle(cornerRadius: KitTheme.Radius.m, style: .continuous))
                }
            }
            .frame(height: 340)
            HStack {
                Spacer()
                Button(ot("إغلاق", "Close"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    if case .done(let text) = load { model.place(onClipboard: text); model.show(OToast(message: ot("نُسخ تقرير الأسبوع", "The weekly report was copied"), tone: .done)); dismiss() }
                } label: { Label(ot("انسخ", "Copy"), systemImage: "doc.on.doc") }
                .buttonStyle(.borderedProminent).tint(KitTheme.brand).keyboardShortcut(.defaultAction)
                .disabled({ if case .done = load { return false }; return true }())
            }
        }
        .padding(24)
        .frame(width: 560)
        .task { await fetch() }
    }

    private func fetch() async {
        load = .loading
        if let text = await model.weeklyReport() { load = .done(text) } else { load = .failed }
    }
}
