import SwiftUI

// MARK: - «بطاقات شاشة القفل»: which cards, which alerts, quiet hours (the calm charter's one settings page)
//
// The kit's page, mounted once, inside «الحساب» (the one place the person already manages alerts). It adds no search, help or
// bell, so it repeats no control the screen or the Duo rail already has. Its words and switches are the kit's; the kinds are Orbit's.

struct OrbitCardsScreen: View {
    @Environment(\.oEnglish) private var en

    var body: some View { OrbitCardsPage(english: en) }
}

private struct OrbitCardsPage: View {
    @StateObject private var model: LiveControlCenterModel

    init(english: Bool) {
        _model = StateObject(wrappedValue: LiveControlCenterModel(
            kinds: [LiveControlKind(kind: OrbitCardKinds.incident, title: OrbitCardWords.kindTitle(english: english),
                                    detail: OrbitCardWords.kindDetail(english: english), symbol: "exclamationmark.octagon", hasAlert: true)],
            settings: OrbitCalm.settings, english: english,
            onChange: { settings in
                OrbitCalm.settings = settings
                // Turning the card back on also takes back a «stop» the person once answered.
                if settings.cardAllowed(kind: OrbitCardKinds.incident) { OrbitCalm.book.turnedOn() }
                OrbitLiveActivity.settingsChanged()
            }))
    }

    var body: some View { LiveControlCenterView(model: model) }
}
