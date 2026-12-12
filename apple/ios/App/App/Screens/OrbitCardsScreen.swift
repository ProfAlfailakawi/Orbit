import SwiftUI

// MARK: - «بطاقات شاشة القفل»: which card, which sound, quiet hours (the calm charter's one settings page)
//
// Mounted once, inside «الحساب» (the one place the person already manages alerts); it adds no search, help or bell, so it repeats
// no control the screen or the Duo rail has. The kit's model and strings drive it, but the page is Orbit's own: the kit's page
// also draws «إشعار عادي عند تعطيل البطاقة», a choice Orbit does not have (the ordinary notification is Account > «التنبيهات»),
// so that section is simply not drawn here. The kit is not edited.

struct OrbitCardsScreen: View {
    @Environment(\.oEnglish) private var en

    var body: some View { OrbitCardsPage(english: en) }
}

/// Remembers the card switch as the page last saw it, so an edit to quiet hours cannot undo a «stop» answered meanwhile.
private final class CardSwitchMemory { var on: Bool; init(_ on: Bool) { self.on = on } }

private struct OrbitCardsPage: View {
    @StateObject private var model: LiveControlCenterModel
    private let english: Bool

    init(english: Bool) {
        self.english = english
        let memory = CardSwitchMemory(OrbitCalm.settings.cardAllowed(kind: OrbitCardKinds.incident))
        var strings: LiveControlStrings = english ? .english : .arabic
        strings.title = OrbitCardWords.settingsRowTitle(english: english)
        strings.alertsFooter = OrbitCardWords.alertsFooter(english: english)
        strings.quietFooter = OrbitCardWords.quietFooter(english: english)
        _model = StateObject(wrappedValue: LiveControlCenterModel(
            kinds: [LiveControlKind(kind: OrbitCardKinds.incident, title: OrbitCardWords.kindTitle(english: english),
                                    detail: OrbitCardWords.kindDetail(english: english), symbol: "exclamationmark.octagon", hasAlert: true)],
            settings: OrbitCalm.settings, english: english, strings: strings,
            onChange: { edited in
                // The rules (a «stop» stands unless the card switch itself goes off to on) live in the tested book.
                memory.on = OrbitCalm.book.saveEdit(edited, cardSwitchSeen: memory.on)
                OrbitLiveActivity.settingsChanged()
            }))
    }

    var body: some View {
        let strings = model.strings
        Form {
            Section {
                ForEach(model.kinds) { kind in
                    Toggle(isOn: model.cardBinding(kind.kind)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label { Text(verbatim: kind.title) } icon: { Image(systemName: kind.symbol ?? "rectangle") }
                            if let detail = kind.detail { Text(verbatim: detail).font(.footnote).foregroundStyle(.secondary) }
                        }
                    }
                }
            } header: { Text(verbatim: strings.cardsHeader) } footer: { Text(verbatim: strings.cardsFooter) }

            Section {
                ForEach(model.kinds.filter(\.hasAlert)) { kind in
                    Toggle(isOn: model.alertBinding(kind.kind)) { Text(verbatim: OrbitCardWords.soundToggle(english: english)) }
                }
            } header: { Text(verbatim: strings.alertsHeader) } footer: { Text(verbatim: strings.alertsFooter) }

            Section {
                Toggle(isOn: model.quietEnabled) { Text(verbatim: strings.quietToggle) }
                if model.settings.quiet.enabled {
                    DatePicker(selection: model.quietStart, displayedComponents: .hourAndMinute) { Text(verbatim: strings.quietFrom) }
                    DatePicker(selection: model.quietEnd, displayedComponents: .hourAndMinute) { Text(verbatim: strings.quietTo) }
                }
            } header: { Text(verbatim: strings.quietHeader) } footer: { Text(verbatim: strings.quietFooter) }
        }
        .navigationTitle(Text(verbatim: strings.title))
        .environment(\.layoutDirection, english ? .leftToRight : .rightToLeft)
        .environment(\.locale, Locale(identifier: english ? "en_US" : "ar_KW@numbers=latn"))
    }
}
