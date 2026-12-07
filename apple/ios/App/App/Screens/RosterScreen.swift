import SwiftUI

// MARK: - «برامجك»: every program as a card, the program's page, and «إضافة برنامج»

struct RosterScreen: View {
    @ObservedObject private var native = OrbitNative.shared
    @Environment(\.oEnglish) private var en
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filter: OFilter = .all
    @State private var query = ""
    @State private var opened: ORow?
    @State private var adding = false
    @State private var weekly: WeeklyState = .idle

    enum WeeklyState { case idle, loading, copied, failed }

    var body: some View {
        OStack {
            content
                .navigationTitle(ot("برامجك", "Programs"))
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: ot("ابحث في البرامج", "Search programs"))
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button { adding = true } label: { Image(systemName: "plus") }
                            .keyboardShortcut("n", modifiers: .command)
                            .accessibilityLabel(ot("إضافة برنامج", "Add a program"))
                    }
                    OMenu(destination: "roster") { Task { await native.perform(.refresh) } }
                }
        }
        .task { native.pull(force: false) }
        .sheet(item: $opened) { row in ProgramSheet(rowID: row.id) }
        .sheet(isPresented: $adding) { AddProgramSheet() }
        .onChange(of: native.addRequested) { want in
            if want { native.addRequested = false; adding = true }
        }
        .onAppear { if native.addRequested { native.addRequested = false; adding = true }; openRequested() }
        .onChange(of: native.programRequest) { _ in openRequested() }
        .onChange(of: native.data?.rows.count) { _ in openRequested() }
    }

    /// A program asked for from Spotlight: its page opens once the roster has it.
    private func openRequested() {
        guard let id = native.programRequest, let row = native.data?.rows.first(where: { $0.id == id }) else { return }
        native.programRequest = nil
        opened = row
    }

    @ViewBuilder
    private var content: some View {
        switch native.resource.state {
        case .idle, .loading:
            ScrollView { OSkeleton().oReadable() }.scrollDisabled(true)
        case .failed(let error):
            ScrollView { OErrorState(cause: error == .offline ? .offline : .page(error.message), retry: { native.pull() }) }
        case .loaded(let d, let stale, let savedAt):
            VStack(spacing: 0) {
                if stale { KitStaleBanner(savedAt: savedAt, reason: native.resource.staleReason, retry: { native.pull() }) }
                if !d.loaded, let err = d.stateError {
                    ScrollView { OErrorState(cause: err == .offline ? .offline : .server(d.stateErrorStatus), retry: { Task { await native.perform(.refresh) } }) }
                } else if !d.loaded {
                    ScrollView { OSkeleton().oReadable() }.scrollDisabled(true)
                } else {
                    list(d)
                }
            }
        }
    }

    private func list(_ d: OData) -> some View {
        let shown = OFilter.apply(filter, query: query, to: d.rows)
        return ScrollView {
            LazyVStack(spacing: KitTheme.Space.m, pinnedViews: []) {
                OBanners(data: d)
                if d.rows.isEmpty {
                    OEmptyState(symbol: "square.stack.3d.up", title: ot("لا توجد برامج بعد", "No programs yet"),
                                message: ot("اسم ورابط واحد يكفيان، وأوربت يبدأ المراقبة.", "A name and one link are enough, and Orbit starts watching."),
                                actionTitle: ot("إضافة برنامج", "Add a program")) { adding = true }
                } else {
                    chips(d)
                    if shown.isEmpty {
                        OEmptyState(symbol: "magnifyingglass", title: ot("لا نتائج", "Nothing found"),
                                    message: query.isEmpty ? ot("لا توجد برامج بهذه الحالة.", "No program has this state.") : ot("لا برنامج يطابق «\(query)».", "No program matches “\(query)”."),
                                    actionTitle: ot("عرض الكل", "Show all")) { filter = .all; query = "" }
                    } else {
                        ForEach(shown) { row in
                            RosterRow(row: row) { KitHaptics.select(); opened = row }
                                .oScrollFade()
                        }
                    }
                    actions(d)
                }
            }
            .padding(.horizontal, KitTheme.Space.l).padding(.vertical, KitTheme.Space.m)
            .oReadable(820)
            .animation(reduceMotion ? nil : KitMotion.spring, value: shown.map(\.id))
        }
        .refreshable { await native.perform(.refresh) }
    }

    // MARK: Filter chips (a row that opens at its leading end in right-to-left)

    private func chips(_ d: OData) -> some View {
        OHScroll {
            HStack(spacing: 8) {
                ForEach(OFilter.allCases) { f in
                    let n = f == .all ? d.rows.count : d.rows.filter { f.matches($0) }.count
                    if f == .all || n > 0 || filter == f {
                        Button { withAnimation(reduceMotion ? nil : KitMotion.quick) { filter = f }; KitHaptics.select() } label: {
                            HStack(spacing: 6) {
                                if let t = tone(f) { Image(systemName: t.symbol).font(.caption2.weight(.heavy)) }
                                Text(label(f)).font(.subheadline.weight(.semibold))
                                Text(verbatim: String(n)).font(.footnote.monospacedDigit().weight(.bold))
                            }
                            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .foregroundStyle(filter == f ? Color.white : (tone(f).map(OColor.ink) ?? KitTheme.textPrimary))
                            .background(Capsule().fill(filter == f ? (tone(f).map(OColor.edgeDeep) ?? KitTheme.brand) : KitTheme.surface))
                            .overlay(Capsule().strokeBorder(KitTheme.separator, lineWidth: filter == f ? 0 : 0.8))
                        }
                        .buttonStyle(KitPress())
                        .accessibilityAddTraits(filter == f ? [.isSelected] : [])
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func tone(_ f: OFilter) -> OTone? { switch f { case .all: return nil; case .bad: return .bad; case .warn: return .warn; case .ok: return .ok; case .local: return .local } }
    private func label(_ f: OFilter) -> String {
        switch f {
        case .all: return ot("الكل", "All")
        case .bad: return ot("مشاكل", "Problems")
        case .warn: return ot("تنبيهات", "Alerts")
        case .ok: return ot("تعمل", "Working")
        case .local: return ot("محلية", "Local")
        }
    }

    // MARK: Add and the weekly report

    private func actions(_ d: OData) -> some View {
        OAdaptiveRow(spacing: 10) {
            Button { adding = true } label: { Label(ot("إضافة برنامج", "Add a program"), systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).tint(KitTheme.accent).controlSize(.large)
            if d.canWeekly {
                Button { Task { await copyWeekly() } } label: {
                    Label(weeklyTitle, systemImage: weekly == .copied ? "checkmark" : weekly == .failed ? "exclamationmark.triangle" : "calendar").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).tint(weekly == .failed ? KitTheme.danger : weekly == .copied ? KitTheme.success : KitTheme.accent).controlSize(.large)
                .disabled(weekly == .loading)
            }
        }
        .padding(.top, 6)
    }

    private var weeklyTitle: String {
        switch weekly {
        case .idle: return ot("تقرير الأسبوع", "Weekly report")
        case .loading: return ot("جارٍ الجلب…", "Fetching…")
        case .copied: return ot("نُسخ تقرير الأسبوع", "Weekly report copied")
        case .failed: return ot("تعذر جلب التقرير", "Could not fetch it")
        }
    }

    private func copyWeekly() async {
        guard weekly != .loading else { return }
        weekly = .loading
        if let text = await native.weeklyReport() {
            UIPasteboard.general.string = text
            KitHaptics.success()
            weekly = .copied
        } else {
            KitHaptics.error()
            weekly = .failed
        }
        try? await Task.sleep(nanoseconds: 2_500_000_000)
        weekly = .idle
    }
}

extension OColor {
    /// A tone's fill behind white text (deeper than `edge`, so the text keeps 4.5:1).
    static func edgeDeep(_ t: OTone) -> Color {
        switch t {
        case .bad: return Color(kitHex: "#B3261E")
        case .warn: return Color(kitHex: "#8A4A00")
        case .ok: return Color(kitHex: "#08704F")
        case .local: return Color(kitHex: "#4A5480")
        }
    }
}

// MARK: - One program as a card

struct RosterRow: View {
    let row: ORow
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .headline) private var avatar: CGFloat = 44

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: KitTheme.Radius.l, style: .continuous)
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    OAvatarView(row: row, size: min(avatar, 72))
                    OFlag(tone: row.tone, size: 18).offset(x: 4, y: 4)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: oIso(row.name)).font(.headline).foregroundStyle(KitTheme.textPrimary).lineLimit(type.isAccessibilitySize ? 3 : 1)
                    Text(row.text).font(.subheadline).foregroundStyle(OColor.ink(row.tone)).fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(KitTheme.textSecondary).accessibilityHidden(true)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 64)
            .background(shape.fill(LinearGradient(colors: [OColor.edge(row.tone).opacity(scheme == .dark ? 0.14 : 0.09), KitTheme.surface], startPoint: .leading, endPoint: UnitPoint(x: 0.65, y: 0.5))))
            .overlay(shape.strokeBorder(KitTheme.separator.opacity(0.9), lineWidth: 0.7))
            .overlay(alignment: .leading) {
                Capsule().fill(OColor.edge(row.tone)).frame(width: 4).padding(.vertical, 12).padding(.leading, 5)
                    .opacity(row.tone == .local ? 0.5 : 1)
            }
            .shadow(color: .black.opacity(scheme == .dark ? 0.3 : 0.05), radius: 8, y: 3)
            .contentShape(shape)
        }
        .buttonStyle(KitPress())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(oIso(row.name) + ": " + row.text)
        .accessibilityHint(ot("يفتح صفحة البرنامج", "Opens the program's page"))
    }
}

// MARK: - A program's page: its state, «اشرح» and «انسخ»

struct ProgramSheet: View {
    let rowID: String
    @ObservedObject private var native = OrbitNative.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var copied = false

    var body: some View {
        let en = native.english
        NavigationStack {
            ScrollView {
                if let row = native.data?.rows.first(where: { $0.id == rowID }) {
                    VStack(alignment: .leading, spacing: KitTheme.Space.l) {
                        header(row)
                        stateCard(row)
                        if row.needsCopy { actions(row) }
                        OExplanationCard(id: row.id)
                        if row.incidents > 0 {
                            Label(ot("حوادث مفتوحة مؤكدة: \(row.incidents)", "Confirmed open incidents: \(row.incidents)"), systemImage: "bolt.horizontal.circle")
                                .font(.footnote).foregroundStyle(OColor.ink(.bad))
                        }
                    }
                    .padding(KitTheme.Space.l).oReadable(640)
                } else {
                    // The program left the fleet while this page was open.
                    OEmptyState(symbol: "tray", title: ot("لم يعد هذا البرنامج في القائمة", "This program is no longer in the list"), actionTitle: ot("إغلاق", "Close")) { dismiss() }
                }
            }
            .background(KitBackdrop().ignoresSafeArea())
            .navigationTitle(ot("البرنامج", "Program"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(ot("إغلاق", "Close")) { dismiss() } } }
        }
        .environment(\.oEnglish, en)
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .environment(\.locale, OrbitLocale.locale(english: en))
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func header(_ row: ORow) -> some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                OAvatarView(row: row, size: 64)
                OFlag(tone: row.tone, size: 24).offset(x: 5, y: 5)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: oIso(row.name)).font(.title2.weight(.bold)).foregroundStyle(KitTheme.textPrimary)
                KitChip(text: row.tone.label(native.english), tint: OColor.ink(row.tone))
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private func stateCard(_ row: ORow) -> some View {
        Text(row.text).font(.body).foregroundStyle(OColor.ink(row.tone))
            .frame(maxWidth: .infinity, alignment: .leading)
            .kitCard()
    }

    private func actions(_ row: ORow) -> some View {
        let explaining: Bool = { if case .loading = native.explanations[row.id] { return true }; return false }()
        return OAdaptiveRow(spacing: 10) {
            Button { Task { await native.explain(row.id) } } label: { Label(ot("اشرح", "Explain"), systemImage: "sparkles").frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).tint(KitTheme.accent).controlSize(.large).disabled(explaining)
            Button {
                Task {
                    if await native.copy(scope: row.id) {
                        withAnimation(reduceMotion ? nil : KitMotion.spring) { copied = true }
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        withAnimation(reduceMotion ? nil : KitMotion.spring) { copied = false }
                    }
                }
            } label: { Label(copied ? ot("نُسخ", "Copied") : ot("انسخ", "Copy"), systemImage: copied ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).tint(copied ? OColor.edgeDeep(.ok) : KitTheme.brand).controlSize(.large).disabled(native.isBusy("copy-" + row.id))
        }
    }
}

// MARK: - «إضافة برنامج»

struct AddProgramSheet: View {
    @ObservedObject private var native = OrbitNative.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var link = ""
    @State private var feedback: (text: String, ok: Bool)?
    @State private var touched = false
    @State private var resetting = false
    @State private var removing: OMine?
    @FocusState private var focus: Field?
    enum Field { case name, link }

    var body: some View {
        let en = native.english
        let check = OAddCheck.validate(name: name, link: link, english: en)
        let busy = native.isBusy(.add)
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        OGlyph(symbol: "plus", size: 38)
                        Text(ot("اسم ورابط واحد يكفيان، وأوربت يبدأ المراقبة.", "A name and one link are enough, and Orbit starts watching.")).font(.subheadline).foregroundStyle(KitTheme.textSecondary)
                    }
                    .listRowBackground(Color.clear)
                }
                Section(ot("البرنامج", "Program")) {
                    TextField(ot("اسم البرنامج", "Program name"), text: $name)
                        .focused($focus, equals: .name).submitLabel(.next).onSubmit { focus = .link }
                        .textInputAutocapitalization(.sentences)
                    TextField("https://github.com/owner/project", text: $link)
                        .focused($focus, equals: .link).submitLabel(.done).onSubmit { submit(check) }
                        .keyboardType(.URL).textContentType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .environment(\.layoutDirection, .leftToRight)
                        .multilineTextAlignment(en ? .leading : .trailing)
                    if touched, case .problem(let m) = check, !(name.isEmpty && link.isEmpty) {
                        Label(m, systemImage: "exclamationmark.circle.fill").font(.footnote).foregroundStyle(KitTheme.danger)
                    }
                }
                if let f = feedback {
                    Section { OBanner(message: f.text, tone: f.ok ? KitTheme.success : KitTheme.danger, symbol: f.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill").listRowInsets(EdgeInsets()).listRowBackground(Color.clear) }
                }
                Section {
                    Button { submit(check) } label: {
                        HStack { Spacer(); if busy { ProgressView().padding(.trailing, 6) }; Text(busy ? ot("جارٍ الإضافة…", "Adding…") : ot("إضافة", "Add")).font(.headline); Spacer() }
                    }
                    .disabled(busy)
                }
                if let mine = native.data?.mine, !mine.isEmpty {
                    Section(ot("برامج أضفتها", "Programs you added")) {
                        ForEach(mine) { m in
                            HStack {
                                Text(verbatim: oIso(m.name))
                                Spacer()
                                Button(role: .destructive) { removing = m } label: { Text(ot("إزالة", "Remove")) }
                                    .buttonStyle(.bordered).controlSize(.small).disabled(native.isBusy("remove-" + m.id))
                                    .frame(minHeight: 44)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(KitBackdrop().ignoresSafeArea())
            .navigationTitle(ot("إضافة برنامج", "Add a program"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(ot("إغلاق", "Close")) { dismiss() } } }
            .confirmationDialog(ot("إزالة البرنامج من المراقبة؟", "Remove this program from watching?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { m in
                Button(ot("إزالة", "Remove") + " " + m.name, role: .destructive) { Task { await remove(m) } }
                Button(ot("إلغاء", "Cancel"), role: .cancel) { removing = nil }
            } message: { m in
                Text(ot("يتوقف أوربت عن مراقبة \(m.name). لا يُحذف البرنامج نفسه ولا موقعه ولا مستودعه.", "Orbit stops watching \(m.name). The program, its site and its repository are not touched."))
            }
        }
        .environment(\.oEnglish, en)
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
        .environment(\.locale, OrbitLocale.locale(english: en))
        .presentationDetents([.large])
        .onChange(of: name) { _ in if !resetting { touched = true; feedback = nil } }
        .onChange(of: link) { _ in if !resetting { touched = true; feedback = nil } }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { focus = .name } }
    }

    private func submit(_ check: OAddCheck) {
        touched = true
        guard !native.isBusy(.add) else { return }
        guard case .ok(let n, let l) = check else { KitHaptics.warning(); return }
        focus = nil
        Task {
            // The web form caps the name at 100 characters (maxLength); the same here.
            let r = await native.perform(.add, argument: ["name": String(n.prefix(100)), "link": l], silent: true)
            if r.ok {
                resetting = true
                name = ""; link = ""; touched = false
                feedback = (r.message ?? ot("تمت الإضافة. اضغط «تحديث» لربطه.", "Added. Press “Refresh” to link it."), true)
                DispatchQueue.main.async { resetting = false }
            } else if r.code != "busy" {
                feedback = (r.message ?? ot("تعذر إضافة البرنامج.", "Could not add the program."), false)
            }
        }
    }

    private func remove(_ m: OMine) async {
        removing = nil
        let r = await native.remove(m.id)
        if r.code == "busy" { return }   // a second tap while the first is in flight: the first one answers
        feedback = r.ok ? (ot("أُزيل البرنامج.", "The program was removed."), true) : (r.message ?? ot("تعذرت الإزالة الآن، حاول بعد قليل.", "Could not remove it now, try again shortly."), false)
    }
}
