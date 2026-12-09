import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Motion: calm, and silent about it when the person asked for less

enum KitMotion {
    static let spring = Animation.spring(response: 0.42, dampingFraction: 0.86)
    static let quick = Animation.easeOut(duration: 0.18)
    static let appear = Animation.easeOut(duration: 0.28)

    /// `nil` when Reduce Motion is on (SwiftUI then applies the change at once).
    static func animation(_ base: Animation, reduce: Bool) -> Animation? { reduce ? nil : base }
}

/// Fades and lifts a block in the first time it appears. With Reduce Motion: no movement at all.
struct KitReveal: ViewModifier {
    var delay: Double = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 8)
            .onAppear {
                guard !shown else { return }
                withAnimation(KitMotion.appear.delay(delay)) { shown = true }
            }
    }
}

/// A soft press: the control sinks a little under the finger (none with Reduce Motion).
struct KitPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.92 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

extension View {
    func kitReveal(delay: Double = 0) -> some View { modifier(KitReveal(delay: delay)) }
}

// MARK: - Haptics: one vocabulary. No sound anywhere.

enum KitHaptics {
    static func select() {
        #if canImport(UIKit) && !os(macOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
    static func tap() {
        #if canImport(UIKit) && !os(macOS)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        #endif
    }
    static func success() {
        #if canImport(UIKit) && !os(macOS)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        #endif
    }
    static func warning() {
        #if canImport(UIKit) && !os(macOS)
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        #endif
    }
    static func error() {
        #if canImport(UIKit) && !os(macOS)
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        #endif
    }
}

// MARK: - Where the tab bar is (the iPhone Duo rail's gate)

/// iPhone Duo closed: the system sets the tab bar down the side, and the web tabs show the rail's top capsule there.
/// Only positive evidence counts: a visible bar, already in a window, with a real frame taller than it is wide.
/// A hidden bar, a bar not yet in a window, or a zero frame on the first layout pass is never "side", so a normal
/// iPhone never shows the bar, not even for a moment.
enum KitTabsSide {
    static func onSide(visible: Bool, inWindow: Bool, frame: CGRect) -> Bool {
        visible && inWindow && frame.width > 0 && frame.height > frame.width
    }

    /// How far the web view must start below its safe-area top so it never sits under the Duo-closed rail's bar
    /// (a transparent navigation bar still takes every tap across its frame). nil or an empty frame = no bar: 0.
    static func inset(underBar bar: CGRect?, safeTop: CGFloat) -> CGFloat {
        guard let bar, bar.height > 0, bar.width > 0 else { return 0 }
        return max(0, bar.maxY - safeTop)
    }
}
