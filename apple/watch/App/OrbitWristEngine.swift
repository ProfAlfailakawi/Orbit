import AppIntents
import SwiftUI
import WatchKit

// MARK: - The two things the wrist does: tap at the two moments, and hand «افحص الآن» to the iPhone
//
// Taps: «نداء» when a program stops, «تم» when every program is back (`OrbitWristCues`), each once per incident, through the
// kit's single function `WatchKitHaptic.play`. They run when a reading arrives (in the background too, when the iPhone spends
// a complication transfer because the face changed) and when the app comes on screen. Nothing taps on a schedule of its own.
//
// «افحص الآن»: the watch has no network and no session, so it never asks the server itself. It offers the iPhone a Handoff
// with the route `check`; the iPhone's own «افحص الآن» then runs (it reads, it changes nothing). The Action button of an
// Apple Watch Ultra can run the same offer (`CheckOnPhoneIntent`, assign it in the watch's Settings, Action button).

@MainActor
final class OrbitWristHaptics {
    static let shared = OrbitWristHaptics()

    /// Plays the cue the kept reading holds now, once (the kit's ledger remembers the id).
    func runDue(now: Date = Date()) async {
        guard let s = WatchVault.read(), let cue = OrbitWristCues.cue(s, at: now) else { return }
        WatchKitHaptic.fire(cue.kind, eventID: cue.id, at: now, zone: s.timeZone, quiet: OrbitWristCues.quietHours)
    }
}

/// The screen the iPhone is offered (Handoff), for half a minute after a tap; then withdrawn so the next tap offers it again.
@MainActor
final class OrbitWristHandoff: ObservableObject {
    static let shared = OrbitWristHandoff()
    /// The iPhone's activity type for the watch's handoff (declared in the iPhone app's NSUserActivityTypes).
    static let activityType = WatchHandoff.activityType(bundleID: "com.dralfailakawi.orbit")
    /// The only routes the wrist offers: the iPhone's «افحص الآن», the programs list, the overview.
    static let routes: Set<String> = ["check", "roster", "orbit"]

    @Published private(set) var route: String?

    func offer(_ route: String) {
        guard Self.routes.contains(route), let r = WatchHandoff.route(route) else { return }
        self.route = r
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            if self.route == r { self.route = nil }
        }
    }
}

// MARK: - The Action button (Apple Watch Ultra)

/// «افحص الآن»: opens the app and offers the iPhone its own check (the watch itself makes no call).
struct CheckOnPhoneIntent: AppIntent {
    static let title: LocalizedStringResource = "افحص الآن · Check now"
    static let description = IntentDescription("يطلب من التطبيق المقترن فحص برامجك الآن. · Asks the paired app to check your programs now.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        OrbitWristHandoff.shared.offer("check")
        return .result()
    }
}

struct OrbitWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CheckOnPhoneIntent(), phrases: ["افحص الآن في \(.applicationName)", "Check now in \(.applicationName)"],
                    shortTitle: "افحص الآن", systemImageName: "arrow.clockwise")
    }
}
