import SwiftUI

// MARK: - Orbit's identity on the watch
//
// The page's own dark tokens (DESIGN.md, dark theme: --btn, --bg, --card, --bad-ink, --warn-ink, --ok-ink), the same values
// `OrbitPalette` gives the iPhone widgets. Indigo for a touch of colour on the black ground; the three state inks for the dot.
// No new colours.

enum OrbitWristStyle {
    static let indigo = Color(red: 0x3F / 255, green: 0x46 / 255, blue: 0xE0 / 255)
    static let ground = Color(red: 0x08 / 255, green: 0x0D / 255, blue: 0x1C / 255)
    static let card = Color(red: 0x13 / 255, green: 0x1A / 255, blue: 0x33 / 255)
    static let ink = Color(red: 0xEE / 255, green: 0xF1 / 255, blue: 0xFF / 255)
    static let muted = Color(red: 0xB4 / 255, green: 0xBD / 255, blue: 0xD8 / 255)
    static let ok = Color(red: 0x8C / 255, green: 0xE6 / 255, blue: 0xB6 / 255)
    static let warn = Color(red: 0xFF / 255, green: 0xD8 / 255, blue: 0x8F / 255)
    static let bad = Color(red: 0xFF / 255, green: 0xB5 / 255, blue: 0xA8 / 255)
    /// The focus ring's light indigo (dark theme --focus), readable on black.
    static let focus = Color(red: 0x93 / 255, green: 0xA4 / 255, blue: 0xFF / 255)

    static var field: LinearGradient {
        LinearGradient(colors: [card, ground], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func color(_ level: OrbitLevel) -> Color {
        switch level {
        case .bad: return bad
        case .warn: return warn
        case .ok: return ok
        case .none: return muted
        }
    }

    static func symbol(_ level: OrbitLevel) -> String {
        switch level {
        case .bad: return "exclamationmark.octagon.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .ok: return "checkmark.circle.fill"
        case .none: return "circle.dashed"
        }
    }

    static func symbol(for day: WatchDay) -> String {
        switch day {
        case .waiting: return "iphone"
        case .signedOut: return "person.crop.circle.badge.exclamationmark"
        case .stale, .partial: return "clock.arrow.circlepath"
        case .weekend, .empty: return "circle.dashed"
        case .finished, .focus: return "checkmark.circle"
        }
    }

    static let theme = WatchKitTheme(accent: focus, highlight: ink, card: card.opacity(0.9),
                                     comfortable: ok, near: warn, late: bad)
}

/// The widget kinds, shared by the app (which reloads them) and the widget extension (which draws them).
enum OrbitWristKinds {
    static let face = "OrbitWatchFace"
    static let stack = "OrbitWatchStack"
}
