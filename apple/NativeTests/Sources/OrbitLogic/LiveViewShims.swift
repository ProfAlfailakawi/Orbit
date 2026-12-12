// Test build only. The kit's LiveKitViews.swift is iOS and WidgetKit only, so the macOS unit-test package cannot compile it; the
// incident card's views (Shared/OrbitIncidentViews.swift) use its few helpers, so this file gives the Mac the same four modifiers
// and the same `LiveDim`, written the same way. In the app and the widget the kit's own file is used and this one is not built.
#if !(os(iOS) && canImport(WidgetKit))
import SwiftUI

extension View {
    func liveNumeric() -> some View { monospacedDigit().contentTransition(.numericText()) }
    func liveTypeCap() -> some View { dynamicTypeSize(...DynamicTypeSize.accessibility1) }
    func liveDirection(english: Bool) -> some View {
        environment(\.layoutDirection, english ? .leftToRight : .rightToLeft)
            .environment(\.locale, Locale(identifier: english ? "en_US_POSIX" : "ar_KW@numbers=latn"))
    }
    func liveSpoken(_ sentence: String) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: sentence))
    }
}

enum LiveDim {
    static func color(_ color: Color, _ reduced: Bool) -> Color { reduced ? color.opacity(0.65) : color }
    static func background(_ color: Color, _ reduced: Bool) -> Color { reduced ? .black : color }
}
#endif
