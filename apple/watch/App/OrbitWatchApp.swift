import SwiftUI
import WatchKit

// MARK: - أوربت on Apple Watch
//
// A companion of the iPhone app (level «ب»: faces, a Smart Stack card and one simple screen): is everything running,
// which programs are down, since when, and «افحص الآن» handed to the iPhone. No sign-in and no network: the iPhone hands
// over a ready reading (`OrbitWatchLink` there, the kit's `WatchReceiver` here). See apple/watch/README.md.

@main
struct OrbitWatchApp: App {
    init() {
        WatchKitConfig.relevanceKinds = [OrbitWristKinds.face, OrbitWristKinds.stack]
        #if DEBUG
        // `-OrbitWristSample down|warn|back|ok|waiting|stale|signedout`: a sample reading for review on a simulator.
        WatchKitConfig.debugSeed = {
            guard let name = UserDefaults.standard.string(forKey: "OrbitWristSample") else { return nil }
            return OrbitWristSample.snapshot(name, at: Date(), arabic: OrbitWristText.current.arabic)
        }
        #endif
        WatchReceiver.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            OrbitRootView()
        }
        // The system wakes the app for a reading from the iPhone (a complication transfer): keep it, then tap if it is news.
        .backgroundTask(.watchConnectivity) {
            await WatchReceiver.shared.drain()
            await OrbitWristHaptics.shared.runDue()
        }
    }
}
