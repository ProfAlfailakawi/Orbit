import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Siri, Shortcuts, Spotlight and the Action button
//
// Every intent here either opens the app on one of its own screens (through the shell's own routes, so roles and sign-in stay
// the page's business) or shows a silent card from the reading the widget already holds. None speaks (no `dialog:`), none
// writes: «إضافة برنامج» only opens the form, and «افحص الآن» only asks the page to read again.
// The programs listed are the ones the signed-in person's own screens show; signed out, the list is empty.

/// Where intents read programs from: the reading on screen, else the sealed cache of the same person. Never another account's.
@MainActor
enum OrbitIntentData {
    static func programs() -> [OrbitIntentLogic.Program] {
        let n = OrbitNative.shared
        guard n.identity != nil else { return [] }
        return OrbitIntentLogic.programs(from: n.data ?? n.store.load(OData.self, key: "data")?.value)
    }
}

// MARK: Program (entity)

@available(iOS 16.0, *)
struct OrbitProgramEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "برنامج · Program") }
    static var defaultQuery: OrbitProgramQuery { OrbitProgramQuery() }

    /// The server's own id of the program: stable across launches and devices.
    let id: String
    let name: String
    let detail: String
    let tone: OTone

    init(_ p: OrbitIntentLogic.Program) { id = p.id; name = p.name; detail = p.detail; tone = p.tone }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: detail.isEmpty ? nil : "\(detail)",
                              image: DisplayRepresentation.Image(systemName: OrbitIntentLogic.symbol(tone)))
    }
}

/// iOS 18: the same program in Spotlight (its CSSearchableItem is associated with this entity).
@available(iOS 18.0, *)
extension OrbitProgramEntity: IndexedEntity {}

@available(iOS 16.0, *)
struct OrbitProgramQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [OrbitProgramEntity] {
        let all = await OrbitIntentData.programs()
        return OrbitIntentLogic.lookup(identifiers, in: all).map(OrbitProgramEntity.init)
    }
    func entities(matching string: String) async throws -> [OrbitProgramEntity] {
        let all = await OrbitIntentData.programs()
        return OrbitIntentLogic.matching(string, in: all).map(OrbitProgramEntity.init)
    }
    /// The ones that need a look first.
    func suggestedEntities() async throws -> [OrbitProgramEntity] {
        await OrbitIntentData.programs().prefix(30).map(OrbitProgramEntity.init)
    }
}

// MARK: Screen (enum)

@available(iOS 16.0, *)
enum OrbitScreenOption: String, AppEnum {
    // Raw values are the shell's destination ids, persisted by Shortcuts: never rename.
    case orbit, roster, account

    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "شاشة · Screen") }
    static var caseDisplayRepresentations: [OrbitScreenOption: DisplayRepresentation] {
        [.orbit: DisplayRepresentation(title: "المدار · Overview", image: .init(systemName: "circle.circle")),
         .roster: DisplayRepresentation(title: "البرامج · Programs", image: .init(systemName: "square.stack.3d.up")),
         .account: DisplayRepresentation(title: "الحساب · Account", image: .init(systemName: "person.crop.circle"))]
    }
}

// MARK: Intents that open the app

@available(iOS 16.0, *)
struct OpenOrbitScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "افتح شاشة في أوربت · Open an Orbit screen"
    static let description = IntentDescription("يفتح المدار أو البرامج أو الحساب. · Opens the overview, the programs or the account.")
    @available(iOS, introduced: 16.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "الشاشة · Screen", default: .orbit) var screen: OrbitScreenOption

    static var parameterSummary: some ParameterSummary { Summary("افتح \(\.$screen) · Open \(\.$screen)") }

    init() {}
    init(screen: OrbitScreenOption) { self.screen = screen }

    func perform() async throws -> some IntentResult {
        let id = screen.rawValue
        await MainActor.run { ShellModel.shared.open(id) }
        return .result()
    }
}

@available(iOS 16.0, *)
struct OpenProgramIntent: AppIntent {
    static let title: LocalizedStringResource = "افتح برنامجاً · Open a program"
    static let description = IntentDescription("يفتح صفحة برنامج واحد: حالته وآخر فحص و«اشرح». · Opens one program's page.")
    @available(iOS, introduced: 16.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "البرنامج · Program") var program: OrbitProgramEntity

    static var parameterSummary: some ParameterSummary { Summary("افتح \(\.$program) · Open \(\.$program)") }

    init() {}
    init(program: OrbitProgramEntity) { self.program = program }

    func perform() async throws -> some IntentResult {
        let id = program.id
        await MainActor.run { ShellModel.shared.openProgram(id) }
        return .result()
    }
}

@available(iOS 16.0, *)
struct CheckNowIntent: AppIntent {
    static let title: LocalizedStringResource = "افحص الآن · Check now"
    static let description = IntentDescription("يفتح أوربت ويفحص كل البرامج من جديد. لا يغيّر شيئاً. · Opens Orbit and checks every program again. Changes nothing.")
    @available(iOS, introduced: 16.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    func perform() async throws -> some IntentResult {
        await MainActor.run { ShellModel.shared.checkNow() }
        return .result()
    }
}

@available(iOS 16.0, *)
struct AddProgramIntent: AppIntent {
    static let title: LocalizedStringResource = "أضف برنامجاً · Add a program"
    static let description = IntentDescription("يفتح نموذج «إضافة برنامج». لا يُضاف شيء قبل أن تؤكد. · Opens the add form; nothing is added until you confirm.")
    @available(iOS, introduced: 16.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = true
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    func perform() async throws -> some IntentResult {
        await MainActor.run { ShellModel.shared.openAddProgram() }
        return .result()
    }
}

// MARK: A silent card (read only, never spoken)

@available(iOS 16.0, *)
struct OrbitStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "حالة البرامج · Programs status"
    static let description = IntentDescription("بطاقة صامتة بآخر قراءة: كم برنامجاً يعمل وكم يحتاج نظرة. · A silent card of the last reading.")
    @available(iOS, introduced: 16.0, deprecated: 26.0, message: "supportedModes")
    static let openAppWhenRun = false
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ShowsSnippetView {
        let focus = OrbitShared.readFocus()
        let b = OrbitShared.readBriefing().map { focus.apply(to: $0) }
        return .result(view: OrbitStatusSnippet(briefing: b))
    }
}

/// The widget's own look, as a card under Siri or in Shortcuts.
struct OrbitStatusSnippet: View {
    let briefing: OrbitBriefing?
    private var en: Bool { briefing?.english ?? false }
    private func say(_ ar: String, _ e: String) -> String { en ? e : ar }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ring.frame(width: 54, height: 54)
            VStack(alignment: .leading, spacing: 4) {
                if let b = briefing {
                    Text(b.headline).font(.headline).foregroundStyle(OrbitPalette.ink).lineLimit(2)
                    Text(OrbitLivePhrase.detail(working: b.working, total: b.total, english: en))
                        .font(.caption.weight(.medium)).foregroundStyle(OrbitPalette.muted)
                    ForEach(Array(b.problems.prefix(3).enumerated()), id: \.offset) { _, p in
                        Label(p.name, systemImage: "circle.fill").font(.caption).foregroundStyle(OrbitPalette.tone(p.tone)).lineLimit(1)
                    }
                    HStack(spacing: 4) {
                        Text(say("آخر قراءة", "Last reading"))
                        Text(b.updatedAt, style: .relative).environment(\.locale, Locale(identifier: en ? "en_US" : "ar_KW@numbers=latn"))
                    }
                    .font(.caption2).foregroundStyle(OrbitPalette.muted)
                } else {
                    Text(say("افتح أوربت مرة لتظهر الحالة هنا.", "Open Orbit once to see the status here.")).font(.headline).foregroundStyle(OrbitPalette.ink)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .background(OrbitPalette.field)
        .environment(\.layoutDirection, en ? .leftToRight : .rightToLeft)
    }

    private var ring: some View {
        let b = briefing
        let share = (b?.total ?? 0) > 0 ? Double(b!.working) / Double(b!.total) : 0
        let need = (b?.bad ?? 0) + (b?.warn ?? 0)
        return ZStack {
            Circle().stroke(OrbitPalette.muted.opacity(0.25), lineWidth: 5)
            Circle().trim(from: 0, to: share).stroke(OrbitPalette.ok, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            Text(verbatim: String(need)).font(.system(.title3, design: .rounded).weight(.heavy).monospacedDigit())
                .foregroundStyle(OrbitPalette.tone(b?.tone ?? "none"))
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(b?.headline ?? say("أوربت", "Orbit"))
    }
}

// MARK: App Shortcuts (English phrases here, Arabic in ar.lproj/AppShortcuts.strings; each must name the app)

@available(iOS 16.0, *)
struct OrbitShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: OrbitStatusIntent(), phrases: [
            "\(.applicationName) status",
            "Is everything running in \(.applicationName)",
        ], shortTitle: "الحالة · Status", systemImageName: "circle.circle")
        AppShortcut(intent: CheckNowIntent(), phrases: [
            "Check \(.applicationName) now",
            "Run a check in \(.applicationName)",
        ], shortTitle: "افحص الآن · Check now", systemImageName: "arrow.clockwise")
        AppShortcut(intent: OpenProgramIntent(), phrases: [
            "Open \(\.$program) in \(.applicationName)",
            "Open a program in \(.applicationName)",
        ], shortTitle: "برنامج · Program", systemImageName: "square.stack.3d.up")
        AppShortcut(intent: OpenOrbitScreenIntent(), phrases: [
            "Open \(\.$screen) in \(.applicationName)",
            "Open \(.applicationName)",
        ], shortTitle: "افتح · Open", systemImageName: "circle.circle")
        AppShortcut(intent: AddProgramIntent(), phrases: [
            "Add a program to \(.applicationName)",
        ], shortTitle: "أضف · Add", systemImageName: "plus.circle")
    }
}

// MARK: - Focus filter (the signature): Orbit off duty

/// Settings > Focus > (Work, Personal, Sleep…) > Add Filter > Orbit. While that Focus is on, Orbit keeps the Lock Screen quiet:
/// no incident card, and widgets that show counts but no program name. When the Focus ends the system applies the defaults
/// (Orbit as always) and the next reading brings the incident card back if something is still down.
@available(iOS 16.0, *)
struct OrbitFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "أوربت أثناء التركيز · Orbit in Focus"
    static let description: IntentDescription? = IntentDescription("هدوء خارج الدوام: بلا بطاقة حوادث وبلا أسماء برامج. · Quiet off duty: no incident card, no program names.")

    @Parameter(title: "أخفِ أسماء البرامج · Hide program names", default: false) var hideNames: Bool
    @Parameter(title: "أوقف بطاقة الحوادث على شاشة القفل · No incident card on the Lock Screen", default: false) var quietLockScreen: Bool

    var displayRepresentation: DisplayRepresentation {
        let f = OrbitFocus(hideNames: hideNames, quietLockScreen: quietLockScreen)
        return DisplayRepresentation(title: "أوربت · Orbit", subtitle: "\(OrbitFocusText.summary(f))",
                                     image: .init(systemName: f.isNormal ? "circle.circle" : "moon.circle"))
    }

    func perform() async throws -> some IntentResult {
        let f = OrbitFocus(hideNames: hideNames, quietLockScreen: quietLockScreen)
        guard f != OrbitShared.readFocus() else { return .result() }
        OrbitShared.writeFocus(f)
        await MainActor.run {
            WidgetCenter.shared.reloadAllTimelines()
            if f.quietLockScreen { OrbitLiveActivity.endAll() }
            else if let d = OrbitNative.shared.data { OrbitLiveActivity.sync(with: d) }
        }
        return .result()
    }
}

enum OrbitFocusText {
    static func summary(_ f: OrbitFocus) -> String {
        switch (f.hideNames, f.quietLockScreen) {
        case (false, false): return "كالمعتاد · As usual"
        case (true, false): return "بلا أسماء · No names"
        case (false, true): return "بلا بطاقة حوادث · No incident card"
        case (true, true): return "هدوء تام · Fully quiet"
        }
    }
}
