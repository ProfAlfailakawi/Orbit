# OrbitMac

Standalone macOS 14+ SwiftUI application. Open `OrbitMac.xcodeproj` and build the `OrbitMac` scheme. Its bundle identifier is `com.dralfailakawi.orbit` and its icon is derived from the existing iOS icon without altering the artwork.

## What it is

A native command center for the signed-in operator's real programs, in one window:

- **Sidebar** (`NavigationSplitView`): «المدار», «برامجك», «يحتاج انتباهك», «الحساب», and «الموقع» (the page itself).
- **Real data, the real session.** One `WKWebView` holds the Orbit page. The page signs in exactly as it does in a browser and on iOS (`/api/auth/session`, the access code or a passkey, a session that persists between launches) and publishes the same read-only `window.__nativeData` reading the iOS screens use. Swift never sees a token or a cookie and never opens the demo: the demo opens only when its reserved code is typed into the page's own login field. `window.__orbitMacShell`, injected at document start, only asks the page to publish that reading.
- **States.** Connecting, signed out, first reading pending, server/offline failure, page unreachable, empty roster and an older page that does not speak the protocol each have a designed screen (`OrbitMacPhase` in `Logic/OrbitMacLogic.swift`).
- **Shared with iOS.** `Screens/OrbitDesign.swift` (tones, hero, designed states, the live orbit), `Screens/Logic/OrbitModels.swift` and `NativeKit` are compiled into both targets from `apple/ios/App/App`. Keep them free of UIKit-only API.
- **Menu bar and keys.** ⌘1–⌘5 sections, ⌘R new check (page reload on «الموقع»), ⇧⌘R reload the page, ⌘F search, ⌘N add a program, ⇧⌘C copy all problems, ⌘E weekly report, ⌘[ / ⌘] back and forward.
- **Restored between launches:** window frame (system), section, roster filter, sidebar visibility, appearance.
- **Appearance:** automatic / light / dark, shared with the page (the page's own `theme` action), in the brand colours of `OrbitConfig`.

## The web container

`OrbitMacModel` is the navigation, UI and download delegate:

- The host allowlist (`orbitq8.web.app`, `orbitq8.firebaseapp.com`) applies to main-frame navigations and new-window requests only; other links go to the default browser. Frames inside the page are left to the page, minus local and custom schemes.
- JavaScript `alert` / `confirm` / `prompt`, `<input type="file">` (`NSOpenPanel`), and downloads (`NSSavePanel`, the person chooses the destination) are implemented. Camera and microphone requests are denied (no entitlement).
- `window.open` / `target=_blank` never create a second web view. The scene is a single `Window`, so there is no «New Window» and ⌘N cannot blank anything.
- The reading is accepted only while the main frame is on one of the app's own origins, and is dropped when navigation starts, fails, or the page publishes the signed-out gate.

## Entitlements

App Sandbox with outbound network access, plus `com.apple.security.files.user-selected.read-write` for the open and save panels above. Passkey sign-in inside the Mac web view additionally needs the Associated Domains capability (`webcredentials:orbitq8.web.app`) on a signed build; it is not declared here.

## Tests

`cd apple/NativeTests && swift test` runs the phase, reading, navigation, download-name and Handoff rules (`OrbitMacLogicTests`) against the shipped source through symlinks.

Build output, archives, screenshots and logs belong in temporary storage, not this directory.
