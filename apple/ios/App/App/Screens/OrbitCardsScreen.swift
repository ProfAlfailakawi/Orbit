import SwiftUI

// MARK: - «شاشة القفل»: the one page for Orbit's cards (the shared look: `LiveScreenPage`)
//
// Opened from one row only: «الحساب» on the iPhone, the sidebar on iPad and an open Duo. The rules behind each switch are
// the tested `OrbitCalmBook`; the server hears the change at once (`OrbitLiveActivity.settingsChanged`).

struct OrbitCardsScreen: View {
    @Environment(\.oEnglish) private var en

    var body: some View { OrbitCardsPage(english: en).id(en) }
}

/// Remembers the card switch as the page last saw it, so an edit to quiet hours cannot undo a «stop» answered meanwhile.
private final class CardSwitchMemory { var on: Bool; init(_ on: Bool) { self.on = on } }

private struct OrbitCardsPage: View {
    @StateObject private var model: LiveControlCenterModel
    private let english: Bool

    init(english: Bool) {
        self.english = english
        let memory = CardSwitchMemory(OrbitCalm.book.chosen(OrbitCardKinds.incident))
        _model = StateObject(wrappedValue: LiveControlCenterModel(
            kinds: [LiveControlKind(kind: OrbitCardKinds.incident, title: OrbitCardWords.kindTitle(english: english),
                                    detail: OrbitCardWords.kindDetail(english: english), symbol: "exclamationmark.octagon", hasAlert: true),
                    LiveControlKind(kind: OrbitCardKinds.run, title: OrbitCardWords.runTitle(english: english),
                                    detail: OrbitCardWords.runDetail(english: english), symbol: "arrow.triangle.2.circlepath", hasAlert: false)],
            settings: OrbitCalm.settings, english: english,
            onChange: { edited in
                // The rules (a «stop» stands unless the card switch itself goes off to on) live in the tested book.
                memory.on = OrbitCalm.book.saveEdit(edited, cardSwitchSeen: memory.on)
                OrbitLiveActivity.settingsChanged()
            }))
    }

    var body: some View {
        LiveScreenPage(tint: KitTheme.brand, summary: OrbitCardWords.pageSummary(english: english),
                       privacy: OrbitCardWords.pagePrivacy(english: english), model: model,
                       // Quiet hours and the sound switch also silence the ordinary notification.
                       notificationSound: OrbitCardKinds.incident) {
            sample
        }
    }

    /// The real incident card, with made-up counts.
    @ViewBuilder private var sample: some View {
        if #available(iOS 16.1, *) {
            let now = Date()
            OrbitIncidentLockScreen(state: OrbitIncidentState(bad: 1, warn: 0, working: 11, total: 12, since: now.addingTimeInterval(-6 * 60),
                                                              english: english, recovered: false, checked: now), stale: false) {
                OrbitActionRow(english: english) {
                    OrbitActionLabel(role: .check, english: english)
                } hide: {
                    OrbitActionLabel(role: .hide, english: english)
                }
            }
            .background(OrbitPalette.ground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

/// The row that opens the page: in «الحساب» on the iPhone, in the sidebar on iPad and an open Duo.
struct OrbitLockScreenRow: View {
    let english: Bool
    var body: some View {
        HStack(spacing: 12) {
            OGlyph(symbol: "lock.iphone", tint: KitTheme.brand)
            Text(OrbitCardWords.settingsRowTitle(english: english)).foregroundStyle(KitTheme.textPrimary)
            Spacer(minLength: 0)
        }
    }
}
