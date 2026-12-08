# OrbitMac

Standalone macOS 14+ SwiftUI application. Open `OrbitMac.xcodeproj` and build the `OrbitMac` scheme. Its bundle identifier is `com.dralfailakawi.orbit` and its icon is derived from the existing iOS icon without altering the artwork.

The native command center reads the same read-only `window.__nativeData` snapshot used by Orbit's iOS screens. It displays a status summary and searchable program list. The website remains in a separate tab for sign-in, detailed controls and account actions. The Mac app never copies an authentication token or cookie into Swift. It erases the native snapshot when navigation starts, a page fails, or the page publishes the signed-out gate. `window.__orbitMacShell` is injected at document start so the website publishes the existing data protocol for this separate target.

Sandbox entitlements grant outbound network access only. Build output, archives, screenshots and logs belong in temporary storage, not this directory.
